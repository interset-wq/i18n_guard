// English fixture table with comments and non-trivial string forms.
const Map<String, String> enValues = <String, String>{
  // 'commented.out': 'should be ignored',
  /* block comment 'another.ignored': 'ignored' */
  'greeting.hello': 'Hello',
  'items.count': '{count} items',
  'raw.value': r'Raw value',
  'triple.value': '''Triple
line''',
  'adjacent.value':
      'Adjacent '
      'value',
  'multi.line':
      'Multi '
      'line',
  'only.en': 'Only English',
  'source.used': 'Source used',
  'strings.used': 'Strings used',
  'get.used': 'Get used',
};
