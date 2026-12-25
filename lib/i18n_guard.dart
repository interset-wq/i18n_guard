/// Offline localization drift guard for Dart/Flutter and WebView projects.
library;

export 'src/cli.dart' show runCli;
export 'src/config.dart'
    show
        GuardConfig,
        GuardConfigException,
        HardcodedConfig,
        HardcodedDetector,
        KeyUsagePattern,
        LocaleConfig,
        loadConfig;
export 'src/diagnostics.dart'
    show CheckKind, Diagnostic, GuardReport, GuardSummary, LocaleEntry;
export 'src/runner.dart' show runGuard;
export 'src/version.dart' show packageVersion;
