import 'dart:convert';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'path_utils.dart';

/// Default regexes that capture literal locale keys at Dart/JS call sites.
///
/// Each pattern must expose the key through a named group `key` or the first
/// capturing group.
const List<String> kDefaultKeyUsagePatterns = <String>[
  r"\.s\(\s*'([^']+)'",
  r"\bstrings\(\s*'([^']+)'",
  r"\bstrings\.get\(\s*'([^']+)'",
];

/// Script names accepted by `hardcodedStrings.scripts`.
const Map<String, String> kScriptPatterns = <String, String>{
  'cjk': r'[\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF]',
  'han': r'[\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF]',
  'hiragana': r'[\u3040-\u309F]',
  'katakana': r'[\u30A0-\u30FF\u31F0-\u31FF]',
  'hangul': r'[\u1100-\u11FF\u3130-\u318F\uAC00-\uD7AF]',
  'cyrillic': r'[\u0400-\u052F]',
  'arabic': r'[\u0600-\u06FF\u0750-\u077F]',
  'hebrew': r'[\u0590-\u05FF]',
  'devanagari': r'[\u0900-\u097F]',
  'nonAscii': r'[^\x00-\x7F]',
};

class GuardConfigException implements Exception {
  GuardConfigException(this.message);
  final String message;

  @override
  String toString() => message;
}

class KeyUsagePattern {
  KeyUsagePattern(this.source, {Set<String>? languages})
    : regex = RegExp(source),
      languages = languages == null
          ? null
          : Set<String>.unmodifiable(languages);

  final String source;
  final RegExp regex;

  /// Canonical source languages this pattern applies to (`dart`, `javascript`,
  /// `typescript`). `null` means all supported languages.
  final Set<String>? languages;

  bool appliesTo(String language) {
    return languages == null || languages!.contains(language);
  }

  String? extractKey(String candidate) {
    final match = regex.firstMatch(candidate);
    if (match == null) return null;
    if (match.groupNames.contains('key')) {
      final named = match.namedGroup('key');
      if (named != null) return named;
    }
    if (match.groupCount >= 1) {
      return match.group(1);
    }
    return null;
  }
}

class HardcodedDetector {
  const HardcodedDetector(this.label, this.regex);
  final String label;
  final RegExp regex;
}

class AllowlistEntry {
  const AllowlistEntry({this.pathGlob, this.text, this.reason});
  final String? pathGlob;
  final String? text;
  final String? reason;
}

class HardcodedConfig {
  const HardcodedConfig({
    required this.enabled,
    required this.detectors,
    required this.exclude,
    required this.allowlist,
    this.roots,
    this.includePatterns,
  });

  final bool enabled;
  final List<HardcodedDetector> detectors;
  final GlobSet exclude;
  final List<AllowlistEntry> allowlist;

  /// Optional roots overriding `sources.roots` for hardcoded-string scanning.
  final List<String>? roots;

  /// Optional include globs overriding `sources.include` for hardcoded scanning.
  final List<String>? includePatterns;

  bool isPathAllowed(String relativePath) {
    for (final entry in allowlist) {
      if (entry.pathGlob != null && entry.text == null) {
        if (GlobSet(<String>[entry.pathGlob!]).matches(relativePath)) {
          return true;
        }
      }
    }
    return false;
  }

  bool isLiteralAllowed(String relativePath, String literal) {
    for (final entry in allowlist) {
      if (entry.text == null || entry.text != literal) continue;
      if (entry.pathGlob == null) return true;
      if (GlobSet(<String>[entry.pathGlob!]).matches(relativePath)) {
        return true;
      }
    }
    return false;
  }
}

class LocaleConfig {
  const LocaleConfig({
    required this.locale,
    required this.isDefault,
    required this.dartFiles,
    required this.jsonFiles,
  });

  final String locale;
  final bool isDefault;

  /// Absolute paths.
  final List<String> dartFiles;

  /// Absolute paths.
  final List<String> jsonFiles;
}

class GuardConfig {
  GuardConfig({
    required this.configPath,
    required this.rootDir,
    required this.locales,
    required this.defaultLocale,
    required this.sourceRoots,
    required this.include,
    required this.exclude,
    required this.keyUsagePatterns,
    required this.hardcoded,
  });

  final String configPath;
  final String rootDir;
  final Map<String, LocaleConfig> locales;
  final String defaultLocale;
  final List<String> sourceRoots;
  final GlobSet include;
  final GlobSet exclude;
  final List<KeyUsagePattern> keyUsagePatterns;
  final HardcodedConfig hardcoded;

  String relativeToRoot(String absolutePath) {
    return toPosix(p.relative(absolutePath, from: rootDir));
  }

  String resolve(String path) {
    return p.normalize(p.isAbsolute(path) ? path : p.join(rootDir, path));
  }
}

class GlobSet {
  GlobSet._(this.patterns, this._globs, this._prefixes);

  factory GlobSet(List<String> patterns) {
    final globs = <Glob>[];
    final prefixes = <String>[];
    for (final raw in patterns) {
      final pattern = toPosix(raw.trim());
      if (pattern.isEmpty) continue;
      final hasMeta =
          pattern.contains('*') ||
          pattern.contains('?') ||
          pattern.contains('[') ||
          pattern.contains('{');
      if (!hasMeta) {
        globs.add(Glob(pattern, context: p.posix));
        prefixes.add(pattern);
      } else {
        globs.add(Glob(pattern, context: p.posix));
      }
    }
    return GlobSet._(patterns, globs, prefixes);
  }

  final List<String> patterns;
  final List<Glob> _globs;
  final List<String> _prefixes;

  bool get isEmpty => _globs.isEmpty;

  bool matches(String relativePath) {
    final path = toPosix(relativePath);
    for (final glob in _globs) {
      if (glob.matches(path)) return true;
    }
    for (final prefix in _prefixes) {
      if (path == prefix || path.startsWith('$prefix/')) return true;
    }
    return false;
  }
}

GuardConfig loadConfig(String configPath, {String? cliRoot}) {
  final configFile = File(configPath);
  final configAbs = p.normalize(p.absolute(configFile.path));
  if (!configFile.existsSync()) {
    throw GuardConfigException('Config file not found: $configPath');
  }

  Object? decoded;
  try {
    decoded = jsonDecode(configFile.readAsStringSync());
  } on FormatException catch (error) {
    throw GuardConfigException(
      'Invalid JSON in config $configPath: ${error.message}',
    );
  }
  if (decoded is! Map<String, dynamic>) {
    throw GuardConfigException('Config root must be a JSON object.');
  }

  String rootDir;
  if (cliRoot != null) {
    rootDir = p.normalize(p.absolute(cliRoot));
  } else if (decoded['root'] is String) {
    rootDir = p.normalize(
      p.join(p.dirname(configAbs), decoded['root'] as String),
    );
  } else {
    rootDir = p.normalize(Directory.current.path);
  }
  if (!Directory(rootDir).existsSync()) {
    throw GuardConfigException('Analysis root does not exist: $rootDir');
  }

  final rawLocales = decoded['locales'];
  if (rawLocales is! Map<String, dynamic> || rawLocales.isEmpty) {
    throw GuardConfigException(
      'Config field "locales" must be a non-empty object.',
    );
  }

  final localeConfigs = <String, LocaleConfig>{};
  String? explicitDefault;
  for (final entry in rawLocales.entries) {
    final locale = entry.key;
    final raw = entry.value;
    if (raw is! Map<String, dynamic>) {
      throw GuardConfigException(
        'Locale "$locale" must be an object with "dart"/"json" file lists.',
      );
    }
    final dartRel = _readStringList(raw, 'dart', 'locales.$locale.dart');
    final jsonRel = _readStringList(raw, 'json', 'locales.$locale.json');
    final rawSources = raw['sources'];
    final sourceDart = <String>[];
    final sourceJson = <String>[];
    if (rawSources != null) {
      if (rawSources is! List) {
        throw GuardConfigException(
          'Config field "locales.$locale.sources" must be a list.',
        );
      }
      for (final item in rawSources) {
        if (item is! Map<String, dynamic>) {
          throw GuardConfigException(
            'Each "locales.$locale.sources" item must be an object.',
          );
        }
        final type = item['type'];
        final path = item['path'];
        if (type is! String || path is! String) {
          throw GuardConfigException(
            'Each "locales.$locale.sources" item needs string "type" and "path".',
          );
        }
        if (type == 'dart') {
          sourceDart.add(path);
        } else if (type == 'json') {
          sourceJson.add(path);
        } else {
          throw GuardConfigException(
            'Unknown locale source type "$type" for locale "$locale"; '
            'expected "dart" or "json".',
          );
        }
      }
    }
    final dartFiles = <String>[
      ...dartRel.map((path) => _requireFile(rootDir, path, 'locale $locale')),
      ...sourceDart.map(
        (path) => _requireFile(rootDir, path, 'locale $locale'),
      ),
    ];
    final jsonFiles = <String>[
      ...jsonRel.map((path) => _requireFile(rootDir, path, 'locale $locale')),
      ...sourceJson.map(
        (path) => _requireFile(rootDir, path, 'locale $locale'),
      ),
    ];
    if (dartFiles.isEmpty && jsonFiles.isEmpty) {
      throw GuardConfigException(
        'Locale "$locale" has no Dart or JSON locale files configured.',
      );
    }
    final isDefault = raw['default'];
    if (isDefault != null && isDefault is! bool) {
      throw GuardConfigException(
        'Config field "locales.$locale.default" must be a boolean.',
      );
    }
    if (isDefault == true) {
      if (explicitDefault != null) {
        throw GuardConfigException(
          'Multiple default locales configured: "$explicitDefault" and "$locale".',
        );
      }
      explicitDefault = locale;
    }
    localeConfigs[locale] = LocaleConfig(
      locale: locale,
      isDefault: isDefault == true,
      dartFiles: dartFiles,
      jsonFiles: jsonFiles,
    );
  }
  final defaultLocale = explicitDefault ?? localeConfigs.keys.first;

  final sourcesRaw = decoded['sources'];
  var sourceRoots = <String>['lib'];
  var includePatterns = <String>[
    '**/*.dart',
    '**/*.js',
    '**/*.jsx',
    '**/*.mjs',
    '**/*.cjs',
    '**/*.ts',
    '**/*.tsx',
    '**/*.mts',
    '**/*.cts',
  ];
  var excludePatterns = <String>[];
  if (sourcesRaw is Map<String, dynamic>) {
    final roots = _readStringList(sourcesRaw, 'roots', 'sources.roots');
    if (roots.isNotEmpty) sourceRoots = roots;
    final include = _readStringList(sourcesRaw, 'include', 'sources.include');
    if (include.isNotEmpty) includePatterns = include;
    excludePatterns = _readStringList(sourcesRaw, 'exclude', 'sources.exclude');
  } else if (sourcesRaw is List) {
    sourceRoots = _requireStringList(sourcesRaw, 'sources');
  } else if (sourcesRaw != null) {
    throw GuardConfigException(
      'Config field "sources" must be an object or a list of root paths.',
    );
  }

  final keyUsagePatterns = _parseKeyUsagePatterns(decoded['keyUsagePatterns']);

  final hardcoded = _parseHardcodedConfig(decoded['hardcodedStrings']);

  return GuardConfig(
    configPath: configAbs,
    rootDir: rootDir,
    locales: localeConfigs,
    defaultLocale: defaultLocale,
    sourceRoots: sourceRoots,
    include: GlobSet(includePatterns),
    exclude: GlobSet(excludePatterns),
    keyUsagePatterns: keyUsagePatterns,
    hardcoded: hardcoded,
  );
}

const Map<String, String> _keyUsageLanguageAliases = <String, String>{
  'dart': 'dart',
  'javascript': 'javascript',
  'js': 'javascript',
  'jsx': 'javascript',
  'typescript': 'typescript',
  'ts': 'typescript',
  'tsx': 'typescript',
};

List<KeyUsagePattern> _parseKeyUsagePatterns(Object? rawPatterns) {
  if (rawPatterns == null) {
    return kDefaultKeyUsagePatterns
        .map((pattern) => KeyUsagePattern(pattern))
        .toList();
  }
  if (rawPatterns is! List) {
    throw GuardConfigException(
      'Config field "keyUsagePatterns" must be a list of regex strings or '
      '{"pattern", "languages"} objects.',
    );
  }
  final patterns = <KeyUsagePattern>[];
  for (var index = 0; index < rawPatterns.length; index++) {
    final raw = rawPatterns[index];
    String source;
    Set<String>? languages;
    if (raw is String) {
      source = raw;
    } else if (raw is Map<String, dynamic>) {
      final rawPattern = raw['pattern'];
      if (rawPattern is! String) {
        throw GuardConfigException(
          'Config field "keyUsagePatterns[$index].pattern" must be a string.',
        );
      }
      source = rawPattern;
      final rawLanguages = raw['languages'];
      if (rawLanguages != null) {
        if (rawLanguages is! List) {
          throw GuardConfigException(
            'Config field "keyUsagePatterns[$index].languages" must be a list '
            'of language names.',
          );
        }
        final names = _requireStringList(
          rawLanguages,
          'keyUsagePatterns[$index].languages',
        );
        if (names.isEmpty) {
          throw GuardConfigException(
            'Config field "keyUsagePatterns[$index].languages" must not be '
            'empty; omit it to apply the pattern to all languages.',
          );
        }
        languages = <String>{};
        for (final name in names) {
          final normalized = _keyUsageLanguageAliases[name.toLowerCase()];
          if (normalized == null) {
            throw GuardConfigException(
              'Unknown language "$name" in keyUsagePatterns[$index].languages; '
              'supported: dart, javascript (js), typescript (ts).',
            );
          }
          languages.add(normalized);
        }
      }
    } else {
      throw GuardConfigException(
        'Config field "keyUsagePatterns[$index]" must be a regex string or an '
        'object with a "pattern" string.',
      );
    }
    try {
      patterns.add(KeyUsagePattern(source, languages: languages));
    } on FormatException catch (error) {
      throw GuardConfigException(
        'Invalid regex in keyUsagePatterns "$source": ${error.message}',
      );
    }
  }
  return patterns;
}

HardcodedConfig _parseHardcodedConfig(Object? raw) {
  if (raw == null) {
    return HardcodedConfig(
      enabled: true,
      detectors: <HardcodedDetector>[
        HardcodedDetector('CJK', RegExp(kScriptPatterns['cjk']!)),
      ],
      exclude: GlobSet(const <String>[]),
      allowlist: const <AllowlistEntry>[],
    );
  }
  if (raw is bool) {
    return HardcodedConfig(
      enabled: raw,
      detectors: <HardcodedDetector>[
        HardcodedDetector('CJK', RegExp(kScriptPatterns['cjk']!)),
      ],
      exclude: GlobSet(const <String>[]),
      allowlist: const <AllowlistEntry>[],
    );
  }
  if (raw is! Map<String, dynamic>) {
    throw GuardConfigException(
      'Config field "hardcodedStrings" must be a boolean or an object.',
    );
  }
  final enabledRaw = raw['enabled'];
  if (enabledRaw != null && enabledRaw is! bool) {
    throw GuardConfigException(
      'Config field "hardcodedStrings.enabled" must be a boolean.',
    );
  }
  final enabled = enabledRaw is bool ? enabledRaw : true;

  final detectors = <HardcodedDetector>[];
  final rawScripts = raw['scripts'];
  if (rawScripts == null) {
    detectors.add(HardcodedDetector('CJK', RegExp(kScriptPatterns['cjk']!)));
  } else {
    if (rawScripts is! List) {
      throw GuardConfigException(
        'Config field "hardcodedStrings.scripts" must be a list of script names.',
      );
    }
    for (final name in _requireStringList(
      rawScripts,
      'hardcodedStrings.scripts',
    )) {
      final pattern = kScriptPatterns[name];
      if (pattern == null) {
        throw GuardConfigException(
          'Unknown script "$name" in hardcodedStrings.scripts; supported: '
          '${kScriptPatterns.keys.join(', ')}.',
        );
      }
      final label = name == 'cjk'
          ? 'CJK'
          : name[0].toUpperCase() + name.substring(1);
      detectors.add(HardcodedDetector(label, RegExp(pattern)));
    }
  }

  final rawCustom = raw['patterns'];
  if (rawCustom != null) {
    if (rawCustom is! List) {
      throw GuardConfigException(
        'Config field "hardcodedStrings.patterns" must be a list of regex strings.',
      );
    }
    for (final pattern in _requireStringList(
      rawCustom,
      'hardcodedStrings.patterns',
    )) {
      try {
        detectors.add(HardcodedDetector('custom pattern', RegExp(pattern)));
      } on FormatException catch (error) {
        throw GuardConfigException(
          'Invalid regex in hardcodedStrings.patterns "$pattern": '
          '${error.message}',
        );
      }
    }
  }

  final excludePatterns = _readStringList(
    raw,
    'exclude',
    'hardcodedStrings.exclude',
  );
  final hardcodedRoots = _readStringList(
    raw,
    'roots',
    'hardcodedStrings.roots',
  );
  final hardcodedInclude = _readStringList(
    raw,
    'include',
    'hardcodedStrings.include',
  );
  final allowlist = <AllowlistEntry>[];
  final rawAllowlist = raw['allowlist'];
  if (rawAllowlist != null) {
    if (rawAllowlist is! List) {
      throw GuardConfigException(
        'Config field "hardcodedStrings.allowlist" must be a list of objects.',
      );
    }
    for (final item in rawAllowlist) {
      if (item is! Map<String, dynamic>) {
        throw GuardConfigException(
          'Each hardcodedStrings.allowlist item must be an object with '
          '"path" and/or "text".',
        );
      }
      final path = item['path'];
      final text = item['text'];
      final reason = item['reason'];
      if (path != null && path is! String) {
        throw GuardConfigException('Allowlist "path" must be a string glob.');
      }
      if (text != null && text is! String) {
        throw GuardConfigException('Allowlist "text" must be a string.');
      }
      if (reason != null && reason is! String) {
        throw GuardConfigException('Allowlist "reason" must be a string.');
      }
      if (path == null && text == null) {
        throw GuardConfigException(
          'Allowlist entries need a "path" and/or "text" field.',
        );
      }
      allowlist.add(
        AllowlistEntry(
          pathGlob: path as String?,
          text: text as String?,
          reason: reason as String?,
        ),
      );
    }
  }

  return HardcodedConfig(
    enabled: enabled,
    detectors: detectors,
    exclude: GlobSet(excludePatterns),
    allowlist: allowlist,
    roots: hardcodedRoots.isEmpty ? null : hardcodedRoots,
    includePatterns: hardcodedInclude.isEmpty ? null : hardcodedInclude,
  );
}

List<String> _readStringList(
  Map<String, dynamic> map,
  String key,
  String label,
) {
  final raw = map[key];
  if (raw == null) return <String>[];
  if (raw is! List) {
    throw GuardConfigException(
      'Config field "$label" must be a list of strings.',
    );
  }
  return _requireStringList(raw, label);
}

List<String> _requireStringList(List<dynamic> raw, String label) {
  final result = <String>[];
  for (final item in raw) {
    if (item is! String) {
      throw GuardConfigException(
        'Config field "$label" must contain only strings.',
      );
    }
    result.add(item);
  }
  return result;
}

String _requireFile(String rootDir, String path, String context) {
  final absolute = p.normalize(
    p.isAbsolute(path) ? path : p.join(rootDir, path),
  );
  if (!File(absolute).existsSync()) {
    throw GuardConfigException(
      'Missing $context file: $path (resolved to $absolute)',
    );
  }
  return absolute;
}
