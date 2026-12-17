#!/usr/bin/env bash
# Runs `devkit config substitute` for the action (see action.yml).
#
# Environment (set by action.yml):
#   DEVKIT_EXE          the devkit executable (from scripts/install-devkit.sh)
#   DEVKIT_DOTNET_ROOT  the .NET installation that runs the devkit-cli tool; empty for the native binary
#   DEVKIT_FILES        the files input: paths or globs separated by commas (or new lines)
#
# The DEVKIT_* variables are removed before devkit runs, so that the job's and the step's own environment variables,
# and nothing that the action adds, take part in the substitution, as in microsoft/variable-substitution. This script
# never prints a value.
#
# Runs on bash 3.2 (macOS) and later, and on Git Bash on Windows.

set -euo pipefail

exe=${DEVKIT_EXE:?DEVKIT_EXE is not set}
files=${DEVKIT_FILES:-}
dotnet_root=${DEVKIT_DOTNET_ROOT:-}
unset DEVKIT_EXE DEVKIT_FILES DEVKIT_DOTNET_ROOT

if [[ -z ${files//[[:space:],]/} ]]; then
  printf '::error title=config-substitution::%s\n' \
    "The files input is empty: give the JSON files to substitute in, separated by commas, such as 'publish/appsettings.json'."
  exit 2
fi
if [[ -n $dotnet_root && -z ${DOTNET_ROOT:-} ]]; then
  export DOTNET_ROOT=$dotnet_root
fi

code=0
"$exe" config substitute --files "$files" || code=$?
case $code in
  0) ;;
  1)
    printf '::error title=config-substitution::%s\n' \
      "devkit config substitute failed (exit code 1): no key matches a variable, a file is not valid JSON, or two variables name one key with different values; the log has the details."
    ;;
  2)
    printf '::error title=config-substitution::%s\n' \
      "devkit config substitute stopped with a usage error (exit code 2), such as an XML or YAML file, which it does not support yet; the log has the details."
    ;;
  3)
    printf '::error title=config-substitution::%s\n' \
      "devkit config substitute stopped (exit code 3): a path or glob matches no file, or a file cannot be read or written; no file was changed."
    ;;
esac
exit "$code"
