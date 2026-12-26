import 'dart:convert';

import 'package:i18n_guard/i18n_guard.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

String _fixtureDir(String name) {
  return p.normalize(p.absolute(p.join('test', 'fixtures', name)));
}

({int code, String out, String err}) _runFixture(
  String name, {
  bool json = false,
}) {
  final root = _fixtureDir(name);
  final out = StringBuffer();
  final err = StringBuffer();
  final code = runCli(
    <String>[
      'check',
      '--config',
      p.join(root, 'i18n_guard.json'),
      '--root',
      root,
      if (json) '--json',
    ],
    out: out,
    err: err,
  );
  return (code: code, out: out.toString(), err: err.toString());
}

Map<String, Object?> _parseJsonReport(String output) {
  return (jsonDecode(output) as Map<String, dynamic>).cast<String, Object?>();
}

List<Map<String, dynamic>> _diagnostics(Map<String, Object?> report) {
  return (report['diagnostics'] as List<dynamic>).cast<Map<String, dynamic>>();
}

int _countCode(List<Map<String, dynamic>> diagnostics, String code) {
  return diagnostics.where((diagnostic) => diagnostic['code'] == code).length;
}

void main() {
  group('violations fixture', () {
    test('human output reports all checks with file:line locations', () {
      final result = _runFixture('violations');
      expect(result.code, 1);
      expect(result.err, isEmpty);

      final lines = result.out.trimRight().split('\n');
      expect(lines, hasLength(15));
      expect(
        lines.last,
        'i18n_guard: FAILED - 14 issue(s) '
        '[keyParity=3, placeholders=1, missingSourceKeys=2, '
        'hardcodedStrings=8]; keys: en=10, zh=9; source keys: 5; '
        'files scanned: 3',
      );

      expect(
        result.out,
        contains(
          "lib/i18n/en.dart:5: missing key 'greeting.hello' in locale 'zh' (default locale 'en') (missingLocaleKey)",
        ),
      );
      expect(
        result.out,
        contains(
          "lib/i18n/en.dart:16: missing key 'only.en' in locale 'zh' (default locale 'en') (missingLocaleKey)",
        ),
      );
      expect(
        result.out,
        contains(
          'lib/i18n/zh.dart:3: placeholder mismatch for key \'items.count\' in locale \'zh\': missing {count}; unexpected {total} (placeholderMismatch)',
        ),
      );
      expect(
        result.out,
        contains(
          "lib/i18n/zh.dart:16: key 'only.zh' in locale 'zh' is not defined in default locale 'en' (extraLocaleKey)",
        ),
      );
      expect(
        result.out,
        contains(
          "lib/app.dart:8: source key 'missing.source.key' is missing from default locale 'en' (missingSourceKey)",
        ),
      );
      expect(
        result.out,
        contains(
          "lib/app.dart:9: source key 'missing.source.strings' is missing from default locale 'en' (missingSourceKey)",
        ),
      );

      // Hardcoded Dart literals, including raw, triple and interpolated forms.
      expect(
        result.out,
        contains(
          'lib/app.dart:10: hardcoded CJK text in string literal: "硬编码中文" (hardcodedString)',
        ),
      );
      expect(
        result.out,
        contains(
          'lib/app.dart:11: hardcoded CJK text in string literal: "原始中文" (hardcodedString)',
        ),
      );
      expect(
        result.out,
        contains(
          'lib/app.dart:12: hardcoded CJK text in string literal: "三引号中文" (hardcodedString)',
        ),
      );
      expect(
        result.out,
        contains(
          'lib/app.dart:13: hardcoded CJK text in string literal: "前缀 \${...} 中文插值" (hardcodedString)',
        ),
      );

      // Hardcoded JS literals: quoted strings, template quasi and unicode escape.
      expect(
        result.out,
        contains(
          'assets/app.js:3: hardcoded CJK text in string literal: "frontend hardcoded 中文" (hardcodedString)',
        ),
      );
      expect(
        result.out,
        contains(
          'assets/app.js:4: hardcoded CJK text in string literal: "双引号中文" (hardcodedString)',
        ),
      );
      expect(
        result.out,
        contains(
          'assets/app.js:5: hardcoded CJK text in string literal: "模板中文 " (hardcodedString)',
        ),
      );
      expect(
        result.out,
        contains(
          'assets/app.js:6: hardcoded CJK text in string literal: "中文" (hardcodedString)',
        ),
      );

      // Comments, allowlisted paths and allowlisted literal text stay silent.
      expect(result.out, isNot(contains('commented')));
      expect(result.out, isNot(contains('allowed_file')));
      expect(result.out, isNot(contains('中文注释')));
      expect(result.out, isNot(contains('已取消克隆')));
      expect(result.out, isNot(contains('中文目录')));
      expect(result.out, isNot(contains('ignoredRegex')));
    });

    test('--json emits structured diagnostics and non-zero exit', () {
      final result = _runFixture('violations', json: true);
      expect(result.code, 1);
      expect(result.err, isEmpty);
      final report = _parseJsonReport(result.out);
      expect(report['ok'], isFalse);
      expect(report['root'], _fixtureDir('violations'));

      final diagnostics = _diagnostics(report);
      expect(diagnostics, hasLength(14));
      expect(_countCode(diagnostics, 'missingLocaleKey'), 2);
      expect(_countCode(diagnostics, 'extraLocaleKey'), 1);
      expect(_countCode(diagnostics, 'placeholderMismatch'), 1);
      expect(_countCode(diagnostics, 'missingSourceKey'), 2);
      expect(_countCode(diagnostics, 'hardcodedString'), 8);

      final summary = (report['summary'] as Map<String, dynamic>);
      expect(summary['defaultLocale'], 'en');
      expect(summary['locales'], <dynamic>['en', 'zh']);
      expect(summary['localeKeyCounts'], <String, dynamic>{'en': 10, 'zh': 9});
      expect(summary['sourceKeys'], 5);
      expect(summary['filesScanned'], 3);
      expect(summary['diagnostics'], 14);
      expect(summary['byCheck'], <String, dynamic>{
        'keyParity': 3,
        'placeholders': 1,
        'missingSourceKeys': 2,
        'hardcodedStrings': 8,
        'parse': 0,
      });

      final placeholder = diagnostics.firstWhere(
        (diagnostic) => diagnostic['code'] == 'placeholderMismatch',
      );
      expect(placeholder['file'], 'lib/i18n/zh.dart');
      expect(placeholder['line'], 3);
      expect(placeholder['locale'], 'zh');
      expect(placeholder['key'], 'items.count');
      expect(placeholder['check'], 'placeholders');

      final jsLiteral = diagnostics.firstWhere(
        (diagnostic) =>
            diagnostic['file'] == 'assets/app.js' && diagnostic['line'] == 6,
      );
      expect(jsLiteral['literal'], '中文');
      expect(jsLiteral['message'], contains('hardcoded CJK'));

      for (final diagnostic in diagnostics) {
        expect(diagnostic['severity'], 'error');
        expect(diagnostic['file'], isNot('lib/allowed_file.dart'));
        if (diagnostic['file'] == 'assets/app.js') {
          expect(diagnostic['literal'], isNot('已取消克隆'));
        }
      }
    });
  });

  group('multi-file Dart locale tables', () {
    test('merges multiple Dart map files per locale and passes', () {
      final result = _runFixture('multi_dart', json: true);
      expect(result.code, 0);
      final report = _parseJsonReport(result.out);
      expect(report['ok'], isTrue);
      expect(_diagnostics(report), isEmpty);
      final summary = (report['summary'] as Map<String, dynamic>);
      expect(summary['localeKeyCounts'], <String, dynamic>{'en': 4, 'zh': 4});
      expect(summary['sourceKeys'], 3);
      expect(summary['filesScanned'], 1);
    });
  });

  group('JSON locale fixture', () {
    test('clean project passes in human and JSON modes', () {
      final human = _runFixture('clean_json');
      expect(human.code, 0);
      expect(human.err, isEmpty);
      expect(
        human.out.trim(),
        'i18n_guard: OK - locales: en, zh; keys: en=4, zh=4; '
        'source keys: 3; files scanned: 3',
      );

      final jsonResult = _runFixture('clean_json', json: true);
      expect(jsonResult.code, 0);
      expect(jsonResult.err, isEmpty);
      final report = _parseJsonReport(jsonResult.out);
      expect(report['ok'], isTrue);
      expect(_diagnostics(report), isEmpty);
      final summary = (report['summary'] as Map<String, dynamic>);
      expect(summary['localeKeyCounts'], <String, dynamic>{'en': 4, 'zh': 4});
      expect(summary['sourceKeys'], 3);
      expect(summary['filesScanned'], 3);
      expect(summary['byCheck'], <String, dynamic>{
        'keyParity': 0,
        'placeholders': 0,
        'missingSourceKeys': 0,
        'hardcodedStrings': 0,
        'parse': 0,
      });
    });

    test('JSON locale tables detect missing, extra, placeholder and source key drift', () {
      final result = _runFixture('json_violations', json: true);
      expect(result.code, 1);
      final report = _parseJsonReport(result.out);
      expect(report['ok'], isFalse);
      final diagnostics = _diagnostics(report);
      expect(diagnostics, hasLength(4));
      expect(_countCode(diagnostics, 'missingSourceKey'), 1);
      expect(_countCode(diagnostics, 'missingLocaleKey'), 1);
      expect(_countCode(diagnostics, 'extraLocaleKey'), 1);
      expect(_countCode(diagnostics, 'placeholderMismatch'), 1);

      final missing = diagnostics.firstWhere(
        (diagnostic) => diagnostic['code'] == 'missingLocaleKey',
      );
      expect(missing['file'], 'locales/en.json');
      expect(missing['line'], 3);
      expect(missing['key'], 'only.en');
      expect(missing['locale'], 'zh');

      final extra = diagnostics.firstWhere(
        (diagnostic) => diagnostic['code'] == 'extraLocaleKey',
      );
      expect(extra['file'], 'locales/zh.json');
      expect(extra['line'], 3);
      expect(extra['key'], 'extra.zh');

      final placeholder = diagnostics.firstWhere(
        (diagnostic) => diagnostic['code'] == 'placeholderMismatch',
      );
      expect(placeholder['file'], 'locales/zh.json');
      expect(placeholder['line'], 2);
      expect(placeholder['key'], 'hello');
      expect(placeholder['message'], contains('missing {name}'));

      final source = diagnostics.firstWhere(
        (diagnostic) => diagnostic['code'] == 'missingSourceKey',
      );
      expect(source['file'], 'lib/app.dart');
      expect(source['line'], 3);
      expect(source['key'], 'missing.json.key');
    });
  });

  group('JS/TS key usage', () {
    test('default patterns scan JS/TS calls without false positives', () {
      final human = _runFixture('js_key_usage');
      expect(human.code, 1);
      expect(human.err, isEmpty);
      expect(
        human.out,
        contains(
          "web/app.js:12: source key 'missing.js.key' is missing from default "
          "locale 'en' (missingSourceKey)",
        ),
      );
      expect(human.out, isNot(contains('comment.line.missing')));
      expect(human.out, isNot(contains('ordinary.string.missing')));

      final result = _runFixture('js_key_usage', json: true);
      expect(result.code, 1);
      expect(result.err, isEmpty);
      final report = _parseJsonReport(result.out);
      expect(report['ok'], isFalse);
      final diagnostics = _diagnostics(report);
      expect(diagnostics, hasLength(7));
      expect(_countCode(diagnostics, 'missingSourceKey'), 7);

      final byKey = <String, Map<String, dynamic>>{
        for (final diagnostic in diagnostics)
          diagnostic['key'] as String: diagnostic,
      };
      expect(byKey.keys.toSet(), <String>{
        'missing.js.key',
        'missing.escaped',
        'missing.template',
        'missing.inner',
        'missing.after.comment',
        'missing.member.key',
        'missing.ts.key',
      });

      void expectLocation(String key, String file, int line, int column) {
        final diagnostic = byKey[key]!;
        expect(diagnostic['file'], file);
        expect(diagnostic['line'], line);
        expect(diagnostic['column'], column);
        expect(diagnostic['locale'], 'en');
        expect(diagnostic['check'], 'missingSourceKeys');
      }

      expectLocation('missing.js.key', 'web/app.js', 12, 1);
      expectLocation('missing.escaped', 'web/app.js', 14, 1);
      expectLocation('missing.template', 'web/app.js', 16, 1);
      expectLocation('missing.inner', 'web/app.js', 18, 22);
      expectLocation('missing.after.comment', 'web/app.js', 19, 1);
      expectLocation('missing.member.key', 'web/app.js', 20, 1);
      expectLocation('missing.ts.key', 'web/feature.ts', 2, 3);

      // Comments, regex bodies, ordinary strings, unrelated call arguments,
      // and interpolated templates are not key usages.
      for (final key in byKey.keys) {
        expect(key, isNot(contains('comment.')));
        expect(key, isNot(contains('regex.')));
        expect(key, isNot(contains('class.')));
        expect(key, isNot(contains('ordinary.')));
        expect(key, isNot(contains('plain.')));
      }

      final summary = report['summary'] as Map<String, dynamic>;
      expect(summary['localeKeyCounts'], <String, dynamic>{'en': 7, 'zh': 7});
      expect(summary['sourceKeys'], 14);
      expect(summary['filesScanned'], 2);
      expect(summary['diagnostics'], 7);
      expect(summary['byCheck'], <String, dynamic>{
        'keyParity': 0,
        'placeholders': 0,
        'missingSourceKeys': 7,
        'hardcodedStrings': 0,
        'parse': 0,
      });
    });

    test('per-language scoped key usage patterns apply predictably', () {
      final result = _runFixture('js_key_usage_scoped', json: true);
      expect(result.code, 1);
      expect(result.err, isEmpty);
      final report = _parseJsonReport(result.out);
      expect(report['ok'], isFalse);
      final diagnostics = _diagnostics(report);
      expect(diagnostics, hasLength(5));
      expect(_countCode(diagnostics, 'missingSourceKey'), 5);

      final actual = <String>[
        for (final diagnostic in diagnostics)
          '${diagnostic['key']}@${diagnostic['file']}:'
              '${diagnostic['line']}:${diagnostic['column']}',
      ];
      expect(actual, <String>[
        'missing.dart.only@lib/main.dart:5:13',
        'missing.all.dart@lib/main.dart:6:13',
        'missing.custom.js@web/app.js:3:1',
        'missing.all.js@web/app.js:5:1',
        'missing.custom.ts@web/app.ts:2:1',
      ]);

      final summary = report['summary'] as Map<String, dynamic>;
      expect(summary['sourceKeys'], 9);
      expect(summary['filesScanned'], 3);
    });
  });

  group('output formats', () {
    test('github format emits workflow command annotations and summary', () {
      final root = _fixtureDir('violations');
      final out = StringBuffer();
      final err = StringBuffer();
      final code = runCli(
        <String>[
          'check',
          '--config',
          p.join(root, 'i18n_guard.json'),
          '--root',
          root,
          '--format',
          'github',
        ],
        out: out,
        err: err,
      );
      expect(code, 1);
      expect(err, isEmpty);

      final lines = out.toString().trimRight().split('\n');
      final annotations = lines
          .where((line) => line.startsWith('::error '))
          .toList();
      expect(annotations, hasLength(14));
      expect(out.toString(), contains('::error file=lib/i18n/en.dart,line=5,'));
      expect(
        out.toString(),
        contains('title=i18n_guard%3A%3AmissingLocaleKey::'),
      );
      expect(
        out.toString(),
        contains(
          "missing key 'greeting.hello' in locale 'zh' (default locale 'en') (missingLocaleKey)",
        ),
      );
      expect(
        lines.last,
        'i18n_guard: FAILED - 14 issue(s) '
        '[keyParity=3, placeholders=1, missingSourceKeys=2, '
        'hardcodedStrings=8]; keys: en=10, zh=9; source keys: 5; '
        'files scanned: 3',
      );
    });

    test('github-actions format alias is accepted', () {
      final root = _fixtureDir('clean_json');
      final out = StringBuffer();
      final err = StringBuffer();
      final code = runCli(
        <String>[
          'check',
          '--config',
          p.join(root, 'i18n_guard.json'),
          '--root',
          root,
          '--format',
          'github-actions',
        ],
        out: out,
        err: err,
      );
      expect(code, 0);
      expect(err, isEmpty);
      expect(out.toString(), isNot(contains('::error')));
      expect(out.toString(), contains('i18n_guard: OK - '));
    });

    test('--format json is accepted', () {
      final root = _fixtureDir('clean_json');
      final out = StringBuffer();
      final err = StringBuffer();
      final code = runCli(
        <String>[
          'check',
          '--config',
          p.join(root, 'i18n_guard.json'),
          '--root',
          root,
          '--format',
          'json',
        ],
        out: out,
        err: err,
      );
      expect(code, 0);
      expect(err, isEmpty);
      final report = _parseJsonReport(out.toString());
      expect(report['ok'], isTrue);
    });
  });

  group('CLI behavior', () {
    test('missing config and malformed arguments return exit 2', () {
      final out = StringBuffer();
      final err = StringBuffer();
      final missing = runCli(
        <String>['check', '--config', 'test/fixtures/does_not_exist.json'],
        out: out,
        err: err,
      );
      expect(missing, 2);
      expect(out.toString(), isEmpty);
      expect(err.toString(), contains('Config file not found'));

      final badOut = StringBuffer();
      final badErr = StringBuffer();
      final bad = runCli(
        <String>['check', '--unknown-option'],
        out: badOut,
        err: badErr,
      );
      expect(bad, 2);
      expect(badOut.toString(), isEmpty);
      expect(badErr.toString(), contains('i18n_guard: error:'));
    });

    test('help and version succeed', () {
      final helpOut = StringBuffer();
      final help = runCli(
        <String>['--help'],
        out: helpOut,
        err: StringBuffer(),
      );
      expect(help, 0);
      expect(helpOut.toString(), contains('i18n_guard check --config'));

      final versionOut = StringBuffer();
      final version = runCli(
        <String>['--version'],
        out: versionOut,
        err: StringBuffer(),
      );
      expect(version, 0);
      expect(versionOut.toString().trim(), 'i18n_guard $packageVersion');
    });
  });
}
