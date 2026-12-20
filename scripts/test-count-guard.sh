#!/usr/bin/env bash
# Fails a test step unless its results show a complete, passing run.
#   test-count-guard.sh xcresult   <summary.json> <min-tests>
#       <summary.json> is `xcrun xcresulttool get test-results summary --path <bundle>`
#       output. Needs result "Passed", failedTests 0 and passedTests >= <min-tests>.
#   test-count-guard.sh xctest-log <log-file> <min-tests>
#       The last "Executed N tests, with F failures" line of an XCTest log
#       (swift test). Needs F = 0 and N >= <min-tests>.
# Exit 0 = complete and passing; 1 = short, failing or no summary; 2 = usage error.
set -euo pipefail

[[ $# -eq 3 ]] || { echo "usage: $0 xcresult|xctest-log <file> <min-tests>" >&2; exit 2; }
mode="$1"; file="$2"; min="$3"
[[ "$min" =~ ^[0-9]+$ ]] || { echo "min-tests must be a number: $min" >&2; exit 2; }
[[ -s "$file" ]] || { echo "no test results in $file" >&2; exit 1; }

case "$mode" in
  xcresult)
    python3 -I - "$file" "$min" <<'PY'
import json, sys
path, floor = sys.argv[1], int(sys.argv[2])
try:
    summary = json.load(open(path, encoding="utf-8"))
    result = summary["result"]
    passed = int(summary["passedTests"])
    failed = int(summary["failedTests"])
except Exception as error:
    sys.exit(f"unreadable test summary {path}: {error!r}")
print(f"tests: {passed} passed, {failed} failed, result {result} (floor {floor})")
if result != "Passed" or failed != 0:
    sys.exit("the test run did not pass")
if passed < floor:
    sys.exit(f"only {passed} tests ran, below the floor of {floor}: the run was cut short "
             "(or tests were removed: lower the floor on purpose)")
PY
    ;;
  xctest-log)
    line=$(grep -E 'Executed [0-9]+ tests?, with [0-9]+ failures?' "$file" | tail -1 || true)
    [[ -n "$line" ]] || { echo "no 'Executed N tests' summary in $file: the run was cut short" >&2; exit 1; }
    count=$(sed -E 's/.*Executed ([0-9]+) tests?.*/\1/' <<< "$line")
    failures=$(sed -E 's/.*with ([0-9]+) failures?.*/\1/' <<< "$line")
    echo "tests: $count executed, $failures failed (floor $min)"
    [[ "$failures" -eq 0 ]] || { echo "the test run has $failures failure(s)" >&2; exit 1; }
    [[ "$count" -ge "$min" ]] || { echo "only $count tests ran, below the floor of $min: the run was cut short" >&2; exit 1; }
    ;;
  *) echo "unknown mode $mode" >&2; exit 2 ;;
esac
