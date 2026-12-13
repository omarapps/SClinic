import 'dart:io';

import 'package:sbs_erp_utils/sbs_erp_utils.dart';

/// Resolves a writable `SClinic` directory (`sclinic_data`).
Future<Directory> resolveWritableAppDir([String? subFolder]) =>
    resolvePortableAppDir(
      appName: 'SClinic',
      portableFolderName: 'sclinic_data',
      executableName: 'sclinic_app.exe',
      subFolder: subFolder,
    );
