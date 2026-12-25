import 'dart:io';

import 'package:path/path.dart' as p;

import 'config.dart';

enum SourceLanguage { dart, javascript, typescript }

String? languageName(SourceLanguage language) {
  return switch (language) {
    SourceLanguage.dart => 'Dart',
    SourceLanguage.javascript => 'JavaScript',
    SourceLanguage.typescript => 'TypeScript',
  };
}

SourceLanguage? languageForPath(String path) {
  final lower = path.toLowerCase();
  final dot = lower.lastIndexOf('.');
  if (dot < 0) return null;
  final extension = lower.substring(dot);
  return switch (extension) {
    '.dart' => SourceLanguage.dart,
    '.js' || '.jsx' || '.mjs' || '.cjs' => SourceLanguage.javascript,
    '.ts' || '.tsx' || '.mts' || '.cts' => SourceLanguage.typescript,
    _ => null,
  };
}

class SourceFile {
  const SourceFile({
    required this.absolutePath,
    required this.relativePath,
    required this.language,
  });

  final String absolutePath;
  final String relativePath;
  final SourceLanguage language;
}

/// Walks [roots] under [config.rootDir] and returns matching supported source
/// files in deterministic order.
List<SourceFile> discoverSourceFiles(
  GuardConfig config, {
  List<String>? rootsOverride,
  List<String>? includePatterns,
  GlobSet? extraExclude,
  Set<String>? skipAbsolutePaths,
}) {
  final roots = rootsOverride ?? config.sourceRoots;
  final include = includePatterns == null
      ? config.include
      : GlobSet(includePatterns);
  final files = <String, SourceFile>{};
  final skipped = skipAbsolutePaths ?? const <String>{};

  for (final root in roots) {
    final rootAbs = config.resolve(root);
    if (!Directory(rootAbs).existsSync()) {
      throw GuardConfigException(
        'Source root does not exist: $root (resolved to $rootAbs)',
      );
    }
    for (final entity in Directory(
      rootAbs,
    ).listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final absPath = p.normalize(p.absolute(entity.path));
      if (skipped.contains(absPath)) continue;
      final relPath = config.relativeToRoot(absPath);
      if (!include.matches(relPath)) continue;
      if (config.exclude.matches(relPath)) continue;
      if (extraExclude != null && extraExclude.matches(relPath)) continue;
      final language = languageForPath(relPath);
      if (language == null) continue;
      files.putIfAbsent(
        absPath,
        () => SourceFile(
          absolutePath: absPath,
          relativePath: relPath,
          language: language,
        ),
      );
    }
  }

  final result = files.values.toList()
    ..sort((a, b) => a.relativePath.compareTo(b.relativePath));
  return result;
}
