import 'config.dart';

/// A literal locale key referenced from a source file and where it appeared.
class KeyUsageOccurrence {
  const KeyUsageOccurrence({
    required this.key,
    required this.file,
    required this.line,
    required this.column,
  });

  final String key;
  final String file;
  final int line;
  final int column;
}

/// Matches canonical `callee('key')` / `callee("key")` candidates against
/// configured key-usage patterns.
bool matchesKeyUsagePatterns(
  List<KeyUsagePattern> patterns,
  String rawCallee,
  String compactCallee,
  String key,
) {
  for (final callee in <String>{rawCallee, compactCallee}) {
    for (final pattern in patterns) {
      for (final quoted in quotedKeyCandidates(key)) {
        final candidate = '$callee($quoted)';
        final extracted = pattern.extractKey(candidate);
        if (extracted == null || extracted.isEmpty) continue;
        if (unescapeKey(extracted) != key) continue;
        return true;
      }
    }
  }
  return false;
}

List<String> quotedKeyCandidates(String key) {
  String escaped(String quote) {
    final buffer = StringBuffer();
    for (final char in key.split('')) {
      if (char == r'\' || char == quote) buffer.write(r'\');
      buffer.write(char);
    }
    return buffer.toString();
  }

  return <String>["'${escaped("'")}'", '"${escaped('"')}"'];
}

String unescapeKey(String value) {
  final buffer = StringBuffer();
  for (var i = 0; i < value.length; i++) {
    final char = value[i];
    if (char == r'\' && i + 1 < value.length) {
      i++;
      buffer.write(value[i]);
    } else {
      buffer.write(char);
    }
  }
  return buffer.toString();
}
