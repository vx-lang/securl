#!/bin/sh
# Run the curl tests of tests/supported-tests.txt against build/securl, and fail when a test
# fails that tests/supported-known-failures.txt does not list. A listed test that passes gets a
# note, so that the list can shrink.
#
#   tests/check-supported.sh CURL_SRC
set -u
here=$(cd "$(dirname "$0")" && pwd)
log=$(mktemp)
# shellcheck disable=SC2046
"$here/run-curl-tests.sh" "$1" $(cat "$here/supported-tests.txt") > "$log" 2>&1
ran=$?
grep "TESTDONE" "$log"
# runtests.pl ends with this line when any test ran. Without it, no test did.
if ! grep -q "^TESTDONE: [0-9]* tests out of" "$log"; then
  echo "FAIL no test ran (exit $ran). The end of the output:"
  tail -n 40 "$log"
  rm -f "$log"
  exit 1
fi
failed=$(sed -n 's/^TESTFAIL: These test cases failed: //p' "$log")
known=$(grep -v '^#' "$here/supported-known-failures.txt")
status=0
for t in $failed; do
  if ! echo "$known" | grep -qx "$t"; then
    echo "FAIL test $t, which passed before"
    status=1
  fi
done
for t in $known; do
  if ! echo " $failed " | grep -q " $t "; then
    echo "note: test $t passes now; take it out of tests/supported-known-failures.txt"
  fi
done
rm -f "$log"
exit $status
