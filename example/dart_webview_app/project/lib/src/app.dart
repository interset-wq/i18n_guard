class DemoContext {
  String s(String key) => key;
}

String buildGreeting(DemoContext context, String name) {
  final title = context.s('app.title');
  final greeting = context.s('greeting.hello');
  final count = context.s('items.count');
  return '$title $greeting $count $name';
}

String saveLabel(DemoContext context) => context.s('action.save');
