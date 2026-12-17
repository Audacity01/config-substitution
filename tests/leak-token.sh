#!/usr/bin/env bash
# Prints the secret-like token that tests/leak-test.sh puts in variable values on the runner OS given (Linux,
# Windows or macOS). It is derived from the run, so tests/check-logs.sh can compute it too, and it appears nowhere
# in the workflow or the repository. It is the same in every attempt of a run, so that the log check of a re-run
# (such as of a macOS job that no runner picked up) also knows the values of the jobs it did not run again.
#
# Usage: tests/leak-token.sh <runner OS>

set -euo pipefail

seed="${GITHUB_RUN_ID:?}.$1.config-substitution-leak-test"
if command -v sha256sum >/dev/null 2>&1; then
  hash=$(printf '%s' "$seed" | sha256sum)
else
  hash=$(printf '%s' "$seed" | shasum -a 256)
fi
printf 'leak%s' "${hash:0:32}"
