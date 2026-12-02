import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final config = AppConfig.fromEnvironment();
    runApp(
      ProviderScope(
        overrides: [configProvider.overrideWithValue(config)],
        child: const HansardApp(),
      ),
    );
  } on FormatException {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Hansard Studio needs a valid HTTPS API_BASE_URL ending in /api/v1/. Contact your application administrator.',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
