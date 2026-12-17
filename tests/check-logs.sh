#!/usr/bin/env bash
# Downloads the log of every Test job of this workflow run and fails if a token from tests/leak-token.sh appears in
# it, that is, if a value that tests/leak-test.sh substituted reached the log. Needs GH_TOKEN with actions: read.

set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=${GITHUB_REPOSITORY:?}
run=${GITHUB_RUN_ID:?}
attempt=${GITHUB_RUN_ATTEMPT:?}
tokens=()
for os in Linux Windows macOS; do
  tokens+=("$(bash "$here/leak-token.sh" "$os")")
done
work=$(mktemp -d)
failures=0
checked=0

jobs=$(gh api "repos/$repo/actions/runs/$run/attempts/$attempt/jobs?per_page=100" \
  --jq '.jobs[] | select(.name | startswith("Test (")) | "\(.id) \(.name)"')
while IFS=' ' read -r id name; do
  [[ -n $id ]] || continue
  log="$work/$id.log"
  # A job's log can take a few seconds to appear after the job ends.
  for try in 1 2 3 4 5 6; do
    if gh api "repos/$repo/actions/jobs/$id/logs" >"$log" 2>/dev/null && grep -q 'leak-test-complete' "$log"; then
      break
    fi
    sleep $((try * 5))
  done
  if ! grep -q 'leak-test-complete' "$log"; then
    echo "FAIL $name: no complete leak test in the log (did the job fail before it?)"
    failures=$((failures + 1))
    continue
  fi
  leaked=0
  for token in "${tokens[@]}"; do
    if grep -qF -- "$token" "$log"; then
      leaked=1
    fi
  done
  if ((leaked)); then
    echo "FAIL $name: a substituted value appears in the job's log"
    failures=$((failures + 1))
  else
    echo "ok   $name: $(wc -l <"$log" | tr -d ' ') log lines, no substituted value"
  fi
  checked=$((checked + 1))
done <<<"$jobs"

if ((checked < 3)); then
  echo "FAIL only $checked Test jobs had a log to check; expected 3"
  failures=$((failures + 1))
fi
rm -rf "$work"
((failures == 0))
