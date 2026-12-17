import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/app_providers.dart';
import 'core/config/app_config.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_fontLicences);

  final AppConfig config;
  try {
    config = AppConfig.fromEnvironment();
  } on ConfigException catch (error) {
    runApp(ConfigErrorApp(error.message));
    return;
  }

  runApp(
    ProviderScope(
      overrides: [appConfigProvider.overrideWithValue(config), serverPingOverride],
      // A failed request is shown to the user, not repeated behind their back.
      retry: (retryCount, error) => null,
      child: const App(),
    ),
  );
}

Stream<LicenseEntry> _fontLicences() async* {
  for (final name in ['Montserrat', 'Inter']) {
    yield LicenseEntryWithLineBreaks([name], await rootBundle.loadString('assets/fonts/OFL-$name.txt'));
  }
}
