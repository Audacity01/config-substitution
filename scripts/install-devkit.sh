#!/usr/bin/env bash
# Installs devkit for this action and writes the path of the executable to GITHUB_OUTPUT.
#
# With a .NET 10 or newer SDK on the runner, it installs the devkit-cli .NET tool from NuGet with
# `dotnet tool install --tool-path`. Without one, it downloads the native binary for the runner's operating system
# and architecture from the devkit GitHub release, and uses it only if its SHA-256 hash matches the release's
# SHA256SUMS file.
#
# Environment (action.yml sets all of them, so a job's own variables cannot change them):
#   DEVKIT_VERSION           the devkit-cli version, such as 1.3.0-rc.1 (required)
#   DEVKIT_NUGET_SOURCE      an extra NuGet source, a feed URL or a local folder (optional; for testing)
#   DEVKIT_INSTALL_METHOD    auto (default), nuget or binary
#   DEVKIT_RELEASE_BASE_URL  where release assets are downloaded from
#                            (default: https://github.com/Audacity01/devkit/releases/download)
#   RUNNER_TEMP, RUNNER_OS, RUNNER_ARCH and GITHUB_OUTPUT are set by the runner.
#
# Outputs: path (the devkit executable), method (nuget or binary) and dotnet-root (the .NET installation that runs
# the tool; empty for the binary).
#
# This script is the same in Audacity01/appsettings-validate and Audacity01/config-substitution. It runs on bash 3.2
# (macOS) and later, and on Git Bash on Windows.

set -euo pipefail

version=${DEVKIT_VERSION:-}
source_dir=${DEVKIT_NUGET_SOURCE:-}
method=${DEVKIT_INSTALL_METHOD:-auto}
release_base=${DEVKIT_RELEASE_BASE_URL:-https://github.com/Audacity01/devkit/releases/download}

# Prints a workflow error command; the message is escaped as @actions/core escapes it.
fail() {
  local message=$1 percent='%'
  message=${message//"$percent"/%25}
  message=${message//$'\r'/%0D}
  message=${message//$'\n'/%0A}
  printf '::error title=devkit install::%s\n' "$message"
  exit 1
}

# A Windows path for native programs on Git Bash; the path unchanged elsewhere.
native_path() {
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -w "$1"
  else
    printf '%s' "$1"
  fi
}

lower() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

semver='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$'
[[ $version =~ $semver ]] ||
  fail "devkit-version '$version' is not a version such as 1.3.0 or 1.3.0-rc.1."

case $method in
  auto | nuget | binary) ;;
  *) fail "The install method '$method' is not one of auto, nuget or binary." ;;
esac

case $release_base in
  https://* | file://*) ;;
  *) fail "The release URL must start with https:// (or file:// in tests)." ;;
esac

os=${RUNNER_OS:-}
if [[ -z $os ]]; then
  case $(uname -s) in
    Linux) os=Linux ;;
    Darwin) os=macOS ;;
    MINGW* | MSYS* | CYGWIN*) os=Windows ;;
    *) os=$(uname -s) ;;
  esac
fi
arch=${RUNNER_ARCH:-}
if [[ -z $arch ]]; then
  case $(uname -m) in
    x86_64 | amd64) arch=X64 ;;
    aarch64 | arm64) arch=ARM64 ;;
    *) arch=$(uname -m) ;;
  esac
fi

temp=${RUNNER_TEMP:-}
if [[ -z $temp ]]; then
  temp=$(mktemp -d)
fi
if command -v cygpath >/dev/null 2>&1; then
  temp=$(cygpath -u "$temp")
fi

exe_name=devkit
if [[ $os == Windows ]]; then
  exe_name=devkit.exe
fi
tool_dir="$temp/devkit/$version"
exe="$tool_dir/$exe_name"

# Prints the root of the .NET installation whose newest SDK is version 10 or later; fails if there is none.
dotnet_sdk_root() {
  command -v dotnet >/dev/null 2>&1 || return 1
  local sdks line sdk_version major path root=''
  sdks=$(dotnet --list-sdks 2>/dev/null) || return 1
  while IFS= read -r line; do
    line=${line%$'\r'}
    sdk_version=${line%% *}
    major=${sdk_version%%.*}
    [[ $major =~ ^[0-9]+$ ]] || continue
    ((major >= 10)) || continue
    path=${line#*\[}
    path=${path%\]}
    root=${path%[/\\]sdk}
  done <<<"$sdks"
  [[ -n $root ]] || return 1
  printf '%s' "$root"
}

# Prints the version that the executable reports, without build metadata.
reported_version() {
  local out
  if [[ -n $dotnet_root && -z ${DOTNET_ROOT:-} ]]; then
    out=$(DOTNET_ROOT=$dotnet_root "$exe" --version 2>/dev/null) || return 1
  else
    out=$("$exe" --version 2>/dev/null) || return 1
  fi
  out=${out%%+*}
  out=${out//$'\r'/}
  out=${out//$'\n'/}
  printf '%s' "$out"
}

download() {
  local args=(--fail --silent --show-error --location --proto '=https,file' --proto-redir '=https'
    --retry 3 --retry-delay 2 --output "$2")
  local help
  if [[ $os == Windows ]]; then
    # Windows' TLS stack fails when it cannot reach a certificate revocation server, which corporate proxies block.
    help=$(curl --help all 2>/dev/null || true)
    if [[ $help == *--ssl-revoke-best-effort* ]]; then
      args+=(--ssl-revoke-best-effort)
    fi
  fi
  curl "${args[@]}" "$1"
}

sha256_of() {
  local out
  if command -v sha256sum >/dev/null 2>&1; then
    out=$(sha256sum "$1")
  elif command -v shasum >/dev/null 2>&1; then
    out=$(shasum -a 256 "$1")
  else
    out=$(openssl dgst -sha256 -r "$1")
  fi
  out=${out%% *}
  out=${out#\\}
  lower "$out"
}

# shellcheck disable=SC2016 # $env:... is PowerShell's, expanded by PowerShell.
extract() {
  local archive=$1 dest=$2
  case $archive in
    *.tar.gz)
      tar -xzf "$archive" -C "$dest"
      ;;
    *.zip)
      if command -v unzip >/dev/null 2>&1; then
        unzip -q "$archive" -d "$dest"
      elif command -v pwsh >/dev/null 2>&1; then
        DEVKIT_ZIP=$(native_path "$archive") DEVKIT_DEST=$(native_path "$dest") pwsh -NoLogo -NoProfile -NonInteractive \
          -Command 'Expand-Archive -LiteralPath $env:DEVKIT_ZIP -DestinationPath $env:DEVKIT_DEST'
      elif command -v powershell >/dev/null 2>&1; then
        DEVKIT_ZIP=$(native_path "$archive") DEVKIT_DEST=$(native_path "$dest") powershell -NoLogo -NoProfile \
          -NonInteractive -Command 'Expand-Archive -LiteralPath $env:DEVKIT_ZIP -DestinationPath $env:DEVKIT_DEST'
      else
        fail "Cannot extract ${archive##*/}: none of unzip, pwsh and powershell is available."
      fi
      ;;
  esac
}

install_nuget() {
  local work tool_path
  tool_path=$(native_path "$tool_dir")
  local args=(tool install devkit-cli --tool-path "$tool_path" --version "$version")
  if [[ -n $source_dir ]]; then
    args+=(--add-source "$source_dir")
  fi
  echo "Installing devkit-cli $version with dotnet tool install (.NET SDK in $dotnet_root)"
  # Run from an empty directory, so that the runner's NuGet configuration applies, not a nuget.config in the
  # repository being checked, which may list only private feeds.
  work=$(mktemp -d "$temp/devkit-install.XXXXXX")
  if ! (cd "$work" && DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1 dotnet "${args[@]}"); then
    fail "dotnet tool install devkit-cli --version $version failed; the log above has the reason."
  fi
  rm -rf "$work"
}

install_binary() {
  local rid ext asset base work expected actual bin='' found
  case $os/$arch in
    Linux/X64) rid=linux-x64 ;;
    Linux/ARM64) rid=linux-arm64 ;;
    macOS/X64) rid=osx-x64 ;;
    macOS/ARM64) rid=osx-arm64 ;;
    Windows/X64) rid=win-x64 ;;
    Windows/ARM64) rid=win-arm64 ;;
    *) fail "No devkit binary is built for $os on $arch. Install the .NET 10 SDK first (actions/setup-dotnet with dotnet-version: 10.0.x), so that the action installs the devkit-cli tool instead." ;;
  esac
  ext=tar.gz
  if [[ $rid == win-* ]]; then
    ext=zip
  fi
  asset="devkit-v$version-$rid.$ext"
  base="${release_base%/}/v$version"
  work=$(mktemp -d "$temp/devkit-download.XXXXXX")

  echo "No .NET 10 or newer SDK found; downloading $asset from the devkit v$version release"
  download "$base/SHA256SUMS" "$work/SHA256SUMS" ||
    fail "Could not download SHA256SUMS of devkit v$version. Check that v$version is a devkit release, or install the .NET 10 SDK first (actions/setup-dotnet), so that the action installs devkit-cli from NuGet."
  expected=$(awk -v name="$asset" '$2 == name || $2 == "*" name { print $1; exit }' "$work/SHA256SUMS")
  expected=$(lower "$expected")
  [[ $expected =~ ^[0-9a-f]{64}$ ]] ||
    fail "devkit v$version has no binary for $rid ($asset is not in its SHA256SUMS). Install the .NET 10 SDK first (actions/setup-dotnet with dotnet-version: 10.0.x), so that the action installs the devkit-cli tool instead."
  download "$base/$asset" "$work/$asset" || fail "Could not download $asset of devkit v$version."
  actual=$(sha256_of "$work/$asset")
  [[ $actual == "$expected" ]] ||
    fail "The SHA-256 hash of $asset is $actual, but SHA256SUMS of devkit v$version lists $expected. The download was not used."
  echo "SHA-256 matches SHA256SUMS: $actual  $asset"

  mkdir "$work/files"
  extract "$work/$asset" "$work/files"
  while IFS= read -r found; do
    bin=$found
    break
  done < <(find "$work/files" -type f \( -name devkit -o -name devkit.exe \))
  [[ -n $bin ]] || fail "$asset has no devkit executable."
  mkdir -p "$tool_dir"
  cp "$bin" "$exe"
  chmod +x "$exe"
  rm -rf "$work"
}

write_outputs() {
  if [[ -n ${GITHUB_OUTPUT:-} ]]; then
    {
      echo "path=$exe"
      echo "method=$method"
      echo "dotnet-root=$dotnet_root"
    } >>"$GITHUB_OUTPUT"
  else
    echo "path=$exe"
    echo "method=$method"
    echo "dotnet-root=$dotnet_root"
  fi
}

dotnet_root=''
case $method in
  auto)
    if dotnet_root=$(dotnet_sdk_root); then
      method=nuget
    else
      dotnet_root=''
      method=binary
    fi
    ;;
  nuget)
    dotnet_root=$(dotnet_sdk_root) ||
      fail "Installing devkit-cli from NuGet needs a .NET 10 or newer SDK on the runner (actions/setup-dotnet with dotnet-version: 10.0.x)."
    ;;
esac

# A second step of the same job, such as config-substitution after appsettings-validate, reuses the installation.
if [[ -f $exe ]] && [[ $(reported_version || true) == "$version" ]]; then
  echo "devkit $version is already installed: $exe"
  write_outputs
  exit 0
fi

if [[ $method == nuget ]]; then
  install_nuget
else
  install_binary
fi

got=$(reported_version) || fail "The installed devkit ($exe) does not run."
[[ $got == "$version" ]] || fail "The installed devkit reports version $got, not $version."
echo "devkit $version is ready ($method): $exe"
write_outputs
