// 这是注释，不是硬编码字符串。
String demo(dynamic context, dynamic strings) {
  final a = context.s('home.title');
  final b = strings('settings.title');
  final c = strings.get('settings.hint');
  return '$a$b$c';
}
