# Changelog

All notable changes to this project are documented in this file.

## Unreleased

### Added

- Literal source key usage checking for JavaScript/TypeScript call expressions:
  `keyUsagePatterns` now scans JS/TS calls using the JS/TS lexer, ignores
  comments, regex bodies, and ordinary string literals, decodes escape
  sequences, supports expression-free template literals, and reports
  `missingSourceKey` with file/line/column locations.
- Optional per-pattern language scoping via `keyUsagePatterns` objects with
  `pattern` and `languages` (`dart`, `javascript`/`js`, `typescript`/`ts`).
  Existing regex strings remain supported and apply to every source language.
- Generic JS/TS key-usage fixtures covering present/absent keys, comments,
  regex literals, ordinary strings, escapes, templates, accurate column
  locations, and scoped patterns.

### Changed

- Default `keyUsagePatterns` now also apply to JS/TS sources; Dart key-usage
  behavior, existing diagnostic fields, JSON shape, and exit codes are
  unchanged.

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
