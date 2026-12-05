"""A crash report of macOS (.ips: a line of JSON, then the report as JSON) summed up: what happened and the calls of
the thread that crashed (and of the exception, if there was one), as text.
  python3 crash-summary.py <report.ips>"""
import json
import sys


def frames(report, frame_list, most=45):
    images = report.get('usedImages', [])
    lines = []
    for f in frame_list[:most]:
        i = f.get('imageIndex')
        image = images[i].get('name', '?') if isinstance(i, int) and 0 <= i < len(images) else '?'
        where = f.get('symbol') or ('offset ' + hex(f.get('imageOffset', 0)))
        lines.append('  %-28s %s +%s' % (image[:28], where, f.get('symbolLocation', '')))
    return lines


def main(path):
    text = open(path, encoding='utf-8', errors='replace').read()
    head, _, body = text.partition('\n')
    try:
        report = json.loads(body)
    except ValueError:
        print(text[:5000])
        return
    print('exception:', json.dumps(report.get('exception', {})))
    if report.get('termination'):
        print('termination:', json.dumps(report.get('termination'))[:600])
    for key in ('asi', 'ktriageinfo', 'vmRegionInfo'):
        if report.get(key):
            print(key + ':', json.dumps(report.get(key))[:800])
    if report.get('lastExceptionBacktrace'):
        print('the exception was thrown at:')
        print('\n'.join(frames(report, report['lastExceptionBacktrace'])))
    crashed = report.get('faultingThread', 0)
    for n, thread in enumerate(report.get('threads', [])):
        if n == crashed or thread.get('triggered'):
            print('thread %d (%s) crashed:' % (n, thread.get('name') or thread.get('queue') or ''))
            print('\n'.join(frames(report, thread.get('frames', []))))


main(sys.argv[1])
