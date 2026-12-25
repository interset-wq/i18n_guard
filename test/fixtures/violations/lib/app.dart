// 中文注释不应触发任何诊断。
/* 块注释中的 context.s('commented.key') 也不应被识别。 */
String demo(dynamic context, dynamic strings) {
  // context.s('commented.out') is a comment, not a usage.
  final a = context.s('source.used');
  final b = strings('strings.used');
  final c = strings.get('get.used');
  final d = context.s('missing.source.key');
  final e = strings('missing.source.strings');
  const hardcoded = '硬编码中文';
  const rawHardcoded = r'原始中文';
  const tripleHardcoded = '''三引号中文''';
  const interpolated = '前缀 $hardcoded 中文插值';
  const allowed = '已取消克隆';
  return '$a$b$c$d$e$hardcoded$rawHardcoded$tripleHardcoded$interpolated$allowed';
}
