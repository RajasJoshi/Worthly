// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'src/app_state.dart';
import 'src/auto_backup.dart';
import 'src/backup_folders.dart';
import 'src/device.dart';
import 'src/live_prices.dart';
import 'src/rates.dart';
import 'src/reminders.dart';
import 'src/storage.dart';
import 'src/system_updates.dart';
import 'src/ui/app.dart';
import 'src/updates.dart';
import 'src/wallpaper_colours.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString('LICENSE');
    yield LicenseEntryWithLineBreaks(const ['Worthly'], text);
  });

  final dir = await getApplicationSupportDirectory();
  final folders = systemBackupFolders();
  final state = AppState(
    storage: FileStorage(dir),
    rates: RateSource(),
    prices: PriceSource(),
    priceKeys: FilePriceKeyStore(dir),
    device: SystemDevice(),
    updates: updatesBuiltIn && UpdatePlatform.current != null
        ? Updater(source: ReleaseSource(), installer: SystemUpdateInstaller())
        : null,
    reminders: SystemReminders(),
    wallpaper: SystemWallpaperColours(),
    backups: folders == null
        ? null
        : AutoBackups(folders: folders, keys: FileBackupKeyStore(dir)),
  );
  runApp(WorthlyApp(state: state));
  await state.init();
}
