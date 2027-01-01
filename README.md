# i18n_guard

`i18n_guard` is an offline localization drift guard for Dart/Flutter apps and
hybrid Dart + WebView/JS/TS projects. It reads locale tables from Dart maps or
JSON, scans source files with real Dart AST parsing and a JavaScript/TypeScript
lexer, and fails CI when translations, placeholders, literal keys, or
hardcoded script text drift apart.

## The problem

Localization tends to rot in places that ordinary analyzers do not check:

- A key is added to the English table but not to Chinese (or vice versa).
- A translation drops `{count}`, renames `{name}`, or adds an unexpected
  placeholder.
- A widget calls `context.s('foo.bar')` after the key was renamed or removed.
- A new Chinese string literal slips into Dart UI code or a bundled WebView
  JavaScript frontend instead of going through the string table.
- Custom projects maintain this with one-off tests that are not reusable across
  repositories.

`i18n_guard` packages those checks into one deterministic, dependency-light CLI
that runs offline in CI and does not require the Flutter SDK.

## What it checks

1. **Locale key parity** - every key in the default locale exists in every other
   locale, and every non-default locale key exists in the default table.
2. **Placeholder parity** - for every shared key, the set of `{placeholder}`
   names matches the default locale (for example `{count}`, `{name}`).
3. **Literal source key usage** - literal keys at configured call patterns
   (default: `.s('key')`, `strings('key')`, `strings.get('key')`) in Dart and
   JS/TS call expressions must exist in the default locale table. Key patterns
   can be scoped to specific languages.
4. **Hardcoded script strings** - string literals in Dart and JS/TS sources
   containing configured scripts (default: `cjk`, i.e. Han ideographs) are
   reported. Comments, regex literal bodies, locale files, excluded paths, and
   allowlisted files/literals are ignored.
5. **Source parse errors** - Dart syntax errors in scanned sources are surfaced
   as diagnostics instead of being silently skipped.

## Requirements

- Dart SDK `^3.13` (developed and tested with Dart 3.14)
- No Flutter SDK required

## Installation

Activate the CLI from pub.dev:

```sh
dart pub global activate i18n_guard
```

Then run:

```sh
i18n_guard check --config i18n_guard.json
```

Or add it as a dev dependency in a Dart/Flutter project:

```sh
dart pub add --dev i18n_guard
dart run i18n_guard check --config i18n_guard.json
```

### From source (alternative)

```sh
dart pub global activate --source path /path/to/i18n_guard
# or run without global activation from a source checkout:
dart run bin/i18n_guard.dart check --config i18n_guard.json
```

## Quick start

Create `i18n_guard.json` at the root of the project you want to guard:

```json
{
  "locales": {
    "en": {
      "default": true,
      "dart": ["lib/src/i18n/en.dart"],
      "json": ["assets/i18n/en.json"]
    },
    "zh": {
      "dart": ["lib/src/i18n/zh.dart"],
      "json": ["assets/i18n/zh.json"]
    }
  },
  "sources": {
    "roots": ["lib", "assets/reader"],
    "include": ["**/*.dart", "**/*.js", "**/*.ts"],
    "exclude": ["lib/src/i18n/**", "**/vendor/**"]
  },
  "keyUsagePatterns": [
    "\\.s\\(\\s*'([^']+)'",
    "\\bstrings\\(\\s*'([^']+)'",
    "\\bstrings\\.get\\(\\s*'([^']+)'"
  ],
  "hardcodedStrings": {
    "scripts": ["cjk"],
    "allowlist": [
      {
        "path": "lib/src/ui/settings/settings_search.dart",
        "reason": "Intentional bilingual search catalog"
      },
      {
        "text": "DEBUG_ONLY_SENTINEL",
        "reason": "Internal sentinel, not user-facing UI text"
      }
    ]
  }
}
```

Then run:

```sh
i18n_guard check --config i18n_guard.json
```

## CLI usage

```text
i18n_guard check --config <path> [--root <dir>] [--format <text|json|github>]
i18n_guard --help
i18n_guard --version
```

- `check` runs all configured checks.
- `--config`, `-c`: path to the JSON config. Defaults to `i18n_guard.json`
  relative to the current working directory.
- `--root`: overrides the analysis root directory. When omitted, the config's
  top-level `root` field is resolved relative to the config file, and when that
  is absent the current working directory is used. All relative paths in the
  config (locale files, source roots, glob patterns, allowlist paths) resolve
  against the analysis root.
- `--format`, `-f`: output format. `text` (default) prints human-readable
  diagnostics, `json` prints a machine-readable report, and `github` (alias
  `github-actions`) emits GitHub Actions workflow command annotations.
- `--json`: alias for `--format json` (kept for backward compatibility).

Exit codes:

| Code | Meaning |
| --- | --- |
| `0` | Clean: all checks passed |
| `1` | Violations found (diagnostics were printed) |
| `2` | Usage, configuration, or setup error |

Human output uses the format `file:line: message (code)` followed by a summary:

```text
lib/i18n/zh.dart:3: placeholder mismatch for key 'items.count' in locale 'zh': missing {count}; unexpected {total} (placeholderMismatch)
lib/app.dart:9: source key 'missing.source.key' is missing from default locale 'en' (missingSourceKey)
i18n_guard: FAILED - 2 issue(s) [placeholders=1, missingSourceKeys=1]; keys: en=10, zh=9; source keys: 5; files scanned: 3
```

JSON output shape:

```json
{
  "ok": false,
  "root": "/absolute/analysis/root",
  "diagnostics": [
    {
      "code": "placeholderMismatch",
      "check": "placeholders",
      "severity": "error",
      "file": "lib/i18n/zh.dart",
      "line": 3,
      "column": 3,
      "message": "placeholder mismatch for key 'items.count' in locale 'zh': missing {count}; unexpected {total}",
      "locale": "zh",
      "key": "items.count"
    }
  ],
  "summary": {
    "defaultLocale": "en",
    "locales": ["en", "zh"],
    "localeKeyCounts": {"en": 10, "zh": 9},
    "sourceKeys": 5,
    "filesScanned": 3,
    "diagnostics": 1,
    "byCheck": {
      "keyParity": 0,
      "placeholders": 1,
      "missingSourceKeys": 0,
      "hardcodedStrings": 0,
      "parse": 0
    }
  }
}
```

Diagnostic codes: `missingLocaleKey`, `extraLocaleKey`, `placeholderMismatch`,
`missingSourceKey`, `hardcodedString`, `parseError`.

## Configuration reference

### `root` (optional)

String path to the analysis root, resolved relative to the config file's
directory. CLI `--root` takes precedence. If neither is set, the current
working directory is used.

### `locales` (required)

Map of locale identifier to a locale object. At least one locale source is
required per locale. Exactly one locale should set `"default": true`; if none
does, the first locale in the map is used as the default.

```json
{
  "en": {
    "default": true,
    "dart": ["lib/src/i18n/en_base.dart", "lib/src/i18n/en_extra.dart"],
    "json": ["assets/i18n/en.json"]
  }
}
```

- `dart`: list of Dart files containing top-level string-map declarations. Every
  top-level `Map<String, String>` (explicitly typed or inferred from string map
  entries) is extracted and merged into the locale table. Multiple files per
  locale are merged in order. Spreads of maps declared earlier in the same file
  are resolved. Raw, triple-quoted, adjacent, and multi-line strings are
  supported through analyzer AST parsing; comments are ignored.
- `json`: list of flat JSON files (`{"key": "value"}`). All files for a locale
  are merged in order. Values must be strings.
- `sources`: optional alternative to `dart`/`json`, a list of
  `{"type": "dart" | "json", "path": "..."}` objects. The two forms can be
  combined.

All configured locale files are automatically excluded from hardcoded-string
scanning.

### `sources` (optional)

Controls which source files are discovered for key-usage scanning and, by
default, hardcoded-string scanning.

```json
{
  "roots": ["lib", "assets/reader"],
  "include": ["**/*.dart", "**/*.js", "**/*.ts"],
  "exclude": ["lib/src/i18n/**", "**/vendor/**"]
}
```

- `roots`: directories relative to the analysis root. Default: `["lib"]`.
  A missing configured root is a configuration error.
- `include`: glob patterns matched against paths relative to the analysis root.
  Default: Dart, JS/JSX/MJS/CJS, and TS/TSX/MTS/CTS files.
- `exclude`: glob patterns matched against paths relative to the analysis root.
  A plain path without glob characters also excludes that path and its
  descendants.
- `sources` may also be given as a list of root paths for brevity.

### `keyUsagePatterns` (optional)

List of regular expressions that identify literal key usages in **Dart and
JS/TS** call expressions. Defaults:

```json
[
  "\\.s\\(\\s*'([^']+)'",
  "\\bstrings\\(\\s*'([^']+)'",
  "\\bstrings\\.get\\(\\s*'([^']+)'"
]
```

Each list item may be either a regex string (which applies to all supported
source languages) or an object with `pattern` and an optional `languages`
array for per-language scoping:

```json
[
  "\\bcontext\\.s\\(\\s*'([^']+)'",
  {
    "pattern": "\\buiLabel\\(\\s*['\"]([^'\"]+)['\"]",
    "languages": ["javascript", "typescript"]
  },
  {
    "pattern": "\\bstrings\\.get\\(\\s*'([^']+)'",
    "languages": ["dart"]
  }
]
```

- `pattern` (required): the regular expression source.
- `languages` (optional): list of source languages the pattern applies to.
  Supported names: `dart`, `javascript` (alias `js`, `jsx`), and `typescript`
  (alias `ts`, `tsx`). Omit `languages` to apply the pattern to every language.
  A non-empty language list is required when the field is present.

For **Dart**, the scanner uses the analyzer AST to find call expressions and
their first string argument. For **JS/TS**, it uses the lexer token stream to
find direct identifier or dotted member call expressions (`fn(...)`,
`obj.fn(...)`, `strings.get(...)`) whose first argument is a string or
expression-free template literal, skipping comments, regex literal bodies, and
ordinary string literals. In both languages patterns are matched against a
canonical call string such as `context.s('key')` or `strings.get("key")`.
This makes raw/triple-quoted Dart strings, double-quoted JS strings, escape
sequences, and expression-free JS template literals work correctly. Template
literals with `${...}` are not treated as literal keys, but code inside their
interpolations is still scanned for calls. A pattern must capture the key
either through a named group `(?<key>...)` or the first capturing group. Set
`"keyUsagePatterns": []` to disable source key usage checking.

### `hardcodedStrings` (optional)

Either a boolean (`false` disables the check) or an object:

```json
{
  "enabled": true,
  "scripts": ["cjk"],
  "patterns": ["TODO_PROBE_[A-Z]+"],
  "roots": ["lib/src", "assets/reader"],
  "include": ["**/*.dart", "**/*.js", "**/*.ts"],
  "exclude": ["lib/src/i18n/**", "assets/reader/vendor/**"],
  "allowlist": [
    {"path": "lib/src/ui/settings/settings_search.dart", "reason": "bilingual catalog"},
    {"text": "已取消克隆", "reason": "internal sentinel"},
    {"path": "lib/src/foo.dart", "text": "Debug label", "reason": "scoped exception"}
  ]
}
```

- `enabled`: boolean, default `true`.
- `scripts`: list of built-in script detectors. Default `["cjk"]`.
  Supported: `cjk` / `han` (Han ideographs), `hiragana`, `katakana`, `hangul`,
  `cyrillic`, `arabic`, `hebrew`, `devanagari`, `nonAscii`. `cjk` intentionally
  targets Han ideographs, not fullwidth punctuation, so separators such as
  `，` in parsing code do not trigger localization errors.
- `patterns`: optional list of custom regexes; any match is reported as a
  hardcoded string.
- `roots` / `include`: optional overrides for hardcoded scanning only. When
  omitted, hardcoded scanning uses `sources`. This lets you scan source key
  usage across `lib/` while limiting hardcoded-string checks to `lib/src` and
  `assets/reader`.
- `exclude`: additional exclude globs applied to hardcoded scanning on top of
  `sources.exclude`.
- `allowlist`: intentional exceptions.
  - `path`: glob relative to the analysis root. With no `text`, the entire file
    is skipped for hardcoded-string checks.
  - `text`: exact decoded string literal value. If `path` is also present, the
    exception only applies to matching files.
  - `reason`: optional documentation string (not used for matching).

## Parsing behavior

- **Dart**: parsed with `package:analyzer` (`parseString`) for source files and
  locale tables. Comments, raw strings (`r'...'`), triple-quoted strings,
  adjacent strings, and interpolated strings are handled by the AST rather than
  regexes.
- **JS/TS**: a lightweight lexer skips `//` and `/* ... */` comments, handles
  quoted strings, template literals with nested `${...}` expressions, escape
  sequences (including `\uXXXX` and `\u{...}`), and avoids treating regex
  literal bodies as strings. The same token stream drives both hardcoded-string
  detection and literal source key usage detection; comments, regex bodies,
  and standalone string literals cannot trigger key-usage checks.
- **JSON locale files**: decoded with `dart:convert`.

## Real-world style example

`example/dart_webview_app/` contains a self-contained Dart + JavaScript
example project and a matching configuration. It demonstrates the common setup:
separate locale Dart tables, Dart/JS key usage scanning, and hardcoded-script
detection for bundled WebView assets.

Run the bundled validation script:

```sh
./example/dart_webview_app/validate.sh
```

The script runs a clean check against the bundled project, copies it to a
disposable scratch directory, applies a few mutations, and confirms that the
expected diagnostics are reported:

| Mutation | Expected diagnostic |
| --- | --- |
| Remove a translation key from the non-default locale | `missingLocaleKey` |
| Change a placeholder in the non-default locale | `placeholderMismatch` |
| Add a literal source key missing from the default locale | `missingSourceKey` |
| Add a hardcoded CJK string literal in Dart/JS source | `hardcodedString` |

You can also run the guard manually against the bundled project:

```sh
dart run bin/i18n_guard.dart check \
  --config example/dart_webview_app/i18n_guard.json \
  --root example/dart_webview_app/project
```

## GitHub Actions example

```yaml
name: i18n

on:
  push:
  pull_request:

jobs:
  i18n-guard:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: dart-lang/setup-dart@v1
        with:
          sdk: stable
      - name: Install i18n_guard
        run: dart pub global activate i18n_guard
      - name: Run localization guard
        run: i18n_guard check --config i18n_guard.json --format github
```

If you prefer to pin or run from a local checkout, activate from a source path
instead (`dart pub global activate --source path .i18n_guard`) and run
`i18n_guard check --config i18n_guard.json --root . --format github`.

## Relationship to Flutter `gen-l10n` / ARB

Flutter's `gen-l10n` and ARB flow generates typed localization APIs from ARB
files, while `i18n_guard` is a **verification** tool for source and locale
tables:

- It complements `gen-l10n`/ARB projects by guarding literal call sites,
  placeholder parity, and hardcoded strings in Dart and bundled JS/TS.
- It also supports projects that keep hand-written `Map<String, String>` Dart
  tables or JSON locale files without requiring generated localization code or
  the Flutter SDK.
- It does not generate code, convert between ARB/JSON/Dart, or replace
  `gen-l10n`; it can run alongside either system in CI.
- Flat JSON tables are expected; ARB metadata or nested JSON structures need to
  be flattened/exported before use.

## Limitations

- **Literal call key usage only**: `keyUsagePatterns` matches literal keys in
  Dart calls and direct JS/TS identifier/member call expressions. Dynamic keys,
  JS/TS templates with `${...}` interpolation, and computed or parenthesized
  callees are not resolved as literal keys. For projects with custom JS/TS
  localization wrappers, configure matching patterns scoped to the appropriate
  languages.
- Dart locale extraction reads top-level map literals in configured locale
  files. Complex runtime maps, imports/re-exports, or cross-file spreads are
  not evaluated; list all map files per locale.
- JSON locale files must be flat objects with string values.
- Hardcoded-string checks inspect string/template literal values only. JSX text
  nodes, HTML files, dynamically built strings beyond literal concatenation,
  and regex literal bodies are not treated as user-facing strings.
- Dart interpolated strings are reported once using their visible literal parts
  (expressions are represented as `${...}` in the diagnostic preview), and
  nested literal expressions are scanned separately.
- The default `cjk` detector matches Han ideographs; configure other script
  names or custom `patterns` for kana, Hangul, Cyrillic, etc.
- No auto-fix, unused-key detection within the default locale, key ordering
  enforcement, or translation generation.

## Versioning

Releases follow [Semantic Versioning](https://semver.org/). Starting with
1.0.0, the CLI flags, `i18n_guard.json` configuration schema, exit codes and
diagnostic output formats are stable public contracts: breaking changes require
a new major version, while new options and diagnostics are minor releases.

## Development

```sh
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze
dart test
./example/dart_webview_app/validate.sh
```

## License

MIT - see [LICENSE](LICENSE).
