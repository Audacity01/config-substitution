# config-substitution

[![CI](https://github.com/Audacity01/config-substitution/actions/workflows/ci.yml/badge.svg)](https://github.com/Audacity01/config-substitution/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A GitHub Action that sets keys in `appsettings.json` and other JSON files from environment variables and secrets at
deploy time. It takes the same `files` input and the same variable names as
[`microsoft/variable-substitution`](https://github.com/microsoft/variable-substitution), follows its JSON rules, and
runs [`devkit config substitute`](https://github.com/Audacity01/devkit/blob/main/docs/config-substitute.md), with the
same behaviour on Linux, Windows and macOS runners.

> **Status: preview, `v0.1.0`.** It runs devkit-cli 1.3.0-rc.1 from nuget.org. `v1.0.0` and the moving `v1` tag follow
> devkit-cli 1.3.0 (planned for 2027-01-12); until then use `@v0.1.0`. CI tests the action on every push against
> devkit's main branch.

## Moving from microsoft/variable-substitution

Change the `uses:` line; the `files` input and the variables stay as they are:

```diff
       - uses: actions/checkout@v7
-      - uses: microsoft/variable-substitution@v1
+      - uses: Audacity01/config-substitution@v0.1.0
         with:
           files: 'publish/appsettings.json'
         env:
           ConnectionStrings.Default: ${{ secrets.DB_CONNECTION }}
           Logging.LogLevel.Default: Warning
```

The archived action still works, and [`devops-actions/variable-substitution`](https://github.com/devops-actions/variable-substitution)
is a maintained fork of it. What this action does differently:

| | microsoft/variable-substitution | config-substitution |
|---|---|---|
| Comments and formatting | Comments removed; the whole file rewritten with four-space indentation | Kept; only the values change |
| Values in the log | Each substituted value is logged (GitHub masks only values it knows are secrets) | Never logged, also not in errors |
| Variable names | `.` between levels | `.`, `__` (as .NET spells them) or `:` |
| Trailing commas | Parse error | Accepted, as .NET accepts them |
| A pattern that matches no file | Logged; the step goes on | Fails the step before any file is written |
| An invalid file among several | Files before it are already written | No file is written |
| Numbers | JavaScript's `Number()`: an empty value becomes `0`, `0x10` becomes `16` | JSON numbers as written; anything else becomes a string |
| XML and YAML files | Supported | Not yet: the step fails with a link to devkit issues [#16](https://github.com/Audacity01/devkit/issues/16) (XML) and [#17](https://github.com/Audacity01/devkit/issues/17) (YAML) |

The rules the two share: a variable such as `ConnectionStrings.Default` names `Default` inside `ConnectionStrings`;
array items are numbered from 0 (`Features.0.Enabled`); names match keys case-sensitively; only keys that already
exist change, and none is added; a value keeps the type of the value it replaces (a number stays a number when the
variable holds one); variables in the `runner`, `system` and `common` namespaces are ignored; and the step fails when
no key matches a variable. devkit's
[full rules](https://github.com/Audacity01/devkit/blob/main/docs/config-substitute.md#how-variable-names-match-keys)
are in its docs.

## Usage

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      # ... build and publish to ./publish ...
      - uses: Audacity01/config-substitution@v0.1.0
        with:
          files: 'publish/appsettings.json'
        env:
          ConnectionStrings__Default: ${{ secrets.DB_CONNECTION }}
          Logging__LogLevel__Default: Warning
          Port: '8080'
```

The log lists each file and the keys set in it, never a value:

```text
publish/appsettings.json
  ConnectionStrings.Default (from ConnectionStrings__Default)
  Logging.LogLevel.Default (from Logging__LogLevel__Default)
  Port
Substituted 3 keys in 1 file.
```

## Inputs

| Input | Default | Description |
|---|---|---|
| `files` | (required) | Comma-separated paths or globs of JSON files, relative to the workspace, as in microsoft/variable-substitution. Globs use git's rules (`**` spans directories). A path or glob that matches no file fails the step |
| `devkit-version` | `1.3.0-rc.1` | The [devkit-cli](https://www.nuget.org/packages/devkit-cli) version to run |
| `nuget-source` | (empty) | For testing this action only (see [CONTRIBUTING.md](CONTRIBUTING.md)). Leave it empty |

The values are the environment variables of the step: its `env:`, and the job's and the workflow's. Every
environment variable takes part, as in microsoft/variable-substitution, so on a Windows runner `Path` would replace a
top-level key named `Path`; read the list of keys in the log once when you adopt the action.

## How devkit is installed

- **With a .NET 10 or newer SDK on the runner** (add `actions/setup-dotnet` with `dotnet-version: 10.0.x` to be
  sure), the action runs `dotnet tool install devkit-cli --version <devkit-version> --tool-path` into
  `$RUNNER_TEMP`. It runs it from an empty directory, so the runner's NuGet configuration applies, not a
  `nuget.config` in your repository that may list only private feeds.
- **Without one,** it downloads the native binary of devkit release `v<devkit-version>` for the runner (Linux x64,
  Windows x64 or macOS arm64) from [GitHub](https://github.com/Audacity01/devkit/releases), and uses it only if its
  SHA-256 hash matches the release's `SHA256SUMS`. Other platforms need the .NET SDK.
- A later step of the same job, such as a second substitution, reuses the installation. To check the files before
  you deploy them, use [appsettings-validate](https://github.com/Audacity01/appsettings-validate).

## Security

- devkit never prints a value, not even in errors; its tests and this repository's CI check that. GitHub itself shows
  a step's `env:` at the top of the step's log, as for any action, so pass secrets as `${{ secrets.NAME }}`, which
  GitHub masks.
- Inputs reach the scripts through `env:`; no input is ever expanded inside shell code. The action adds no variable
  of its own to the substitution.
- Files are written only after every file has been read and substituted, so an invalid file, a pattern that matches
  nothing or two conflicting variables leave every file as it was. Each file is written to a temporary file that is
  renamed over the original, so an interrupted step never leaves a truncated file.
- For supply-chain safety, pin the action to a full commit SHA, as `uses: Audacity01/config-substitution@<sha> # v0.1.0`,
  and let Dependabot update it.
- Report a vulnerability privately: see [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE), copyright 2026 Vaibhav Joshi. devkit is a separate [MIT-licensed](https://github.com/Audacity01/devkit)
project. microsoft/variable-substitution, whose behaviour this action follows, is MIT-licensed by Microsoft; no code
from it is included here.
