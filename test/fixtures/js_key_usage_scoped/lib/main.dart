String demo(dynamic context) {
  final a = context.s('shared');
  final b = uiLabel('dart.js.scoped.ignored');
  final c = dartOnly('dart.only');
  final d = dartOnly('missing.dart.only');
  final e = allLang('missing.all.dart');
  return '$a$b$c$d$e';
}
