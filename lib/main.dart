import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/security/pin_aplikasi.dart';
import 'core/services/cache_cadangan.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await initializeDateFormatting('id_ID');
  try {
    await bersihkanCacheCadangan();
  } on Exception catch (e) {
    debugPrint('Pembersihan cache cadangan gagal: $e');
  }
  runApp(PemudaMasjidApp(store: AppDatabase(), pin: PinAplikasi()));
}
