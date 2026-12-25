String demo(dynamic context) {
  final a = context.s('hello');
  final b = context.s('missing.json.key');
  return a + b;
}
