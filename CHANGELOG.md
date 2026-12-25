# Changelog

All notable changes to this project are documented in this file.

## v0.1.0 (2026-12-25)

### Added

- Offline `i18n_guard` CLI with `check` command, `--config`, `--root`, and
  `--json` output.
- Locale table loading from Dart top-level `Map<String, String>` declarations
  (multiple files per locale, raw/triple/adjacent strings, same-file spreads)
  and flat JSON locale files.
- Key parity checks (`missingLocaleKey`, `extraLocaleKey`), placeholder parity
  checks (`placeholderMismatch`), and literal source key checks
  (`missingSourceKey`) with default patterns for `.s`, `strings`, and
  `strings.get`.
- Hardcoded string literal detection for Dart (analyzer AST) and JS/TS (lexer
  that ignores comments, regex bodies, and handles templates/escapes), with
  configurable scripts/patterns, per-check source overrides, and path/text
  allowlists.
- Fixture-based test suite covering key parity, placeholders, source keys,
  raw/triple strings, comments, Dart/JS hardcoded CJK, JSON locales, multi-file
  Dart tables, allowlists, clean passes, JSON output, and exit codes.
- PullRead real-world example configuration and validation script with temp-copy
  mutation checks.
- README, MIT license, and CI workflow.
