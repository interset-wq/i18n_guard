// 中文注释应被忽略。
String demo(dynamic context, dynamic strings) {
  final a = context.s('app.title');
  final b = strings('greeting');
  final c = strings.get('items');
  const raw = r'''multi
line''';
  const adjacent =
      'Hello '
      'world';
  return '$a$b$c$raw$adjacent';
}
