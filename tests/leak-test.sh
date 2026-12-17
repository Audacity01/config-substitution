#!/usr/bin/env bash
# Runs scripts/substitute.sh, as the action does, with variable values that hold a token from tests/leak-token.sh:
# a successful substitution, two variables for one key with different values, and an invalid file. The values are
# set only inside this script, so the runner never shows them in a step's env list; tests/check-logs.sh then fails
# if the token appears anywhere in the job's log.
#
# Usage: tests/leak-test.sh <devkit executable>

set -euo pipefail

exe=$1
# Relative paths from the repository root, as a workflow gives them (and as Windows programs can read them).
cd "$(dirname "$0")/.."
substitute=scripts/substitute.sh
token=$(bash tests/leak-token.sh "${RUNNER_OS:?}")
fixture=tests/fixtures/appsettings.json
work=tests/work/leak
rm -rf "$work"
mkdir -p "$work"
cp "$fixture" tests/fixtures/broken.json "$work/"
failures=0
code=0

# run_substitute VARIABLE=VALUE...: runs the action's script with these variables and sets code to its exit code.
# Its output is indented, so that the runner does not read the expected ::error lines as workflow commands.
run_substitute() {
  set +e
  env "$@" bash "$substitute" 2>&1 | sed 's/^/     | /'
  code=${PIPESTATUS[0]}
  set -e
}

# check DESCRIPTION COMMAND...
check() {
  local description=$1
  shift
  if "$@"; then
    echo "ok   $description"
  else
    echo "FAIL $description"
    failures=$((failures + 1))
  fi
}

run_substitute "ConnectionStrings.Default=Server=db;Password=$token-1" DEVKIT_EXE="$exe" \
  DEVKIT_FILES="$work/appsettings.json"
check "substitution succeeds (exit code $code)" test "$code" = 0
check "the file holds the value" grep -qF -- "$token-1" "$work/appsettings.json"

cp "$fixture" "$work/appsettings.json"
run_substitute "ConnectionStrings.Default=$token-2a" "ConnectionStrings__Default=$token-2b" DEVKIT_EXE="$exe" \
  DEVKIT_FILES="$work/appsettings.json"
check "two values for one key fail (exit code $code)" test "$code" = 1
check "the file is unchanged" cmp -s "$fixture" "$work/appsettings.json"

run_substitute "ConnectionStrings.Default=$token-3" DEVKIT_EXE="$exe" \
  DEVKIT_FILES="$work/appsettings.json,$work/broken.json"
check "an invalid file among several fails (exit code $code)" test "$code" = 1
check "the valid file is unchanged too" cmp -s "$fixture" "$work/appsettings.json"

if ((failures > 0)); then
  exit 1
fi
echo "leak-test-complete on $RUNNER_OS"
