import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pemudamasjid/app.dart';
import 'package:pemudamasjid/core/database/app_database.dart';
import 'package:pemudamasjid/core/database/skema.dart';
import 'package:pemudamasjid/core/keuangan/hitung.dart';
import 'package:pemudamasjid/features/pengaturan/pengaturan.dart';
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

  testWidgets('Beranda membuka piutang menurut jenis dan riwayat dana buku', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.simpanOrganisasi('Pemuda Masjid', '', null);
      await store.bukaBuku(
        'Buku dasbor',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
      );
      final hadir = await store.simpanAnggota({
        'nama': 'Ahmad',
        'aktif': 1,
        'tanggal': store.hariIni,
      });
      final alpa = await store.simpanAnggota({
        'nama': 'Budi',
        'aktif': 1,
        'tanggal': store.hariIni,
      });
      await store.simpanPekerjaan(
        {'nama': 'Bersih halaman', 'pemberi': 'Pak Hasan', 'nominal': 2000000},
        {
          store.hariIni: {hadir: Kehadiran.hadir, alpa: Kehadiran.tidakHadir},
        },
        finalkan: true,
      );
    });
    await tester.pumpWidget(PemudaMasjidApp(store: store));
    await tunggu(
      tester,
      () => find.text('Piutang pemberi kerja').evaluate().isNotEmpty,
    );
    for (final (label, nama, lain) in [
      ('Piutang pemberi kerja', 'Pak Hasan', 'Budi'),
      ('Piutang anggota', 'Budi', 'Pak Hasan'),
    ]) {
      final kartu = find.text(label);
      await tester.ensureVisible(kartu);
      await tester.tap(kartu);
      await tunggu(tester, () => find.text(nama).evaluate().isNotEmpty);
      expect(find.text(lain), findsNothing);
      if (label == 'Piutang anggota') {
        final hari = find.textContaining('Hari ke-1,');
        expect(hari, findsOneWidget);
        await tester.tap(hari);
        await tunggu(
          tester,
          () => find.text('Pembayaran denda').evaluate().isNotEmpty,
        );
        await tunggu(tester, () => hari.evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    final dana = find.text(namaDanaBawaan[danaKegiatan]!);
    await tester.ensureVisible(dana);
    await tester.pumpAndSettle();
    await tester.tap(dana);
    await tunggu(
      tester,
      () => find.text('Alokasi pemasukan buku ini').evaluate().isNotEmpty,
    );
    expect(find.text('Buku dasbor'), findsWidgets);
  });

  testWidgets('seluruh menu Kas langsung terlihat pada lebar 360 dp', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await store.simpanOrganisasi('Pemuda Masjid', '', null);
      await store.bukaBuku(
        'Buku kas',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
      );
    });
    await tester.pumpWidget(PemudaMasjidApp(store: store));
    await tunggu(
      tester,
      () => find.text('Pemasukan tercatat').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Kas'));
    await tunggu(
      tester,
      () => find.text('Belum ada transaksi yang sesuai.').evaluate().isNotEmpty,
    );
    for (final label in [
      'Pengeluaran',
      'Denda',
      'Piutang',
      'Pemasukan',
      'Pindah dana',
      'Kegiatan',
    ]) {
      final pilih = find.widgetWithText(ChoiceChip, label);
      expect(pilih.hitTestable(), findsOneWidget);
      expect(tester.getRect(pilih).right, lessThanOrEqualTo(360));
    }
    expect(find.byTooltip('Tambah pengeluaran'), findsOneWidget);
  });

  testWidgets(
    'pilihan tema dimulai dari sistem dan Gelap bertahan saat app dibuka kembali',
    (tester) async {
      await tester.runAsync(() async {
        await store.simpanOrganisasi('Pemuda Masjid', '', null);
        await store.bukaBuku(
          'Aktif',
          store.hariIni,
          danaBawaan,
          namaDanaBawaan,
        );
      });
      await tester.pumpWidget(PemudaMasjidApp(store: store));
      await tunggu(
        tester,
        () => find.byTooltip('Pengaturan').evaluate().isNotEmpty,
      );
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.system,
      );
      await tester.tap(find.byTooltip('Pengaturan'));
      await tunggu(tester, () => find.text('Tema').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tema'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gelap'));
      await tunggu(
        tester,
        () =>
            tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode ==
            ThemeMode.dark,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(PemudaMasjidApp(store: store));
      await tunggu(
        tester,
        () =>
            tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode ==
            ThemeMode.dark,
      );
      await tunggu(
        tester,
        () => find.text('Pemasukan tercatat').evaluate().isNotEmpty,
      );
    },
  );

  testWidgets(
    'alokasi lima dana menyisakan persentase dan tidak bisa melampaui 100%',
    (tester) async {
      await tester.pumpWidget(MaterialApp(home: FormBuku(store: store)));
      final tambah = find.text('Tambah dana');
      Finder persen(int i) =>
          find.widgetWithText(TextFormField, 'Persentase dana $i (%)');
      await tunggu(tester, () => persen(1).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.enterText(persen(1), '20');
      await tester.pump();
      expect(find.text('Sisa persentase: 20%'), findsOneWidget);
      await tester.ensureVisible(tambah);
      await tester.pumpAndSettle();
      await tester.tap(tambah);
      await tester.pumpAndSettle();
      await tester.ensureVisible(tambah);
      await tester.pumpAndSettle();
      await tester.tap(tambah);
      await tester.pumpAndSettle();
      expect(persen(5), findsOneWidget);
      await tester.ensureVisible(persen(4));
      await tester.enterText(persen(4), '12');
      await tester.pumpAndSettle();
      await tester.ensureVisible(persen(5));
      await tester.enterText(persen(5), '9');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: persen(5),
                matching: find.byType(EditableText),
              ),
            )
            .controller
            .text,
        '0',
      );
      final simpan = find.widgetWithText(FilledButton, 'Buka buku');
      expect(tester.widget<FilledButton>(simpan).onPressed, isNull);
      await tester.enterText(persen(5), '8');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(simpan).onPressed, isNotNull);
    },
  );

  testWidgets('tombol tambah kas tidak tampil saat melihat buku lama', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.simpanOrganisasi('Pemuda Masjid', '', null);
      final lama = await store.bukaBuku(
        'Buku lama',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
      );
      await store.tutupBuku(lama, store.hariIni);
      await store.bukaBuku(
        'Buku aktif',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
      );
    });
    await tester.pumpWidget(PemudaMasjidApp(store: store));
    await tunggu(tester, () => find.text('Kas').evaluate().isNotEmpty);
    await tester.tap(find.text('Kas'));
    final buku = find.text('Buku aktif');
    await tunggu(tester, () => buku.evaluate().isNotEmpty);
    final tambah = find.byTooltip('Tambah pengeluaran');
    expect(tambah, findsOneWidget);
    await tester.tap(buku);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buku lama').last);
    await tester.pumpAndSettle();
    await tunggu(
      tester,
      () =>
          find.text('Buku lama').evaluate().isNotEmpty &&
          find.text('Belum ada transaksi yang sesuai.').evaluate().isNotEmpty,
    );
    expect(tambah, findsNothing);
  });

  testWidgets('rentang bebas tetap sah setelah mengganti tanggal acuan', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.simpanOrganisasi('Pemuda Masjid', '', null);
      await store.bukaBuku(
        'Buku aktif',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
      );
    });
    await tester.pumpWidget(PemudaMasjidApp(store: store));
    await tunggu(tester, () => find.text('Laporan').evaluate().isNotEmpty);
    await tester.tap(find.text('Laporan'));
    final periode = find.ancestor(
      of: find.text('Pilihan periode'),
      matching: find.byWidgetPredicate((w) => w is DropdownButtonFormField),
    );
    await tunggu(tester, () => periode.evaluate().isNotEmpty);
    Future<void> pilihMode(String label) async {
      await tester.tap(periode);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await pilihMode('Harian');
    await tester.tap(find.textContaining('Tanggal acuan:'));
    await tester.pumpAndSettle();
    final kalender = find.byType(CalendarDatePicker);
    tester
        .widget<CalendarDatePicker>(kalender)
        .onDateChanged(
          DateTime.parse(store.hariIni).subtract(const Duration(days: 1)),
        );
    await tester.pump();
    final ok = MaterialLocalizations.of(tester.element(kalender)).okButtonLabel;
    await tester.tap(find.text(ok));
    await tester.pumpAndSettle();
    await pilihMode('Rentang tanggal');
    final mulai = tester.widget<Text>(find.textContaining('Mulai:')).data!;
    final sampai = tester.widget<Text>(find.textContaining('Sampai:')).data!;
    expect(
      sampai.replaceFirst('Sampai:', ''),
      mulai.replaceFirst('Mulai:', ''),
    );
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
