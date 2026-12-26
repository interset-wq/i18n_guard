import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';

import 'config.dart';
import 'diagnostics.dart';
import 'runner.dart';
import 'version.dart';

const String _usageHeader = '''
i18n_guard - offline localization drift guard for Dart/Flutter and WebView apps

Usage:
  i18n_guard check --config <path> [--root <dir>] [--format <text|json|github>]
  i18n_guard --help
  i18n_guard --version
''';

ArgParser _buildParser() {
  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.')
    ..addFlag('version', negatable: false, help: 'Print the version.');
  final check = ArgParser()
    ..addOption(
      'config',
      abbr: 'c',
      defaultsTo: 'i18n_guard.json',
      help: 'Path to the JSON configuration file.',
    )
    ..addOption(
      'root',
      help: 'Analysis root directory (defaults to config "root" or cwd).',
    )
    ..addOption(
      'format',
      abbr: 'f',
      defaultsTo: 'text',
      allowed: const <String>['text', 'json', 'github', 'github-actions'],
      allowedHelp: const <String, String>{
        'text': 'Human-readable file:line diagnostics (default).',
        'json': 'Machine-readable JSON report.',
        'github': 'GitHub Actions workflow command annotations.',
        'github-actions': 'Alias for github.',
      },
      help: 'Output format.',
    )
    ..addFlag(
      'json',
      negatable: false,
      help: 'Alias for --format json (kept for backward compatibility).',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show check help.');
  parser.addCommand('check', check);
  return parser;
}

/// Runs the CLI and returns the process exit code:
/// 0 clean, 1 violations, 2 usage/config error.
int runCli(List<String> arguments, {StringSink? out, StringSink? err}) {
  final output = out ?? stdout;
  final errors = err ?? stderr;
  final parser = _buildParser();

  ArgResults results;
  try {
    results = parser.parse(arguments);
  } on FormatException catch (error) {
    errors.writeln('i18n_guard: error: ${error.message}');
    errors.writeln(_usageHeader.trimRight());
    return 2;
  }

  if (results['help'] == true) {
    output.writeln(_usageHeader.trimRight());
    output.writeln();
    output.writeln(parser.usage);
    return 0;
  }
  if (results['version'] == true) {
    output.writeln('i18n_guard $packageVersion');
    return 0;
  }
  final command = results.command;
  if (command == null) {
    errors.writeln('i18n_guard: error: missing command (expected "check").');
    errors.writeln(_usageHeader.trimRight());
    return 2;
  }
  if (command.name != 'check') {
    errors.writeln('i18n_guard: error: unknown command "${command.name}".');
    return 2;
  }
  if (command['help'] == true) {
    output.writeln(_usageHeader.trimRight());
    output.writeln();
    output.writeln(parser.commands['check']!.usage);
    return 0;
  }

  final configPath = command['config'] as String;
  final rootOption = command['root'] as String?;
  final format = _resolveFormat(command);

  try {
    final config = loadConfig(configPath, cliRoot: rootOption);
    final report = runGuard(config);
    switch (format) {
      case _OutputFormat.json:
        output.writeln(
          const JsonEncoder.withIndent('  ').convert(report.toJson()),
        );
      case _OutputFormat.github:
        _writeGithubReport(report, output);
      case _OutputFormat.text:
        _writeHumanReport(report, output);
    }
    return report.ok ? 0 : 1;
  } on GuardConfigException catch (error) {
    errors.writeln('i18n_guard: error: ${error.message}');
    return 2;
  } on FileSystemException catch (error) {
    final path = error.path == null ? '' : ' (${error.path})';
    errors.writeln('i18n_guard: error: ${error.message}$path');
    return 2;
  }
}

enum _OutputFormat { text, json, github }

_OutputFormat _resolveFormat(ArgResults command) {
  final jsonFlag = command['json'] as bool? ?? false;
  final raw = command['format'] as String? ?? 'text';
  final format = switch (raw) {
    'json' => _OutputFormat.json,
    'github' || 'github-actions' => _OutputFormat.github,
    _ => _OutputFormat.text,
  };
  // --json flag wins as an explicit backward-compatible alias.
  if (jsonFlag) return _OutputFormat.json;
  return format;
}

String _escapeGithubProperty(String value) {
  return value
      .replaceAll('%', '%25')
      .replaceAll('\r', '%0D')
      .replaceAll('\n', '%0A')
      .replaceAll(':', '%3A')
      .replaceAll(',', '%2C');
}

String _escapeGithubMessage(String value) {
  return value
      .replaceAll('%', '%25')
      .replaceAll('\r', '%0D')
      .replaceAll('\n', '%0A');
}

void _writeGithubReport(GuardReport report, StringSink out) {
  for (final diagnostic in report.diagnostics) {
    final properties = <String>[
      'file=${_escapeGithubProperty(diagnostic.file)}',
      'line=${diagnostic.line}',
      if (diagnostic.column != null) 'col=${diagnostic.column}',
      'title=${_escapeGithubProperty('i18n_guard::${diagnostic.code}')}',
    ].join(',');
    final message = _escapeGithubMessage(
      '${diagnostic.message} (${diagnostic.code})',
    );
    out.writeln('::error $properties::$message');
  }
  // Keep a human-readable summary as a plain line for log readability.
  _writeHumanReport(report, out);
}

void _writeHumanReport(GuardReport report, StringSink out) {
  for (final diagnostic in report.diagnostics) {
    out.writeln(
      '${diagnostic.file}:${diagnostic.line}: '
      '${diagnostic.message} (${diagnostic.code})',
    );
  }
  final summary = report.summary;
  final keyCounts = summary.locales
      .map((locale) => '$locale=${summary.localeKeyCounts[locale] ?? 0}')
      .join(', ');
  if (report.ok) {
    out.writeln(
      'i18n_guard: OK - locales: ${summary.locales.join(', ')}; '
      'keys: $keyCounts; source keys: ${summary.sourceKeyCount}; '
      'files scanned: ${summary.filesScanned}',
    );
    return;
  }
  final checkBreakdown = summary.byCheck.entries
      .where((entry) => entry.value > 0)
      .map((entry) => '${entry.key}=${entry.value}')
      .join(', ');
  out.writeln(
    'i18n_guard: FAILED - ${summary.diagnosticCount} issue(s) '
    '[$checkBreakdown]; keys: $keyCounts; '
    'source keys: ${summary.sourceKeyCount}; '
    'files scanned: ${summary.filesScanned}',
  );
}
