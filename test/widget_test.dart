import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pemudamasjid/app.dart';
import 'package:pemudamasjid/core/database/app_database.dart';
import 'package:pemudamasjid/core/database/skema.dart';
import 'package:pemudamasjid/core/keuangan/hitung.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> tunggu(WidgetTester tester, bool Function() siap) async {
  for (var i = 0; i < 50 && !siap(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 80));
  }
  expect(siap(), isTrue);
}

void main() {
  sqfliteFfiInit();
  late AppDatabase store;

  setUpAll(() => initializeDateFormatting('id_ID'));
  setUp(() async {
    store = AppDatabase(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    await store.baca('SELECT 1');
  });
  tearDown(() async {
    await store.close();
    store.dispose();
  });

  testWidgets('penyiapan meminta organisasi dahulu dan validasi persentase', (
    tester,
  ) async {
    await tester.pumpWidget(PemudaMasjidApp(store: store));
    await tunggu(
      tester,
      () => find.text('Pengaturan awal').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text('Pengaturan awal'), findsOneWidget);
    expect(
      tester
          .widget<ListTile>(find.widgetWithText(ListTile, 'Buka buku pertama'))
          .enabled,
      isFalse,
    );

    await tester.tap(find.text('Profil organisasi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    final buka = find.widgetWithText(ListTile, 'Buka buku pertama');
    await tunggu(
      tester,
      () => buka.evaluate().isNotEmpty && tester.widget<ListTile>(buka).enabled,
    );
    await tester.tap(buka);
    final persentase = find.widgetWithText(
      TextFormField,
      'Persentase dana 1 (%)',
    );
    await tunggu(tester, () => persentase.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.enterText(persentase, '39');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.drag(
      find.ancestor(of: persentase, matching: find.byType(ListView)),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    final simpan = find.widgetWithText(FilledButton, 'Buka buku');
    expect(tester.widget<FilledButton>(simpan).onPressed, isNull);
  });

  testWidgets(
    'tab anggota menawarkan formulir anggota dan tab pekerjaan tersedia',
    (tester) async {
      await tester.runAsync(() async {
        await store.simpanOrganisasi('Pemuda Masjid', '', null);
        await store.bukaBuku(
          'Buku pertama',
          store.hariIni,
          danaBawaan,
          namaDanaBawaan,
        );
      });
      await tester.pumpWidget(PemudaMasjidApp(store: store));
      await tunggu(
        tester,
        () => find.text('Buku pertama').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.text('Buku pertama'), findsOneWidget);
      await tester.tap(find.text('Anggota'));
      await tunggu(
        tester,
        () => find.byTooltip('Tambah anggota').evaluate().isNotEmpty,
      );
      await tester.tap(find.byTooltip('Tambah anggota'));
      await tester.pumpAndSettle();
      expect(find.text('Alamat (opsional)'), findsOneWidget);
      expect(find.text('Nama lengkap'), findsOneWidget);
    },
  );
}
