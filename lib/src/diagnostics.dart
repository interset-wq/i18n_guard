/// Diagnostic checks reported by i18n_guard.
enum CheckKind {
  keyParity('keyParity'),
  placeholders('placeholders'),
  missingSourceKeys('missingSourceKeys'),
  hardcodedStrings('hardcodedStrings'),
  parse('parse');

  const CheckKind(this.label);
  final String label;
}

/// A single guard finding with a stable code and a source location.
class Diagnostic {
  const Diagnostic({
    required this.code,
    required this.check,
    required this.file,
    required this.line,
    required this.message,
    this.column,
    this.locale,
    this.key,
    this.literal,
  });

  final String code;
  final CheckKind check;
  final String file;
  final int line;
  final int? column;
  final String message;
  final String? locale;
  final String? key;
  final String? literal;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'code': code,
      'check': check.label,
      'severity': 'error',
      'file': file,
      'line': line,
      'column': column,
      'message': message,
      if (locale != null) 'locale': locale,
      if (key != null) 'key': key,
      if (literal != null) 'literal': literal,
    };
  }
}

/// Aggregate counts shown in the human summary and JSON report.
class GuardSummary {
  const GuardSummary({
    required this.defaultLocale,
    required this.locales,
    required this.localeKeyCounts,
    required this.sourceKeyCount,
    required this.filesScanned,
    required this.diagnosticCount,
    required this.byCheck,
  });

  final String defaultLocale;
  final List<String> locales;
  final Map<String, int> localeKeyCounts;
  final int sourceKeyCount;
  final int filesScanned;
  final int diagnosticCount;
  final Map<String, int> byCheck;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'defaultLocale': defaultLocale,
      'locales': locales,
      'localeKeyCounts': localeKeyCounts,
      'sourceKeys': sourceKeyCount,
      'filesScanned': filesScanned,
      'diagnostics': diagnosticCount,
      'byCheck': byCheck,
    };
  }
}

/// Result of running all configured checks.
class GuardReport {
  const GuardReport({
    required this.root,
    required this.diagnostics,
    required this.summary,
  });

  final String root;
  final List<Diagnostic> diagnostics;
  final GuardSummary summary;

  bool get ok => diagnostics.isEmpty;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'ok': ok,
      'root': root,
      'diagnostics': diagnostics.map((d) => d.toJson()).toList(),
      'summary': summary.toJson(),
    };
  }
}

/// A locale string-table entry and where it was declared.
class LocaleEntry {
  const LocaleEntry({
    required this.key,
    required this.value,
    required this.file,
    required this.line,
    required this.column,
  });

  final String key;
  final String value;
  final String file;
  final int line;
  final int column;
}
