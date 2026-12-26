import 'config.dart';
import 'key_usage.dart';
import 'path_utils.dart';

/// A decoded JavaScript/TypeScript string literal.
class JsStringLiteral {
  const JsStringLiteral({
    required this.value,
    required this.offsets,
    required this.start,
  });

  final String value;

  /// Raw source offset for each UTF-16 code unit in [value].
  final List<int> offsets;
  final int start;

  int rawOffsetAt(int index) {
    if (offsets.isEmpty) return start;
    if (index < 0) return offsets.first;
    if (index >= offsets.length) return offsets.last;
    return offsets[index];
  }
}

enum JsTokenKind { identifier, string, template, punctuation, number, regex }

/// A significant JavaScript/TypeScript token. Comments and whitespace are
/// omitted; string and template tokens carry their decoded literal when the
/// token is a complete literal (templates with `${...}` expressions do not).
class JsToken {
  const JsToken({
    required this.kind,
    required this.start,
    required this.end,
    this.literal,
  });

  final JsTokenKind kind;
  final int start;
  final int end;
  final JsStringLiteral? literal;
}

class JsLexResult {
  const JsLexResult(this.strings, this.tokens);
  final List<JsStringLiteral> strings;
  final List<JsToken> tokens;
}

/// Lightweight JavaScript/TypeScript scanner that extracts string and
/// template literal pieces while ignoring comments, regex literal bodies, and
/// template interpolation syntax.
class JsLexer {
  JsLexer(this.source);

  final String source;
  final List<JsStringLiteral> _strings = <JsStringLiteral>[];
  final List<JsToken> _tokens = <JsToken>[];
  int _index = 0;
  bool _regexAllowed = true;

  JsLexResult lex() {
    _scanCode(stopAtBrace: false);
    return JsLexResult(_strings, _tokens);
  }

  void _addToken(
    JsTokenKind kind,
    int start,
    int end, {
    JsStringLiteral? literal,
  }) {
    _tokens.add(JsToken(kind: kind, start: start, end: end, literal: literal));
  }

  void _setValue() {
    _regexAllowed = false;
  }

  void _setIdentifier(String word) {
    _regexAllowed = _isRegexPrefixKeyword(word);
  }

  void _setOpen() {
    _regexAllowed = true;
  }

  void _setCloseParen() {
    _regexAllowed = false;
  }

  int _scanCode({required bool stopAtBrace}) {
    var braceDepth = 0;
    while (_index < source.length) {
      final char = source.codeUnitAt(_index);
      if (_isWhitespace(char)) {
        _index++;
        continue;
      }
      if (char == 0x2F && _index + 1 < source.length) {
        final next = source.codeUnitAt(_index + 1);
        if (next == 0x2F) {
          _skipLineComment();
          continue;
        }
        if (next == 0x2A) {
          _skipBlockComment();
          continue;
        }
        if (_regexAllowed) {
          final start = _index;
          final end = _trySkipRegex(_index);
          if (end != null) {
            _addToken(JsTokenKind.regex, start, end);
            _index = end;
            _setValue();
            continue;
          }
        }
        final start = _index;
        final punct = _readPunct();
        _index += punct.length;
        _addToken(JsTokenKind.punctuation, start, _index);
        // Division or division assignment: an expression may follow.
        _regexAllowed = true;
        continue;
      }
      if (char == 0x27 || char == 0x22) {
        _index = _readQuoted(_index, char);
        _setValue();
        continue;
      }
      if (char == 0x60) {
        _index = _readTemplate(_index);
        _setValue();
        continue;
      }
      if (_isIdentStart(char)) {
        final start = _index;
        _index++;
        while (_index < source.length &&
            _isIdentPart(source.codeUnitAt(_index))) {
          _index++;
        }
        _addToken(JsTokenKind.identifier, start, _index);
        _setIdentifier(source.substring(start, _index));
        continue;
      }
      if (_isDigit(char)) {
        final start = _index;
        _index = _skipNumber(_index);
        _addToken(JsTokenKind.number, start, _index);
        _setValue();
        continue;
      }
      if (char == 0x7B) {
        final start = _index;
        braceDepth++;
        _index++;
        _addToken(JsTokenKind.punctuation, start, _index);
        _setOpen();
        continue;
      }
      if (char == 0x7D) {
        if (stopAtBrace && braceDepth == 0) {
          _index++;
          return _index;
        }
        final start = _index;
        if (braceDepth > 0) braceDepth--;
        _index++;
        _addToken(JsTokenKind.punctuation, start, _index);
        _setOpen();
        continue;
      }
      final punctStart = _index;
      final punct = _readPunct();
      _index += punct.length;
      _addToken(JsTokenKind.punctuation, punctStart, _index);
      if (punct == ')' || punct == ']' || punct == '++' || punct == '--') {
        _setCloseParen();
      } else if (punct == '.') {
        _regexAllowed = false;
      } else {
        _regexAllowed = true;
      }
    }
    return _index;
  }

  void _skipLineComment() {
    var i = _index + 2;
    while (i < source.length && source.codeUnitAt(i) != 0x0A) {
      i++;
    }
    _index = i;
  }

  void _skipBlockComment() {
    var i = _index + 2;
    while (i + 1 < source.length) {
      if (source.codeUnitAt(i) == 0x2A && source.codeUnitAt(i + 1) == 0x2F) {
        _index = i + 2;
        return;
      }
      i++;
    }
    _index = source.length;
  }

  int? _trySkipRegex(int start) {
    var i = start + 1;
    var inClass = false;
    while (i < source.length) {
      final char = source.codeUnitAt(i);
      if (char == 0x0A || char == 0x0D) return null;
      if (char == 0x5C) {
        i += 2;
        continue;
      }
      if (char == 0x5B) {
        inClass = true;
        i++;
        continue;
      }
      if (char == 0x5D) {
        inClass = false;
        i++;
        continue;
      }
      if (char == 0x2F && !inClass) {
        i++;
        while (i < source.length && _isIdentPart(source.codeUnitAt(i))) {
          i++;
        }
        return i;
      }
      i++;
    }
    return null;
  }

  int _readQuoted(int start, int quote) {
    final value = StringBuffer();
    final offsets = <int>[];
    var i = start + 1;
    while (i < source.length) {
      final char = source.codeUnitAt(i);
      if (char == quote) {
        i++;
        break;
      }
      if (char == 0x0A || char == 0x0D) {
        // Unterminated single-line string: stop before the newline.
        break;
      }
      if (char == 0x5C) {
        i = _readEscape(i, value, offsets);
        continue;
      }
      value.writeCharCode(char);
      offsets.add(i);
      i++;
    }
    final literal = JsStringLiteral(
      value: value.toString(),
      offsets: offsets,
      start: start,
    );
    if (literal.value.isNotEmpty) {
      _strings.add(literal);
    }
    _addToken(JsTokenKind.string, start, i, literal: literal);
    return i;
  }

  int _readTemplate(int start) {
    var i = start + 1;
    final value = StringBuffer();
    final offsets = <int>[];
    var pieceStart = start;
    var hasExpression = false;
    final tokenIndex = _tokens.length;
    _tokens.add(JsToken(kind: JsTokenKind.template, start: start, end: start));

    void flush() {
      if (value.isNotEmpty) {
        _strings.add(
          JsStringLiteral(
            value: value.toString(),
            offsets: List<int>.of(offsets),
            start: pieceStart,
          ),
        );
        value.clear();
        offsets.clear();
      }
    }

    void finalizeToken(int end) {
      JsStringLiteral? literal;
      if (!hasExpression) {
        literal = JsStringLiteral(
          value: value.toString(),
          offsets: List<int>.of(offsets),
          start: start,
        );
      }
      _tokens[tokenIndex] = JsToken(
        kind: JsTokenKind.template,
        start: start,
        end: end,
        literal: literal,
      );
    }

    while (i < source.length) {
      final char = source.codeUnitAt(i);
      if (char == 0x60) {
        finalizeToken(i + 1);
        flush();
        return i + 1;
      }
      if (char == 0x5C) {
        i = _readEscape(i, value, offsets);
        continue;
      }
      if (char == 0x24 &&
          i + 1 < source.length &&
          source.codeUnitAt(i + 1) == 0x7B) {
        hasExpression = true;
        flush();
        _index = i + 2;
        _setOpen();
        i = _scanCode(stopAtBrace: true);
        pieceStart = i;
        continue;
      }
      value.writeCharCode(char);
      offsets.add(i);
      i++;
    }
    finalizeToken(i);
    flush();
    return i;
  }

  int _readEscape(int start, StringBuffer value, List<int> offsets) {
    var i = start + 1;
    if (i >= source.length) {
      _index = i;
      return i;
    }
    final char = source.codeUnitAt(i);
    if (char == 0x0A) return i + 1;
    if (char == 0x0D) {
      if (i + 1 < source.length && source.codeUnitAt(i + 1) == 0x0A) {
        return i + 2;
      }
      return i + 1;
    }

    void emit(int codeUnit) {
      value.writeCharCode(codeUnit);
      offsets.add(start);
    }

    switch (char) {
      case 0x6E: // n
        emit(0x0A);
        return i + 1;
      case 0x72: // r
        emit(0x0D);
        return i + 1;
      case 0x74: // t
        emit(0x09);
        return i + 1;
      case 0x62: // b
        emit(0x08);
        return i + 1;
      case 0x66: // f
        emit(0x0C);
        return i + 1;
      case 0x76: // v
        emit(0x0B);
        return i + 1;
      case 0x30: // 0
        if (i + 1 >= source.length || !_isDigit(source.codeUnitAt(i + 1))) {
          emit(0x00);
          return i + 1;
        }
        break;
      case 0x78: // x
        if (i + 2 < source.length) {
          final parsed = int.tryParse(
            source.substring(i + 1, i + 3),
            radix: 16,
          );
          if (parsed != null) {
            emit(parsed);
            return i + 3;
          }
        }
        break;
      case 0x75: // u
        if (i + 1 < source.length && source.codeUnitAt(i + 1) == 0x7B) {
          final close = source.indexOf('}', i + 2);
          if (close > i + 2) {
            final parsed = int.tryParse(
              source.substring(i + 2, close),
              radix: 16,
            );
            if (parsed != null && parsed <= 0x10FFFF) {
              final encoded = String.fromCharCode(parsed);
              for (var j = 0; j < encoded.length; j++) {
                value.write(encoded[j]);
                offsets.add(start);
              }
              return close + 1;
            }
          }
        } else if (i + 4 < source.length) {
          final parsed = int.tryParse(
            source.substring(i + 1, i + 5),
            radix: 16,
          );
          if (parsed != null) {
            emit(parsed);
            return i + 5;
          }
        }
        break;
      default:
        emit(char);
        return i + 1;
    }
    emit(char);
    return i + 1;
  }

  String _readPunct() {
    if (_index + 1 < source.length) {
      final two = source.substring(_index, _index + 2);
      if (const <String>{
        '=>',
        '?.',
        '++',
        '--',
        '==',
        '!=',
        '<=',
        '>=',
        '&&',
        '||',
        '??',
        '+=',
        '-=',
        '*=',
        '/=',
        '%=',
        '&=',
        '|=',
        '^=',
        '**',
        '<<',
        '>>',
      }.contains(two)) {
        return two;
      }
    }
    return source[_index];
  }

  static bool _isRegexPrefixKeyword(String word) {
    return const <String>{
      'return',
      'throw',
      'case',
      'delete',
      'void',
      'typeof',
      'instanceof',
      'in',
      'of',
      'new',
      'do',
      'else',
      'yield',
      'await',
      'default',
      'extends',
      'export',
      'import',
    }.contains(word);
  }

  static bool _isWhitespace(int char) {
    return char == 0x20 ||
        char == 0x09 ||
        char == 0x0A ||
        char == 0x0D ||
        char == 0x0B ||
        char == 0x0C ||
        char == 0xA0 ||
        char == 0xFEFF;
  }

  static bool _isDigit(int char) => char >= 0x30 && char <= 0x39;

  static bool _isIdentStart(int char) {
    return (char >= 0x41 && char <= 0x5A) ||
        (char >= 0x61 && char <= 0x7A) ||
        char == 0x5F ||
        char == 0x24 ||
        char >= 0x80;
  }

  static bool _isIdentPart(int char) {
    return _isIdentStart(char) || _isDigit(char);
  }

  int _skipNumber(int i) {
    while (i < source.length) {
      final char = source.codeUnitAt(i);
      if (_isDigit(char) ||
          (char >= 0x41 && char <= 0x5A) ||
          (char >= 0x61 && char <= 0x7A) ||
          char == 0x2E ||
          char == 0x5F) {
        i++;
      } else {
        break;
      }
    }
    return i;
  }
}

const Set<String> _nonCallKeywords = <String>{
  'if',
  'for',
  'while',
  'switch',
  'catch',
  'with',
  'function',
  'return',
  'typeof',
  'void',
  'delete',
  'throw',
  'new',
  'await',
  'yield',
  'do',
  'else',
  'case',
  'in',
  'of',
  'instanceof',
  'import',
  'export',
  'extends',
  'default',
};

String _jsTokenText(String source, JsToken token) {
  return source.substring(token.start, token.end);
}

bool _isJsPunctuation(String source, JsToken token, String text) {
  return token.kind == JsTokenKind.punctuation &&
      _jsTokenText(source, token) == text;
}

int? _jsCalleeStart(List<JsToken> tokens, String source, int parenIndex) {
  var start = parenIndex - 1;
  if (start < 0) return null;
  if (tokens[start].kind != JsTokenKind.identifier) return null;
  while (start >= 2 &&
      tokens[start - 2].kind == JsTokenKind.identifier &&
      (_isJsPunctuation(source, tokens[start - 1], '.') ||
          _isJsPunctuation(source, tokens[start - 1], '?.'))) {
    start -= 2;
  }
  if (start == parenIndex - 1 &&
      _nonCallKeywords.contains(_jsTokenText(source, tokens[start]))) {
    return null;
  }
  return start;
}

/// Collects literal locale key usages from JS/TS call expressions. Only the
/// first argument of a direct identifier/member call is considered, and it
/// must be a string or expression-free template literal.
List<KeyUsageOccurrence> collectJsKeyUsages(
  JsLexResult lexed,
  String source,
  String relativePath,
  LineIndex lines,
  List<KeyUsagePattern> patterns,
) {
  if (patterns.isEmpty) return const <KeyUsageOccurrence>[];
  final tokens = lexed.tokens;
  final occurrences = <KeyUsageOccurrence>[];
  for (var i = 1; i + 2 < tokens.length; i++) {
    final paren = tokens[i];
    if (!_isJsPunctuation(source, paren, '(')) continue;
    final argument = tokens[i + 1];
    if (argument.kind != JsTokenKind.string &&
        argument.kind != JsTokenKind.template) {
      continue;
    }
    final literal = argument.literal;
    if (literal == null || literal.value.isEmpty) continue;
    final after = tokens[i + 2];
    if (!_isJsPunctuation(source, after, ',') &&
        !_isJsPunctuation(source, after, ')')) {
      continue;
    }
    final start = _jsCalleeStart(tokens, source, i);
    if (start == null) continue;
    final calleeBuffer = StringBuffer();
    for (var j = start; j < i; j++) {
      calleeBuffer.write(_jsTokenText(source, tokens[j]));
    }
    final compactCallee = calleeBuffer.toString();
    final rawCallee = source.substring(tokens[start].start, paren.start).trim();
    if (rawCallee.isEmpty) continue;
    if (!matchesKeyUsagePatterns(
      patterns,
      rawCallee,
      compactCallee,
      literal.value,
    )) {
      continue;
    }
    final position = lines.positionAt(tokens[start].start);
    occurrences.add(
      KeyUsageOccurrence(
        key: literal.value,
        file: relativePath,
        line: position.line,
        column: position.column,
      ),
    );
  }
  return occurrences;
}

/// Convenience wrapper for lexing a JS/TS source string.
JsLexResult lexJsSource(String source) => JsLexer(source).lex();
