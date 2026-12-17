# Changelog

Notable changes to this action. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
action uses [Semantic Versioning](https://semver.org/): `v1` moves to the latest `v1.x.y` release.

## [Unreleased]

### Added

- The action: sets existing keys in JSON and JSONC files from the step's environment variables with
  `devkit config substitute`, as a drop-in for `microsoft/variable-substitution@v1`: the same comma-separated `files`
  input and variable names (`.`, and also `__` and `:`), with comments and formatting kept and values never printed.
  Inputs: `files`, `devkit-version` (default `1.3.0-rc.1`) and the test-only `nuget-source`.
- devkit is installed with `dotnet tool install --tool-path` when the runner has a .NET 10 or newer SDK, and
  otherwise as the native binary of the devkit release, checked against its `SHA256SUMS`.
