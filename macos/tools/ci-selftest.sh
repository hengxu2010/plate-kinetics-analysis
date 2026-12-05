#!/bin/bash
# The program's self-test as GitHub's Mac machines run it (ci/macos.yml): the first start, then the second, each at most
# 8 minutes. A start that hangs is sampled (where each thread is: macOS's `sample`) and stopped; a crash report of macOS
# is summed up (the thread that crashed); what the program printed, its results and its log become annotations of the
# run - readable without signing in.
#   bash ci-selftest.sh <the program's executable> <a folder for the results> <a name for this machine>
set -uo pipefail
exe="$1"; out="$2"; os="$3"
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$out"

# an annotation of the run: level (error | warning | notice), a title, a text (newlines kept, at most 7000 characters)
annotate() {
  local body
  body="$(printf '%s' "$3" | head -c 7000 | sed 's/%/%25/g' | awk '{printf "%s%%0A", $0}')"
  printf '::%s::%s%%0A%s\n' "$1" "$2" "$body"
}

failed=0
for phase in 1 2; do
  started=$(date +%s)
  "$exe" --self-test="$out" --phase=$phase > "$out/output-phase$phase.txt" 2>&1 &
  pid=$!
  while kill -0 $pid 2>/dev/null && [ $(( $(date +%s) - started )) -lt 480 ]; do sleep 2; done
  if kill -0 $pid 2>/dev/null; then
    sample $pid 5 -file "$out/hang-phase$phase.txt" > /dev/null 2>&1
    kill -9 $pid 2>/dev/null
    wait $pid 2>/dev/null
    code=124
    # the main thread's calls, as deep as they go (the lines of the call graph for it)
    main="$(awk '/^Call graph:/{on=1; next} on && /Thread_[0-9]+/{ if (show) exit; if ($0 ~ /main-thread|DispatchQueue_1/) show=1 } show{print} show && /^ *$/{exit}' "$out/hang-phase$phase.txt" | cut -c1-180 | head -90)"
    annotate error "$os phase $phase: the program hung (stopped after 8 minutes); its main thread:" "$main"
  else
    wait $pid
    code=$?
  fi
  echo "phase $phase: exit code $code after $(( $(date +%s) - started )) s"
  [ "$code" -ne 0 ] && failed=1
  annotate notice "$os phase $phase: exit code $code; what the program printed (last lines):" "$(tail -50 "$out/output-phase$phase.txt")"
  f="$out/results-phase$phase.txt"
  if [ -f "$f" ]; then
    pass=$(grep -c '^PASS' "$f" || true); fail=$(grep -c '^FAIL' "$f" || true)
    [ "$fail" -gt 0 ] && annotate error "$os phase $phase: $fail failed, $pass passed" "$(grep '^FAIL' "$f" | head -30)"
    annotate notice "$os phase $phase: $pass passed, $fail failed" "$(grep -v '^PASS' "$f" | head -40)"
  else
    annotate error "$os phase $phase: no results" "the program did not get as far as writing them"
  fi
done

# crash reports of macOS (they are written a moment after the crash)
sleep 12
for report in $(find ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports -name 'PlateKineticsAnalysis*' -newer "$exe" 2>/dev/null | head -3); do
  cp "$report" "$out/" 2>/dev/null
  annotate error "$os: macOS crash report $(basename "$report")" "$(python3 "$here/crash-summary.py" "$report" 2>&1 | head -80)"
done
log="$out/profile/Logs/analysis.log"
[ -f "$log" ] && annotate notice "$os: the program's log (last lines)" "$(tail -30 "$log")"
exit $failed
