# Security policy

## Supported versions

Only the latest release receives fixes.

## Reporting a vulnerability

Please report vulnerabilities privately through GitHub's
[private vulnerability reporting](https://github.com/Audacity01/config-substitution/security/advisories/new)
(Security tab, then "Report a vulnerability"). Do not open a public issue for a security problem, and never paste a
secret into an issue. A problem in devkit itself belongs in
[devkit's advisories](https://github.com/Audacity01/devkit/security/advisories/new).

## What the action does

- It installs devkit-cli, the version given by `devkit-version`, with `dotnet tool install` from the runner's NuGet
  sources (nuget.org on GitHub-hosted runners). Without a .NET 10 or newer SDK, it downloads the native binary of that
  devkit release from github.com and uses it only if its SHA-256 hash matches the release's `SHA256SUMS` file.
- It then runs `devkit config substitute`, which reads every environment variable of the step, because it matches
  their names with keys, writes only the files that `files` selects, makes no network calls and never prints a value:
  its output and its errors name files, keys and variables only. CI checks this by searching its own logs for the
  values it substituted.
- Inputs reach its scripts through environment variables; no input is expanded inside shell code. The action uses no
  other actions and adds no variable of its own to the substitution.
