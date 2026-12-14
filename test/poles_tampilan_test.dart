import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pemudamasjid/app.dart';
import 'package:pemudamasjid/core/database/app_database.dart';
import 'package:pemudamasjid/features/komponen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'widget_test.dart' show siapkanMutasiKas, tunggu;

void main() {
  sqfliteFfiInit();
  for (final mode in ['light', 'dark']) {
    testWidgets('layar utama pada lebar 360 dp ($mode)', (tester) async {
      PackageInfo.setMockInitialValues(
        appName: 'KasKita',
        packageName: 'org.haluboy.pemudamasjid',
        version: '1.4.10',
        buildNumber: '16',
        buildSignature: '',
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = AppDatabase(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        sekarang: () => DateTime(2026, 11, 25),
      );
      addTearDown(() async {
        await store.close();
        store.dispose();
      });
      final keluaran = Platform.environment['KASKITA_UI_DIR'];
      await tester.runAsync(() async {
        await initializeDateFormatting('id_ID');
        if (keluaran != null) {
          final font = FontLoader('Plus Jakarta Sans');
          for (final bobot in ['Regular', 'SemiBold', 'Bold']) {
            font.addFont(
              rootBundle.load(
                'assets/fonts/plus_jakarta_sans/PlusJakartaSans-$bobot.ttf',
              ),
            );
          }
          await font.load();
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
          await (FontLoader('Roboto')..addFont(
                rootBundle.load(
                  'assets/fonts/plus_jakarta_sans/PlusJakartaSans-Regular.ttf',
                ),
              ))
              .load();
        }
        await siapkanMutasiKas(store);
        await store.simpanTema(mode);
      });
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: PemudaMasjidApp(store: store),
        ),
      );

      Future<void> layar(String nama, Finder penanda) async {
        await tester.pump(const Duration(milliseconds: 400));
        await tunggu(
          tester,
          () =>
              penanda.evaluate().isNotEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty,
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
        expect(Theme.of(tester.element(penanda.first)).brightness.name, mode);
        if (keluaran == null) return;
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          final image = await render.toImage(pixelRatio: 2);
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          await File(
            '$keluaran/$mode-$nama.png',
          ).writeAsBytes(png.buffer.asUint8List());
          image.dispose();
        });
      }

      await layar('beranda', find.text('Pemuda Masjid'));
      final total = find.text('Rp 2.250.000');
      final nominal = tester.widget<Text>(total);
      expect(
        nominal.style?.fontFeatures,
        contains(const ui.FontFeature.tabularFigures()),
      );
      final ringkasan = tester.widget<Card>(
        find.ancestor(of: total, matching: find.byType(Card)),
      );
      expect(
        ringkasan.color,
        isNot(Theme.of(tester.element(total)).cardTheme.color),
      );
      await tester.tap(find.byTooltip('Pengaturan'));
      await layar('pengaturan', find.text('Profil organisasi'));
      final tentang = find.text('Tentang aplikasi');
      await tester.scrollUntilVisible(tentang, 120);
      await tester.tap(tentang);
      await tester.pumpAndSettle();
      expect(find.text('1.4.10'), findsOneWidget);
      Navigator.of(tester.element(find.byType(AboutDialog))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anggota'));
      await layar('anggota', find.text('Ahmad'));
      await tester.tap(find.text('Pekerjaan'));
      await layar('pekerjaan', find.text('Bersih halaman'));
      final daftarNominal = tester.widget<Text>(
        find.descendant(
          of: find.byType(TeksNominal),
          matching: find.byType(Text),
        ),
      );
      expect(daftarNominal.textAlign, TextAlign.end);
      expect(
        daftarNominal.style!.fontSize!,
        lessThan(nominal.style!.fontSize!),
      );
      await tester.tap(find.text('Bersih halaman'));
      await layar('detail', find.textContaining('Upah untuk organisasi'));
      if (mode == 'dark') {
        final tombol = find.widgetWithText(FilledButton, 'Penerimaan upah');
        final gaya = Theme.of(tester.element(tombol)).filledButtonTheme.style!;
        final latar = gaya.backgroundColor!.resolve({})!.computeLuminance();
        final teks = gaya.foregroundColor!.resolve({})!.computeLuminance();
        expect((latar + 0.05) / (teks + 0.05), greaterThanOrEqualTo(4.5));
      }
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kas'));
      await layar('kas', find.text('Filter pengeluaran'));
      await tester.tap(find.text('Laporan'));
      await layar('laporan', find.text('Periode buku'));
    });
  }
}
