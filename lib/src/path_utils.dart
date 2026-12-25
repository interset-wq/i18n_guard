/// Normalizes a path to a forward-slash, root-relative display path.
String toPosix(String path) {
  var normalized = path.replaceAll('\\', '/');
  while (normalized.startsWith('./')) {
    normalized = normalized.substring(2);
  }
  return normalized;
}

/// One-based line/column position in a source string.
class SourcePosition {
  const SourcePosition(this.line, this.column);
  final int line;
  final int column;
}

/// Converts UTF-16 offsets to one-based line and column numbers.
class LineIndex {
  LineIndex(String content) : _lineStarts = <int>[0] {
    for (var i = 0; i < content.length; i++) {
      if (content.codeUnitAt(i) == 0x0A) {
        _lineStarts.add(i + 1);
      }
    }
  }

  final List<int> _lineStarts;

  int lineOf(int offset) {
    var low = 0;
    var high = _lineStarts.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (_lineStarts[mid] <= offset) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low + 1;
  }

  SourcePosition positionAt(int offset) {
    final safeOffset = offset < 0 ? 0 : offset;
    final line = lineOf(safeOffset);
    return SourcePosition(line, safeOffset - _lineStarts[line - 1] + 1);
  }
}
