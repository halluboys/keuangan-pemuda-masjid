import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/database/app_database.dart';
import 'core/security/pin_aplikasi.dart';
import 'core/theme/app_theme.dart';
import 'features/beranda.dart';
import 'features/kunci_aplikasi.dart';

class PemudaMasjidApp extends StatefulWidget {
  const PemudaMasjidApp({super.key, required this.store, this.pin});
  final AppDatabase store;
  final PinAplikasi? pin;

  @override
  State<PemudaMasjidApp> createState() => _PemudaMasjidAppState();
}

class _PemudaMasjidAppState extends State<PemudaMasjidApp> {
  final kembali = PenghalangKembali();
  ThemeMode tema = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_muatTema);
    _muatTema();
  }

  Future<void> _muatTema() async {
    final baru = bacaTema(await widget.store.bacaTema());
    if (mounted && tema != baru) setState(() => tema = baru);
  }

  @override
  void dispose() {
    widget.store.removeListener(_muatTema);
    kembali.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Pemuda Masjid',
    debugShowCheckedModeBanner: false,
    locale: const Locale('id', 'ID'),
    supportedLocales: const [Locale('id', 'ID')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: temaPemuda(),
    darkTheme: temaPemuda(brightness: Brightness.dark),
    themeMode: tema,
    navigatorObservers: [if (widget.pin != null) kembali],
    builder: (_, child) => widget.pin == null
        ? child!
        : KunciAplikasi(pin: widget.pin!, kembali: kembali, child: child!),
    home: Beranda(store: widget.store, pin: widget.pin),
  );
}
