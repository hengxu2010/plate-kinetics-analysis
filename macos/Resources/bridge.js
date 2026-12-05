/* The bridge between the analysis page and the Mac program's window, put into the page before its own script runs.
   The page talks to its desktop program as it does in the Windows program (WebView2): window.PKHost says where it is
   shown and what the window can do; window.chrome.webview.postMessage(message) asks the window, and the window's
   answers come as 'message' events ({ data }). Here they go through WebKit: window.webkit.messageHandlers.pkhost (the
   message as JSON text) one way, window.__pkShell.deliver(text) the other way. The page itself is not changed.
   What WebKit does not do for a page and the window does instead:
   - a download (an export: <a download href="blob:…">) is handed to the window, which asks where it goes;
   - window.print() of a document (the page prints through a hidden frame) is handed to the window, which prints it with
     the system's print dialog;
   - the window asks the page whether it holds unsaved work before it closes (the page's own "beforeunload" answer);
   - the commands of the menu bar (Save, Export, Settings, …) press the page's own keys for them. */
(function () {
  'use strict';
  if (window.top !== window || window.__pkShell) return;
  var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.pkhost;
  if (!handler) return;
  window.PKHost = __PKHOST_JSON__;

  var listeners = [];
  function send(message) {
    handler.postMessage(JSON.stringify(message));
  }
  window.chrome = window.chrome || {};
  window.chrome.webview = {
    postMessage: function (message) { send(message); },
    addEventListener: function (type, fn) { if (type === 'message' && typeof fn === 'function' && listeners.indexOf(fn) < 0) listeners.push(fn); },
    removeEventListener: function (type, fn) { var i = listeners.indexOf(fn); if (i >= 0) listeners.splice(i, 1); }
  };

  function b64(bytes) {
    var s = '';
    for (var i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
    return btoa(s);
  }

  /* ---- downloads: the bytes to the window, which asks where they go ({cmd: 'download', name, base64}) */
  function download(href, name) {
    fetch(href).then(function (r) { return r.arrayBuffer(); })
      .then(function (buf) { send({ cmd: 'download', name: name || 'download', base64: b64(new Uint8Array(buf)) }); })
      .catch(function (e) { send({ cmd: 'download', name: name || 'download', error: String((e && e.message) || e) }); });
  }
  function isDownload(a) {
    return a && a.hasAttribute && a.hasAttribute('download') && /^(blob|data):/i.test(String(a.href || ''));
  }
  var click = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    if (isDownload(this)) { download(this.href, this.getAttribute('download')); return; }
    return click.apply(this, arguments);
  };
  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a[download]') : null;
    if (isDownload(a)) { e.preventDefault(); download(a.href, a.getAttribute('download')); }
  }, true);

  /* ---- printing: a frame's window.print() hands its document to the window ({cmd: 'printHtml', html}) */
  function patchPrint(w) {
    try {
      if (!w || (w.print && w.print.__pk)) return;
      var own = function () {
        var d = w.document;
        send({ cmd: 'printHtml', html: '<!DOCTYPE html>\n' + d.documentElement.outerHTML });
        // (the page tidies its hidden frame away when printing is over)
        setTimeout(function () { try { w.dispatchEvent(new Event('afterprint')); } catch (e) { /* gone */ } }, 0);
      };
      own.__pk = true;
      w.print = own;
    } catch (e) { /* a frame of another origin: not ours to print */ }
  }
  patchPrint(window);
  var frameWindow = Object.getOwnPropertyDescriptor(HTMLIFrameElement.prototype, 'contentWindow');
  if (frameWindow && frameWindow.get) {
    Object.defineProperty(HTMLIFrameElement.prototype, 'contentWindow', {
      configurable: true, enumerable: frameWindow.enumerable,
      get: function () { var w = frameWindow.get.call(this); patchPrint(w); return w; }
    });
  }

  /* ---- the page's keys of a command, as the menu bar presses them (the user may have changed them: Settings > Keys) */
  var KEYS = { palette: 'Ctrl+K', settings: 'Ctrl+,', help: 'F1', keys: 'Ctrl+/', open: 'Ctrl+O', save: 'Ctrl+S', saveAs: 'Ctrl+Shift+S',
    saveAll: 'Ctrl+Alt+S', export: 'Ctrl+E', closeDs: 'Ctrl+W', newLayout: 'Ctrl+N', undo: 'Ctrl+Z', redo: 'Ctrl+Y', selectAll: 'Ctrl+A',
    find: 'Ctrl+F', print: 'Ctrl+P' };
  var MARKS = { ',': 'Comma', '.': 'Period', '/': 'Slash', '\\': 'Backslash', ';': 'Semicolon', "'": 'Quote', '[': 'BracketLeft',
    ']': 'BracketRight', '-': 'Minus', '=': 'Equal', '`': 'Backquote' };
  function keysOf(id) {
    var spec = KEYS[id] || '';
    try {
      var ui = JSON.parse(localStorage.getItem('pk.ui.v1') || 'null');
      if (ui && ui.keys && Object.prototype.hasOwnProperty.call(ui.keys, id) && typeof ui.keys[id] === 'string') spec = ui.keys[id];
    } catch (e) { /* the defaults */ }
    return spec;
  }
  function press(id) {
    var spec = keysOf(id);
    if (!spec) return false;
    var parts = spec.split('+'), k = parts.pop();
    if (k === '') k = '+';
    var init = { bubbles: true, cancelable: true, composed: true, key: k, metaKey: parts.indexOf('Ctrl') >= 0, altKey: parts.indexOf('Alt') >= 0, shiftKey: parts.indexOf('Shift') >= 0 };
    if (/^[A-Z]$/.test(k)) { init.code = 'Key' + k; init.key = init.shiftKey ? k : k.toLowerCase(); }
    else if (/^[0-9]$/.test(k)) init.code = 'Digit' + k;
    else if (MARKS[k]) init.code = MARKS[k];
    else init.code = k;
    var target = document.activeElement && document.activeElement !== document.body ? document.activeElement : document.body;
    target.dispatchEvent(new KeyboardEvent('keydown', init));
    return true;
  }

  window.__pkShell = {
    /** A message of the window: JSON text, given to the page as a 'message' event. */
    deliver: function (text) {
      var data;
      try { data = JSON.parse(text); } catch (e) { return false; }
      var ev = { data: data };
      listeners.slice().forEach(function (fn) { try { fn(ev); } catch (e) { console.error(e); } });
      return true;
    },
    /** Whether the page holds work it would ask about before it is left (its own "beforeunload" answer). */
    unsaved: function () {
      try { var e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return !!e.defaultPrevented; }
      catch (x) { return false; }
    },
    press: press,
    /** A button of the page by its id ('btnOffline': Updates & About), when it is there. */
    click: function (id) { var b = document.getElementById(id); if (!b) return false; b.click(); return true; },
    /** The host's facts again (a setting in them changed). */
    setHost: function (h) { if (h && typeof h === 'object') for (var k in h) window.PKHost[k] = h[k]; }
  };

  // a shared room needs the website's server: the Share button is not shown in the program (as in the Windows program)
  document.addEventListener('DOMContentLoaded', function () {
    var s = document.createElement('style');
    s.textContent = '#btnShare { display: none !important; }';
    document.head.appendChild(s);
  });
})();
