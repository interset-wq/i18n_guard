import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'config.dart';
import 'diagnostics.dart';
import 'path_utils.dart';

class DartParseIssue {
  const DartParseIssue(this.offset, this.message);
  final int offset;
  final String message;
}

class DartDocument {
  DartDocument({
    required this.content,
    required this.lines,
    required this.unit,
    required this.issues,
  });

  final String content;
  final LineIndex lines;
  final CompilationUnit unit;
  final List<DartParseIssue> issues;
}

DartDocument parseDartDocument(String content, String path) {
  final result = parseString(
    content: content,
    path: path,
    throwIfDiagnostics: false,
  );
  final issues = <DartParseIssue>[
    for (final error in result.errors)
      DartParseIssue(error.offset, error.message),
  ];
  return DartDocument(
    content: content,
    lines: LineIndex(content),
    unit: result.unit,
    issues: issues,
  );
}

/// Extracts all top-level `Map<String, String>` entries from a Dart locale
/// file. Multiple maps in one file are merged, and spreads of maps declared
/// earlier in the same file are resolved.
Map<String, LocaleEntry> extractDartLocaleEntries(
  String content,
  String relativePath,
) {
  final result = parseString(
    content: content,
    path: relativePath,
    throwIfDiagnostics: false,
  );
  final lines = LineIndex(content);
  if (result.errors.isNotEmpty) {
    final first = result.errors.first;
    final position = lines.positionAt(first.offset);
    throw GuardConfigException(
      'Failed to parse Dart locale file $relativePath:'
      '${position.line}:${position.column}: ${first.message}',
    );
  }

  final symbols = <String, Map<String, LocaleEntry>>{};
  final merged = <String, LocaleEntry>{};
  for (final declaration in result.unit.declarations) {
    if (declaration is! TopLevelVariableDeclaration) continue;
    for (final variable in declaration.variables.variables) {
      final initializer = _unwrap(variable.initializer);
      if (initializer is! SetOrMapLiteral) continue;
      final entries = _evaluateMapLiteral(
        initializer,
        relativePath,
        lines,
        symbols,
      );
      if (entries == null) continue;
      symbols[variable.name.lexeme] = entries;
      merged.addAll(entries);
    }
  }
  return merged;
}

Map<String, LocaleEntry>? _evaluateMapLiteral(
  SetOrMapLiteral literal,
  String file,
  LineIndex lines,
  Map<String, Map<String, LocaleEntry>> symbols,
) {
  final result = <String, LocaleEntry>{};
  var looksLikeMap = false;
  for (final element in literal.elements) {
    if (element is MapLiteralEntry) {
      looksLikeMap = true;
      final key = constantStringValue(element.key);
      final value = constantStringValue(element.value);
      if (key == null || value == null) continue;
      final position = lines.positionAt(element.key.offset);
      result[key] = LocaleEntry(
        key: key,
        value: value,
        file: file,
        line: position.line,
        column: position.column,
      );
    } else if (element is SpreadElement) {
      looksLikeMap = true;
      final expression = _unwrap(element.expression);
      if (expression is SimpleIdentifier) {
        final referenced = symbols[expression.name];
        if (referenced != null) {
          result.addAll(referenced);
        }
      }
    }
  }
  if (!looksLikeMap) {
    if (literal.elements.isEmpty && literal.typeArguments != null) {
      return result;
    }
    return null;
  }
  return result;
}

Expression? _unwrap(Expression? expression) {
  var current = expression;
  while (current is ParenthesizedExpression) {
    current = current.expression;
  }
  return current;
}

/// Evaluates a compile-time string literal, including raw, triple-quoted,
/// adjacent, and interpolation-free string forms.
String? constantStringValue(Expression? expression) {
  final node = _unwrap(expression);
  if (node == null) return null;
  if (node is SimpleStringLiteral) return node.value;
  if (node is StringInterpolation) {
    final buffer = StringBuffer();
    for (final element in node.elements) {
      if (element is InterpolationString) {
        buffer.write(element.value);
      } else {
        return null;
      }
    }
    return buffer.toString();
  }
  if (node is AdjacentStrings) {
    final buffer = StringBuffer();
    for (final part in node.strings) {
      final value = constantStringValue(part);
      if (value == null) return null;
      buffer.write(value);
    }
    return buffer.toString();
  }
  if (node is BinaryExpression && node.operator.lexeme == '+') {
    final left = constantStringValue(node.leftOperand);
    final right = constantStringValue(node.rightOperand);
    if (left != null && right != null) return left + right;
  }
  return null;
}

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

List<KeyUsageOccurrence> collectDartKeyUsages(
  DartDocument document,
  String relativePath,
  List<KeyUsagePattern> patterns,
) {
  if (patterns.isEmpty) return const <KeyUsageOccurrence>[];
  final collector = _KeyUsageCollector(document, relativePath, patterns);
  document.unit.accept(collector);
  return collector.occurrences;
}

class _KeyUsageCollector extends RecursiveAstVisitor<void> {
  _KeyUsageCollector(this.document, this.file, this.patterns);

  final DartDocument document;
  final String file;
  final List<KeyUsagePattern> patterns;
  final List<KeyUsageOccurrence> occurrences = <KeyUsageOccurrence>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    _record(node, node.argumentList);
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    _record(node, node.argumentList);
    super.visitFunctionExpressionInvocation(node);
  }

  void _record(AstNode node, ArgumentList arguments) {
    if (arguments.arguments.isEmpty) return;
    final first = arguments.arguments.first;
    if (first is NamedArgument) return;
    final key = constantStringValue(first.argumentExpression);
    if (key == null || key.isEmpty) return;

    final leftParen = arguments.leftParenthesis.offset;
    if (leftParen < node.offset || leftParen > document.content.length) return;
    final rawCallee = document.content.substring(node.offset, leftParen).trim();
    final compactCallee = rawCallee.replaceAll(RegExp(r'\s+'), '');

    for (final callee in <String>{rawCallee, compactCallee}) {
      for (final pattern in patterns) {
        for (final quoted in _quotedKeyCandidates(key)) {
          final candidate = '$callee($quoted)';
          final extracted = pattern.extractKey(candidate);
          if (extracted == null || extracted.isEmpty) continue;
          if (_unescapeKey(extracted) != key) continue;
          final position = document.lines.positionAt(node.offset);
          occurrences.add(
            KeyUsageOccurrence(
              key: key,
              file: file,
              line: position.line,
              column: position.column,
            ),
          );
          return;
        }
      }
    }
  }
}

List<String> _quotedKeyCandidates(String key) {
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

String _unescapeKey(String value) {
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

class StringOccurrence {
  const StringOccurrence({
    required this.value,
    required this.offset,
    required this.line,
    required this.column,
  });

  final String value;
  final int offset;
  final int line;
  final int column;
}

/// Collects every string literal in a Dart compilation unit, skipping
/// comments (which the parser never exposes as string literals) and directive
/// URIs. Adjacent and interpolated strings are reported as a single visible
/// value.
List<StringOccurrence> collectDartStrings(DartDocument document) {
  final collector = _StringCollector(document);
  document.unit.accept(collector);
  return collector.strings;
}

class _StringCollector extends RecursiveAstVisitor<void> {
  _StringCollector(this.document);

  final DartDocument document;
  final List<StringOccurrence> strings = <StringOccurrence>[];

  void _add(String value, int offset) {
    final position = document.lines.positionAt(offset);
    strings.add(
      StringOccurrence(
        value: value,
        offset: offset,
        line: position.line,
        column: position.column,
      ),
    );
  }

  @override
  void visitImportDirective(ImportDirective node) {}
  @override
  void visitExportDirective(ExportDirective node) {}
  @override
  void visitPartDirective(PartDirective node) {}
  @override
  void visitPartOfDirective(PartOfDirective node) {}
  @override
  void visitLibraryDirective(LibraryDirective node) {}

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {
    _add(node.value, node.offset);
  }

  @override
  void visitAdjacentStrings(AdjacentStrings node) {
    final value = constantStringValue(node);
    if (value != null) {
      _add(value, node.offset);
      return;
    }
    super.visitAdjacentStrings(node);
  }

  @override
  void visitStringInterpolation(StringInterpolation node) {
    final buffer = StringBuffer();
    for (final element in node.elements) {
      if (element is InterpolationString) {
        buffer.write(element.value);
      } else if (element is InterpolationExpression) {
        buffer.write(r'${...}');
      }
    }
    _add(buffer.toString(), node.offset);
    for (final element in node.elements) {
      if (element is InterpolationExpression) {
        element.expression.accept(this);
      }
    }
  }
}
