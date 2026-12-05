import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Resolves a writable `SClinic` directory.
///
/// Portable-First Strategy:
/// 1. When running `sclinic_app.exe` from a writable location, stores `sclinic.db`,
///    `Backups`, and `Attachments` inside `<exe_dir>\sclinic_data\`.
/// 2. If `<exe_dir>` is read-only (e.g. `C:\Program Files\`), falls back to
///    AppSupport, LocalAppData, or SystemTemp (`errno = 5` safe).
Future<Directory> resolveWritableAppDir([String? subFolder]) async {
  final exeFile = File(Platform.resolvedExecutable);
  final exeName = p.basename(exeFile.path).toLowerCase();
  final isAppBinary = exeName == 'sclinic_app.exe';

  final candidates = <Future<Directory?> Function()>[
    if (isAppBinary)
      () async => Directory(p.join(exeFile.parent.path, 'sclinic_data')),
    () async => getApplicationSupportDirectory().timeout(
          const Duration(milliseconds: 500),
        ),
    () async {
      final local = Platform.environment['LOCALAPPDATA'];
      if (local != null && local.isNotEmpty) {
        return Directory(p.join(local, 'SClinic'));
      }
      return null;
    },
    () async => Directory(p.join(exeFile.parent.path, 'sclinic_data')),
    () async => Directory(p.join(Directory.systemTemp.path, 'SClinic')),
  ];

  for (final resolve in candidates) {
    try {
      final base = await resolve();
      if (base == null) continue;
      final dir = (subFolder == null || subFolder == 'SClinic')
          ? base
          : Directory(p.join(base.path, subFolder));
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final probe = File(p.join(dir.path, '.write_probe'));
      probe.writeAsStringSync('ok');
      if (probe.existsSync()) {
        probe.deleteSync();
      }
      return dir;
    } catch (_) {
      continue;
    }
  }

  final fallback = (subFolder == null || subFolder == 'SClinic')
      ? Directory(p.join(Directory.systemTemp.path, 'SClinic'))
      : Directory(p.join(Directory.systemTemp.path, 'SClinic', subFolder));
  if (!fallback.existsSync()) {
    fallback.createSync(recursive: true);
  }
  return fallback;
}
