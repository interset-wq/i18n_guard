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
  i18n_guard check --config <path> [--root <dir>] [--json]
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
    ..addFlag(
      'json',
      negatable: false,
      help: 'Write a machine-readable JSON report to stdout.',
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
  final jsonOutput = command['json'] as bool? ?? false;

  try {
    final config = loadConfig(configPath, cliRoot: rootOption);
    final report = runGuard(config);
    if (jsonOutput) {
      output.writeln(
        const JsonEncoder.withIndent('  ').convert(report.toJson()),
      );
    } else {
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
