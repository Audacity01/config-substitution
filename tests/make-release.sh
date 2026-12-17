#!/usr/bin/env bash
# Builds a stand-in devkit release for the install tests: a self-contained, single-file devkit for this runner,
# archived and named as devkit's release workflow (release.yml) names its assets, plus a SHA256SUMS file. The tests
# point scripts/install-devkit.sh at it with a file:// URL, so CI neither depends on nor adds to the download counts
# of the real release assets.
#
# Usage: tests/make-release.sh <devkit source directory> <version> <output directory>
# Creates <output directory>/v<version>/devkit-v<version>-<rid>.<tar.gz|zip> and SHA256SUMS.
#
# This script is the same in Audacity01/appsettings-validate and Audacity01/config-substitution.

set -euo pipefail

if (($# != 3)); then
  echo "usage: $0 <devkit source directory> <version> <output directory>" >&2
  exit 2
fi
src=$1
version=$2
out=$3

os=${RUNNER_OS:-$(uname -s)}
arch=${RUNNER_ARCH:-$(uname -m)}
case $os/$arch in
  Linux/X64 | Linux/x86_64) rid=linux-x64 ;;
  Linux/ARM64 | Linux/aarch64) rid=linux-arm64 ;;
  macOS/ARM64 | Darwin/arm64) rid=osx-arm64 ;;
  macOS/X64 | Darwin/x86_64) rid=osx-x64 ;;
  Windows/X64 | MINGW*/x86_64 | MSYS*/x86_64 | CYGWIN*/x86_64) rid=win-x64 ;;
  *)
    echo "make-release.sh: no runtime identifier for $os/$arch" >&2
    exit 2
    ;;
esac

exe=devkit
ext=tar.gz
if [[ $rid == win-* ]]; then
  exe=devkit.exe
  ext=zip
fi
name="devkit-v$version-$rid"
temp_root=${RUNNER_TEMP:-${TMPDIR:-/tmp}}
if command -v cygpath >/dev/null 2>&1; then
  temp_root=$(cygpath -u "$temp_root")
fi
work=$(mktemp -d "$temp_root/make-release.XXXXXX")
dist="$out/v$version"
mkdir -p "$work/staging/$name" "$dist"

dotnet publish "$src/src/DevKit.Cli" -c Release -r "$rid" --self-contained -p:PublishSingleFile=true \
  -p:Version="$version" -o "$work/publish"
cp "$work/publish/$exe" "$src/LICENSE" "$work/staging/$name/"

if [[ $ext == zip ]]; then
  if command -v 7z >/dev/null 2>&1; then
    (cd "$work/staging" && 7z a -tzip "$work/$name.zip" "$name" >/dev/null)
  else
    # shellcheck disable=SC2016 # $env:... is PowerShell's, expanded by PowerShell.
    DEVKIT_SRC=$(cygpath -w "$work/staging/$name") DEVKIT_ZIP=$(cygpath -w "$work/$name.zip") pwsh -NoLogo -NoProfile \
      -NonInteractive -Command 'Compress-Archive -Path $env:DEVKIT_SRC -DestinationPath $env:DEVKIT_ZIP'
  fi
else
  tar -czf "$work/$name.tar.gz" -C "$work/staging" "$name"
fi
mv "$work/$name.$ext" "$dist/"

(
  cd "$dist"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -- "$name.$ext" >SHA256SUMS
  else
    shasum -a 256 -- "$name.$ext" >SHA256SUMS
  fi
  cat SHA256SUMS
)
rm -rf "$work"
