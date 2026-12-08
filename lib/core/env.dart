import 'dart:io';

import 'package:path/path.dart' as p;

/// Reads `KEY=value` lines from `<root>/.env` (not in git, see `.env.example`),
/// then lets real environment variables override them. Blank lines and `#`
/// comments are skipped; values may be wrapped in single or double quotes.
Map<String, String> loadEnv(String root) {
  final env = <String, String>{};
  final file = File(p.join(root, '.env'));

  if (file.existsSync()) {
    for (var line in file.readAsLinesSync()) {
      line = line.trim();

      if (line.isEmpty || line.startsWith('#')) {
        continue;
      }

      if (line.startsWith('export ')) {
        line = line.substring(7).trim();
      }

      final eq = line.indexOf('=');

      if (eq <= 0) {
        continue;
      }

      var value = line.substring(eq + 1).trim();

      if (value.length >= 2 &&
          (value.startsWith('"') && value.endsWith('"') ||
              value.startsWith("'") && value.endsWith("'"))) {
        value = value.substring(1, value.length - 1);
      }

      env[line.substring(0, eq).trim()] = value;
    }
  }

  for (final e in Platform.environment.entries) {
    if (e.value.isNotEmpty) {
      env[e.key] = e.value;
    }
  }

  return env;
}
