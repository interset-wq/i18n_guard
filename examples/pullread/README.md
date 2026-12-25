# PullRead example configuration

This directory contains a configuration that mirrors PullRead's existing
localization guard scope.

## Files

- `i18n_guard.json`: configuration with paths relative to a PullRead checkout.
- `validate.sh`: runs the guard against a real PullRead checkout (read-only),
  copies its sources into `temp/pullread_validation`, and applies mutations to
  verify that drift is caught.

## Usage

From the `i18n_guard` repository:

```sh
./examples/pullread/validate.sh /path/to/pullread
```

Or without the script:

```sh
dart run bin/i18n_guard.dart check \
  --config examples/pullread/i18n_guard.json \
  --root /path/to/pullread
```

If run from the PullRead repository itself, point `--config` at this file or
copy it into that repository and run `dart run i18n_guard check --config
i18n_guard.json` from the PullRead root. Paths in the config are resolved
relative to the analysis root (`--root`, or cwd).

## Scope notes

- Locale tables: `lib/src/i18n/app_strings_en.dart` +
  `lib/src/i18n/app_strings_extra_en.dart` for `en`, and
  `lib/src/i18n/app_strings_zh.dart` +
  `lib/src/i18n/app_strings_extra_zh.dart` for `zh`.
- Key usage: default patterns across `lib/` (locale files excluded).
- Hardcoded strings: `lib/src` Dart files and `assets/reader` JS files, with:
  - `lib/src/ui/settings/settings_search.dart` allowlisted by path (intentional
    bilingual search catalog).
  - `已取消克隆` allowlisted by exact text (internal cancellation sentinel).
  - `lib/src/i18n/**` and `assets/reader/vendor/**` excluded.
  - `lib/main.dart` intentionally not in the hardcoded-string roots because its
    Chinese literals are startup/error logging strings outside PullRead's
    existing no-hardcoded-CJK test scope; its key usages are still scanned via
    the `lib/` key-usage root.
- Comments in `assets/reader/reader.js` are ignored by the JS lexer.
