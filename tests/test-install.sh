#!/usr/bin/env bash
# Tests scripts/install-devkit.sh without NuGet: the native binary from a stand-in release (tests/make-release.sh),
# the SHA-256 check, the choice between NuGet and the binary, and the errors. The NuGet install is tested through
# the action itself in CI.
#
# Usage: tests/test-install.sh <output directory of make-release.sh> <version>
# Writes binary=<path of the installed binary> to GITHUB_OUTPUT when it is set.
#
# This script is the same in Audacity01/appsettings-validate and Audacity01/config-substitution.

set -euo pipefail

if (($# != 2)); then
  echo "usage: $0 <output directory of make-release.sh> <version>" >&2
  exit 2
fi
releases=$(cd "$1" && pwd)
version=$2
here=$(cd "$(dirname "$0")" && pwd)
install="$here/../scripts/install-devkit.sh"
temp_root=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
if command -v cygpath >/dev/null 2>&1; then
  temp_root=$(cygpath -u "$temp_root")
fi
work=$(mktemp -d "$temp_root/install-tests.XXXXXX")
failures=0
passes=0

file_url() {
  if command -v cygpath >/dev/null 2>&1; then
    printf 'file:///%s' "$(cygpath -m "$1")"
  else
    printf 'file://%s' "$1"
  fi
}

# A dotnet that only has a .NET 8 SDK, which the action must not use.
mkdir -p "$work/old-dotnet"
printf '#!/usr/bin/env bash\necho "8.0.416 [/opt/old-dotnet/sdk]"\n' >"$work/old-dotnet/dotnet"
chmod +x "$work/old-dotnet/dotnet"
old_dotnet_path="$work/old-dotnet:$PATH"

# Copies of the release: one with a changed archive, one whose SHA256SUMS lacks the archive, and none at all.
cp -R "$releases" "$work/tampered"
for archive in "$work/tampered/v$version"/devkit-*; do
  printf 'x' >>"$archive"
done
cp -R "$releases" "$work/incomplete"
: >"$work/incomplete/v$version/SHA256SUMS"
mkdir -p "$work/empty"

# run_case NAME EXPECTED_EXIT_CODE EXPECTED_TEXT [VARIABLE=VALUE...]
# Runs the install script with the given variables and a RUNNER_TEMP of its own: NAME up to a '#', so that
# "a#again" runs in the RUNNER_TEMP of case "a".
run_case() {
  local name=$1 expected_code=$2 expected_text=$3 code=0
  shift 3
  local temp="$work/cases/${name%%#*}"
  mkdir -p "$temp"
  : >"$temp/output"
  env RUNNER_TEMP="$temp" GITHUB_OUTPUT="$temp/output" DEVKIT_VERSION="$version" DEVKIT_NUGET_SOURCE= \
    DEVKIT_INSTALL_METHOD=binary DEVKIT_RELEASE_BASE_URL="$(file_url "$releases")" "$@" \
    bash "$install" >"$temp/log" 2>&1 || code=$?
  if [[ $code == "$expected_code" ]] && grep -qF -- "$expected_text" "$temp/log"; then
    passes=$((passes + 1))
    echo "ok   $name"
  else
    failures=$((failures + 1))
    echo "FAIL $name: exit code $code (expected $expected_code), expected the text: $expected_text"
    # Indented, so that the runner does not read ::error lines in the log as workflow commands.
    sed 's/^/     | /' "$temp/log"
  fi
}

output_of() {
  sed -n "s/^$2=//p" "$work/cases/$1/output"
}

run_case auto-without-sdk 0 'SHA-256 matches SHA256SUMS' DEVKIT_INSTALL_METHOD=auto PATH="$old_dotnet_path"
if [[ $(output_of auto-without-sdk method) == binary ]]; then
  echo "ok   auto-without-sdk chose the binary"
  passes=$((passes + 1))
else
  echo "FAIL auto-without-sdk did not report method=binary"
  failures=$((failures + 1))
fi
binary=$(output_of auto-without-sdk path)
run_case 'auto-without-sdk#again' 0 "devkit $version is already installed" DEVKIT_INSTALL_METHOD=auto PATH="$old_dotnet_path"
run_case binary 0 "devkit $version is ready (binary)"
run_case tampered 1 'The download was not used' DEVKIT_RELEASE_BASE_URL="$(file_url "$work/tampered")"
run_case not-in-sums 1 'has no binary for' DEVKIT_RELEASE_BASE_URL="$(file_url "$work/incomplete")"
run_case no-release 1 'Could not download SHA256SUMS' DEVKIT_RELEASE_BASE_URL="$(file_url "$work/empty")"
run_case http-url 1 'must start with https://' DEVKIT_RELEASE_BASE_URL=http://example.com/releases
run_case bad-version 1 'is not a version' DEVKIT_VERSION='1.3.0; echo injected'
run_case bad-method 1 'is not one of auto, nuget or binary' DEVKIT_INSTALL_METHOD=source
run_case nuget-without-sdk 1 'needs a .NET 10 or newer SDK' DEVKIT_INSTALL_METHOD=nuget PATH="$old_dotnet_path"

for name in tampered not-in-sums no-release; do
  if [[ -e "$work/cases/$name/devkit/$version" ]]; then
    echo "FAIL $name left an installation behind"
    failures=$((failures + 1))
  fi
done

echo "$passes passed, $failures failed"
if ((failures > 0)); then
  exit 1
fi
if [[ -n ${GITHUB_OUTPUT:-} ]]; then
  echo "binary=$binary" >>"$GITHUB_OUTPUT"
else
  echo "binary=$binary"
fi
