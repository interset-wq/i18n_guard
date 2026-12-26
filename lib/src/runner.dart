import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'config.dart';
import 'dart_support.dart';
import 'diagnostics.dart';
import 'js_support.dart';
import 'key_usage.dart';
import 'path_utils.dart';
import 'source_discovery.dart';

class _LoadedSource {
  _LoadedSource(this.file, this.content, this.lines);

  final SourceFile file;
  final String content;
  final LineIndex lines;
  DartDocument? _dart;
  JsLexResult? _js;

  DartDocument get dart =>
      _dart ??= parseDartDocument(content, file.relativePath);

  JsLexResult get js => _js ??= lexJsSource(content);
}

GuardReport runGuard(GuardConfig config) {
  final diagnostics = <Diagnostic>[];

  // 1. Load and merge locale tables.
  final tables = <String, Map<String, LocaleEntry>>{};
  final localeFiles = <String>{};
  for (final localeEntry in config.locales.entries) {
    final locale = localeEntry.key;
    final localeConfig = localeEntry.value;
    final table = <String, LocaleEntry>{};
    for (final file in localeConfig.dartFiles) {
      final abs = p.normalize(p.absolute(file));
      localeFiles.add(abs);
      final content = File(abs).readAsStringSync();
      final relative = config.relativeToRoot(abs);
      table.addAll(extractDartLocaleEntries(content, relative));
    }
    for (final file in localeConfig.jsonFiles) {
      final abs = p.normalize(p.absolute(file));
      localeFiles.add(abs);
      final content = File(abs).readAsStringSync();
      final relative = config.relativeToRoot(abs);
      table.addAll(_extractJsonLocaleEntries(content, relative));
    }
    tables[locale] = table;
  }
  final defaultLocale = config.defaultLocale;
  final defaultEntries = tables[defaultLocale]!;

  // 2. Check key parity and placeholder parity.
  for (final locale in config.locales.keys) {
    if (locale == defaultLocale) continue;
    final localeEntries = tables[locale]!;
    for (final defaultEntry in defaultEntries.values) {
      final translation = localeEntries[defaultEntry.key];
      if (translation == null) {
        diagnostics.add(
          Diagnostic(
            code: 'missingLocaleKey',
            check: CheckKind.keyParity,
            file: defaultEntry.file,
            line: defaultEntry.line,
            column: defaultEntry.column,
            locale: locale,
            key: defaultEntry.key,
            message:
                "missing key '${defaultEntry.key}' in locale '$locale' "
                "(default locale '$defaultLocale')",
          ),
        );
        continue;
      }
      final expected = _placeholders(defaultEntry.value);
      final actual = _placeholders(translation.value);
      if (!_setsEqual(expected, actual)) {
        final missing = expected.difference(actual).toList()..sort();
        final unexpected = actual.difference(expected).toList()..sort();
        final parts = <String>[];
        if (missing.isNotEmpty) {
          parts.add('missing ${missing.map((name) => '{$name}').join(', ')}');
        }
        if (unexpected.isNotEmpty) {
          parts.add(
            'unexpected ${unexpected.map((name) => '{$name}').join(', ')}',
          );
        }
        diagnostics.add(
          Diagnostic(
            code: 'placeholderMismatch',
            check: CheckKind.placeholders,
            file: translation.file,
            line: translation.line,
            column: translation.column,
            locale: locale,
            key: defaultEntry.key,
            message:
                "placeholder mismatch for key '${defaultEntry.key}' in "
                "locale '$locale': ${parts.join('; ')}",
          ),
        );
      }
    }
    for (final translation in localeEntries.values) {
      if (defaultEntries.containsKey(translation.key)) continue;
      diagnostics.add(
        Diagnostic(
          code: 'extraLocaleKey',
          check: CheckKind.keyParity,
          file: translation.file,
          line: translation.line,
          column: translation.column,
          locale: locale,
          key: translation.key,
          message:
              "key '${translation.key}' in locale '$locale' is not defined "
              "in default locale '$defaultLocale'",
        ),
      );
    }
  }

  // 3. Discover and load source files.
  final baseFiles = discoverSourceFiles(config, skipAbsolutePaths: localeFiles);
  List<SourceFile> hardcodedFiles = const <SourceFile>[];
  if (config.hardcoded.enabled) {
    if (config.hardcoded.roots == null &&
        config.hardcoded.includePatterns == null) {
      hardcodedFiles = baseFiles
          .where((file) => !config.hardcoded.exclude.matches(file.relativePath))
          .toList();
    } else {
      hardcodedFiles = discoverSourceFiles(
        config,
        rootsOverride: config.hardcoded.roots,
        includePatterns:
            config.hardcoded.includePatterns ?? config.include.patterns,
        extraExclude: config.hardcoded.exclude,
        skipAbsolutePaths: localeFiles,
      );
    }
  }

  final allFiles = <String, SourceFile>{};
  for (final file in baseFiles) {
    allFiles[file.absolutePath] = file;
  }
  for (final file in hardcodedFiles) {
    allFiles[file.absolutePath] = file;
  }
  final sortedAllFiles = allFiles.values.toList()
    ..sort((a, b) => a.relativePath.compareTo(b.relativePath));

  final loadedSources = <String, _LoadedSource>{};
  for (final file in sortedAllFiles) {
    final content = File(file.absolutePath).readAsStringSync();
    loadedSources[file.absolutePath] = _LoadedSource(
      file,
      content,
      LineIndex(content),
    );
  }

  final parseReported = <String>{};
  void reportDartParseIssues(_LoadedSource loaded) {
    final doc = loaded.dart;
    if (doc.issues.isEmpty) return;
    if (!parseReported.add(loaded.file.absolutePath)) return;
    for (final issue in doc.issues) {
      final position = doc.lines.positionAt(issue.offset);
      diagnostics.add(
        Diagnostic(
          code: 'parseError',
          check: CheckKind.parse,
          file: loaded.file.relativePath,
          line: position.line,
          column: position.column,
          message: 'could not parse Dart source: ${issue.message}',
        ),
      );
    }
  }

  // 4. Literal key usage check (Dart call AST and JS/TS tokenized calls).
  List<KeyUsagePattern> patternsFor(SourceLanguage language) {
    return config.keyUsagePatterns
        .where((pattern) => pattern.appliesTo(language.name))
        .toList();
  }

  final keyOccurrences = <String, List<KeyUsageOccurrence>>{};
  for (final file in baseFiles) {
    final loaded = loadedSources[file.absolutePath]!;
    List<KeyUsageOccurrence> occurrences;
    if (file.language == SourceLanguage.dart) {
      reportDartParseIssues(loaded);
      occurrences = collectDartKeyUsages(
        loaded.dart,
        file.relativePath,
        patternsFor(file.language),
      );
    } else {
      occurrences = collectJsKeyUsages(
        loaded.js,
        loaded.content,
        file.relativePath,
        loaded.lines,
        patternsFor(file.language),
      );
    }
    for (final occurrence in occurrences) {
      keyOccurrences.putIfAbsent(occurrence.key, () => []).add(occurrence);
    }
  }
  final sortedSourceKeys = keyOccurrences.keys.toList()..sort();
  for (final key in sortedSourceKeys) {
    if (defaultEntries.containsKey(key)) continue;
    final occurrences = keyOccurrences[key]!
      ..sort((a, b) {
        final fileCompare = a.file.compareTo(b.file);
        if (fileCompare != 0) return fileCompare;
        final lineCompare = a.line.compareTo(b.line);
        if (lineCompare != 0) return lineCompare;
        return a.column.compareTo(b.column);
      });
    final first = occurrences.first;
    final usageSuffix = occurrences.length == 1
        ? ''
        : ' (used ${occurrences.length} times)';
    diagnostics.add(
      Diagnostic(
        code: 'missingSourceKey',
        check: CheckKind.missingSourceKeys,
        file: first.file,
        line: first.line,
        column: first.column,
        locale: defaultLocale,
        key: key,
        message:
            "source key '$key' is missing from default locale "
            "'$defaultLocale'$usageSuffix",
      ),
    );
  }

  // 5. Hardcoded script / string literal check.
  if (config.hardcoded.enabled && config.hardcoded.detectors.isNotEmpty) {
    final pathMatchers = <GlobSet>[];
    final textMatchers = <({String text, GlobSet? path, String? reason})>[];
    for (final entry in config.hardcoded.allowlist) {
      final pathGlob = entry.pathGlob;
      if (pathGlob != null && entry.text == null) {
        pathMatchers.add(GlobSet(<String>[pathGlob]));
      } else if (entry.text != null) {
        textMatchers.add((
          text: entry.text!,
          path: pathGlob == null ? null : GlobSet(<String>[pathGlob]),
          reason: entry.reason,
        ));
      }
    }

    bool pathAllowed(String relativePath) =>
        pathMatchers.any((matcher) => matcher.matches(relativePath));

    bool literalAllowed(String relativePath, String text) {
      for (final entry in textMatchers) {
        if (entry.text != text) continue;
        if (entry.path == null || entry.path!.matches(relativePath)) {
          return true;
        }
      }
      return false;
    }

    void checkLiteral({
      required _LoadedSource loaded,
      required String value,
      required int line,
      required int column,
    }) {
      final match = _firstDetectorMatch(config.hardcoded.detectors, value);
      if (match == null) return;
      final relativePath = loaded.file.relativePath;
      if (literalAllowed(relativePath, value)) return;
      diagnostics.add(
        Diagnostic(
          code: 'hardcodedString',
          check: CheckKind.hardcodedStrings,
          file: relativePath,
          line: line,
          column: column,
          literal: value,
          message:
              'hardcoded ${match.detector.label} text in string literal: '
              '"${_preview(value)}"',
        ),
      );
    }

    for (final file in hardcodedFiles) {
      final loaded = loadedSources[file.absolutePath]!;
      if (pathAllowed(file.relativePath)) continue;
      if (file.language == SourceLanguage.dart) {
        reportDartParseIssues(loaded);
        final strings = collectDartStrings(loaded.dart);
        for (final literal in strings) {
          checkLiteral(
            loaded: loaded,
            value: literal.value,
            line: literal.line,
            column: literal.column,
          );
        }
      } else {
        final lexed = loaded.js;
        for (final literal in lexed.strings) {
          final match = _firstDetectorMatch(
            config.hardcoded.detectors,
            literal.value,
          );
          if (match == null) continue;
          final rawOffset = literal.rawOffsetAt(match.match.start);
          final position = loaded.lines.positionAt(rawOffset);
          checkLiteral(
            loaded: loaded,
            value: literal.value,
            line: position.line,
            column: position.column,
          );
        }
      }
    }
  }

  // 6. Deterministic output and summary.
  diagnostics.sort((a, b) {
    final fileCompare = a.file.compareTo(b.file);
    if (fileCompare != 0) return fileCompare;
    final lineCompare = a.line.compareTo(b.line);
    if (lineCompare != 0) return lineCompare;
    final columnCompare = (a.column ?? 0).compareTo(b.column ?? 0);
    if (columnCompare != 0) return columnCompare;
    final checkCompare = a.check.label.compareTo(b.check.label);
    if (checkCompare != 0) return checkCompare;
    final codeCompare = a.code.compareTo(b.code);
    if (codeCompare != 0) return codeCompare;
    return a.message.compareTo(b.message);
  });

  final byCheck = <String, int>{
    for (final kind in CheckKind.values) kind.label: 0,
  };
  for (final diagnostic in diagnostics) {
    byCheck[diagnostic.check.label] =
        (byCheck[diagnostic.check.label] ?? 0) + 1;
  }

  return GuardReport(
    root: config.rootDir,
    diagnostics: diagnostics,
    summary: GuardSummary(
      defaultLocale: defaultLocale,
      locales: config.locales.keys.toList(),
      localeKeyCounts: <String, int>{
        for (final locale in config.locales.keys)
          locale: tables[locale]!.length,
      },
      sourceKeyCount: keyOccurrences.length,
      filesScanned: sortedAllFiles.length,
      diagnosticCount: diagnostics.length,
      byCheck: byCheck,
    ),
  );
}

Map<String, LocaleEntry> _extractJsonLocaleEntries(
  String content,
  String relativePath,
) {
  Object? decoded;
  try {
    decoded = jsonDecode(content);
  } on FormatException catch (error) {
    throw GuardConfigException(
      'Failed to parse JSON locale file $relativePath: ${error.message}',
    );
  }
  if (decoded is! Map<String, dynamic>) {
    throw GuardConfigException(
      'JSON locale file $relativePath must contain a flat string map.',
    );
  }
  final lines = LineIndex(content);
  final entries = <String, LocaleEntry>{};
  for (final entry in decoded.entries) {
    if (entry.value is! String) {
      throw GuardConfigException(
        'JSON locale file $relativePath has non-string value for key '
        '"${entry.key}".',
      );
    }
    var offset = content.indexOf(jsonEncode(entry.key));
    if (offset < 0) offset = 0;
    final position = lines.positionAt(offset);
    entries[entry.key] = LocaleEntry(
      key: entry.key,
      value: entry.value as String,
      file: relativePath,
      line: position.line,
      column: position.column,
    );
  }
  return entries;
}

Set<String> _placeholders(String value) {
  final result = <String>{};
  for (final match in RegExp(
    r'\{([A-Za-z0-9_][A-Za-z0-9_.-]*)\}',
  ).allMatches(value)) {
    result.add(match.group(1)!);
  }
  return result;
}

bool _setsEqual(Set<String> a, Set<String> b) {
  if (a.length != b.length) return false;
  for (final item in a) {
    if (!b.contains(item)) return false;
  }
  return true;
}

({HardcodedDetector detector, RegExpMatch match})? _firstDetectorMatch(
  List<HardcodedDetector> detectors,
  String value,
) {
  for (final detector in detectors) {
    final match = detector.regex.firstMatch(value);
    if (match != null) return (detector: detector, match: match);
  }
  return null;
}

String _preview(String text) {
  final oneLine = text
      .replaceAll('\r', r'\r')
      .replaceAll('\n', r'\n')
      .replaceAll('\t', r'\t');
  if (oneLine.length <= 80) return oneLine;
  return '${oneLine.substring(0, 77)}...';
}
