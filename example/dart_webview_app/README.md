# Dart + WebView example

This directory contains a self-contained example project and an `i18n_guard`
configuration for a small Dart + JavaScript/WebView-style app.

## Files

- `project/`: a small example project with Dart locale tables, Dart source
  code, and a bundled JavaScript file.
- `i18n_guard.json`: configuration with paths relative to the example project.
- `validate.sh`: runs the guard against the bundled project, copies it to a
  disposable scratch directory, and applies mutations to verify that drift is
  caught.

## Usage

From the `i18n_guard` repository, using the source checkout:

```sh
./example/dart_webview_app/validate.sh
```

To validate an installed CLI from pub.dev instead of the source checkout, set
`I18N_GUARD_BIN`:

```sh
dart pub global activate i18n_guard
I18N_GUARD_BIN=i18n_guard ./example/dart_webview_app/validate.sh
```

You can also pass a compatible project directory as the first argument:

```sh
./example/dart_webview_app/validate.sh /path/to/project
```

To run the guard manually against the bundled project:

```sh
dart run bin/i18n_guard.dart check \
  --config example/dart_webview_app/i18n_guard.json \
  --root example/dart_webview_app/project
```

## What the example covers

- Dart locale tables merged per locale (`en` default, `zh` secondary).
- Literal key usage scanning in Dart and JavaScript call sites.
- Hardcoded CJK string detection in Dart/JS sources, with locale files
  excluded from source scanning.
- Mutations (missing translation, placeholder mismatch, missing source key,
  hardcoded string literal) reported as diagnostics.
