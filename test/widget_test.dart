import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:intl/date_symbol_data_local.dart';
import 'package:pemudamasjid/app.dart';
import 'package:pemudamasjid/core/database/app_database.dart';
import 'package:pemudamasjid/core/database/skema.dart';
import 'package:pemudamasjid/core/keuangan/hitung.dart';
import 'package:pemudamasjid/core/security/pin_aplikasi.dart';
import 'package:pemudamasjid/core/services/data_laporan.dart';
import 'package:pemudamasjid/core/theme/app_theme.dart';
import 'package:pemudamasjid/core/utils/currency.dart';
import 'package:pemudamasjid/core/utils/date.dart';
import 'package:pemudamasjid/core/utils/identitas_anggota.dart';
import 'package:pemudamasjid/features/kas/kas.dart';
import 'package:pemudamasjid/features/komponen.dart';
import 'package:pemudamasjid/features/laporan/laporan.dart';
import 'package:pemudamasjid/features/pengaturan/pengaturan.dart';
import 'package:pemudamasjid/features/pengaturan/pangkas_foto.dart';
import 'package:pemudamasjid/features/pekerjaan/pekerjaan.dart';
import 'package:pemudamasjid/features/riwayat_dasbor.dart';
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

Future<void> cekPencarianPeserta(
  WidgetTester tester,
  String label,
  int ali,
  int budi,
) async {
  final kolom = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(kolom);
  await tester.pumpAndSettle();
  expect(find.text('Anggota #$ali'), findsOneWidget);
  expect(find.text('08123456'), findsOneWidget);
  for (final (id, nama, lainnya) in [
    (ali, 'Ali', 'Budi'),
    (budi, 'Budi', 'Ali'),
  ]) {
    for (final cari in ['Anggota #$id', '#$id', '$id']) {
      await tester.enterText(kolom, cari);
      await tester.pumpAndSettle();
      expect(find.text(nama), findsOneWidget, reason: '$label: $cari');
      if (cari == '$ali') {
        final hasilLain = find.text(lainnya);
        expect(hasilLain, findsOneWidget, reason: '$label: $cari');
        expect(
          tester.getTopLeft(find.text(nama)).dy,
          lessThan(tester.getTopLeft(hasilLain).dy),
        );
      } else {
        expect(find.text(lainnya), findsNothing, reason: '$label: $cari');
      }
    }
  }
  await tester.enterText(kolom, '');
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

Future<void> siapkanMutasiKas(AppDatabase store) async {
  final tanggal = store.hariIni;
  await store.simpanOrganisasi('Pemuda Masjid', '', null);
  final buku = await store.bukaBuku(
    'Buku kas pemuda',
    tanggal,
    danaBawaan,
    namaDanaBawaan,
    saldoAwalPerDana: {danaKas: 400000, danaSosial: 100000},
  );
  await store.koreksiSaldoAwal(
    buku,
    {danaKas: 450000, danaSosial: 100000},
    'Cocokkan catatan kas lama',
    idSaldo: (await store.saldoAwalAktif(buku))!.n('id'),
  );
  final hadir = await store.simpanAnggota({
    'nama': 'Ahmad',
    'aktif': 1,
    'tanggal': tanggal,
  });
  final alpa = await store.simpanAnggota({
    'nama': 'Budi',
    'aktif': 1,
    'tanggal': tanggal,
  });
  final pekerjaan = await store.simpanPekerjaan(
    {'nama': 'Bersih halaman', 'pemberi': 'Pak Hasan', 'nominal': 1000000},
    {
      tanggal: {hadir: Kehadiran.hadir, alpa: Kehadiran.tidakHadir},
    },
    finalkan: true,
  );
  final denda = (await store.piutang())
      .singleWhere((r) => r.s('jenis') == 'denda')
      .n('sumber_id');
  await store.terima('upah', pekerjaan, tanggal, 300000);
  await store.terima('upah', pekerjaan, tanggal, 200000);
  await store.terima('denda', denda, tanggal, 50000);
  await store.catatKas('pemasukan_lain', {
    'nama': 'Sedekah Jumat',
    'jenis': 'Donasi',
    'tanggal': tanggal,
    'nominal': 250000,
    'catatan': 'Kotak sedekah',
  });
  final kategori = await store.simpanKategori('Perlengkapan', danaKas);
  await store.catatKas('pengeluaran', {
    'nama': 'Konsumsi kerja bakti',
    'kategori_id': kategori,
    'dana_id': danaKas,
    'tanggal': tanggal,
    'nominal': 85000,
  });
  await store.catatKas('pemindahan_dana', {
    'dari': danaKas,
    'ke': danaSosial,
    'tanggal': tanggal,
    'nominal': 30000,
    'alasan': 'Tambahan bantuan warga',
  });
}

void main() {
  test('pencarian peserta mengenali semua bentuk nomor anggota', () {
    final anggota = {
      'id': 12,
      'nama': 'Ali',
      'kode': 'PM-0042',
      'no_hp': '08112',
    };
    final lainnya = {'id': 112, 'nama': 'Budi', 'kode': 'PM-0112'};
    for (final cari in [
      'Anggota #12',
      '#12',
      '  anggota #12 ',
      'Ali',
      'PM-0042',
      '08112',
    ]) {
      expect(cariAnggota([anggota, lainnya], cari), [anggota]);
    }
    expect(cariAnggota([anggota, lainnya], '#13'), isEmpty);
  });

  test(
    'pencarian menggabungkan ID, nama, telepon, dan kode tanpa duplikat',
    () {
      final nomor = {'id': 12, 'nama': 'Ali', 'no_hp': '08112'};
      final telepon = {'id': 4, 'nama': 'Budi', 'no_hp': '08112'};
      final nama = {'id': 5, 'nama': 'Grup 12'};
      final kode = {'id': 112, 'nama': 'Candra', 'kode': 'PM-0112'};
      final anggota = [telepon, nama, kode, nomor];
      expect(cariAnggota(anggota, '12'), [nomor, telepon, nama, kode]);
      expect(cariAnggota(anggota, '#12'), [nomor]);
    },
  );

  test('rincian pemilih membedakan anggota senama tanpa kode', () {
    expect(
      rincianPemilihAnggota([
        {'id': 1, 'nama': 'Ali', 'no_hp': '08123'},
        {'id': 2, 'nama': 'Ali'},
        {'id': 3, 'nama': 'Ali', 'no_hp': '08456'},
        {'id': 4, 'nama': 'Ali', 'no_hp': '08456'},
      ]),
      {
        1: '08123',
        2: 'Anggota #2',
        3: '08456 · Anggota #3',
        4: '08456 · Anggota #4',
      },
    );
  });

  sqfliteFfiInit();
  late AppDatabase store;

  setUpAll(() => initializeDateFormatting('id_ID'));
  test('waktu audit memakai tanggal dan jam setempat', () {
    final waktu = DateTime.utc(2026, 1, 1, 23, 45).toLocal();
    expect(
      waktuTeks('2026-01-01T23:45:00Z'),
      '${formatTanggal(waktu)} · ${formatJam(waktu)}',
    );
    expect(waktuTeks(''), '—');
  });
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

  testWidgets('pemilih laporan anggota tidak meluap pada lebar 360 dp', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const nama = 'Muhammad Ahmad Fauzi Pratama Al Ikhlas';
    await tester.runAsync(() async {
      await store.simpanOrganisasi('Pemuda Masjid', '', null);
      await store.bukaBuku(
        'Buku aktif',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
      );
      for (final hp in ['08123', '08456']) {
        await store.simpanAnggota({
          'nama': nama,
          'no_hp': hp,
          'aktif': 1,
          'tanggal': store.hariIni,
        });
      }
    });
    await tester.pumpWidget(PemudaMasjidApp(store: store));
    final laporan = find.widgetWithText(NavigationDestination, 'Laporan');
    await tunggu(tester, () => laporan.evaluate().isNotEmpty);
    await tester.tap(laporan);
    Finder dropdown(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is DropdownButtonFormField),
    );
    final jenis = dropdown('Jenis laporan');
    await tunggu(tester, () => jenis.evaluate().isNotEmpty);
    await tester.tap(jenis);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Laporan anggota').last);
    final anggota = dropdown('Anggota');
    await tunggu(tester, () => anggota.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.ensureVisible(anggota);
    await tester.tap(anggota);
    await tester.pumpAndSettle();
    expect(find.text('08123').hitTestable(), findsOneWidget);
    await tester.tap(find.text('08456').hitTestable());
    await tunggu(tester, () => anggota.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final namaTerpilih = find.descendant(
      of: anggota,
      matching: find.text(nama),
    );
    final teks = tester.widget<Text>(namaTerpilih);
    expect(teks.maxLines, 1);
    expect(teks.overflow, TextOverflow.ellipsis);
    expect(find.text('08456').hitTestable(), findsNothing);
  });

  testWidgets('pratinjau mengenali anggota senama di luar rentang laporan', (
    tester,
  ) async {
    final (buku, anggota) = (await tester.runAsync(() async {
      final kemarin = tanggalIso(
        DateTime.parse(store.hariIni).subtract(const Duration(days: 1)),
      );
      final idBuku = await store.bukaBuku(
        'Buku Uji',
        kemarin,
        danaBawaan,
        namaDanaBawaan,
      );
      final id = await store.simpanAnggota({
        'nama': 'Ali',
        'no_hp': '08123',
        'aktif': 1,
        'tanggal': kemarin,
      });
      await store.simpanAnggota({
        'nama': 'Ali',
        'no_hp': '08123',
        'aktif': 1,
        'tanggal': store.hariIni,
      });
      return (
        (await store.baca('SELECT * FROM periode_buku WHERE id=?', [
          idBuku,
        ])).single,
        (await store.baca('SELECT * FROM anggota WHERE id=?', [id])).single,
      );
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        home: PratinjauLaporan(
          store: store,
          jenis: JenisLaporan.anggota,
          anggota: anggota,
          filter: (
            buku: buku,
            dari: buku.s('tanggal_buka'),
            sampai: buku.s('tanggal_buka'),
            label: 'Buku Uji',
            pekerjaan: null,
            kategori: null,
            dana: null,
            kegiatan: null,
          ),
        ),
      ),
    );
    final identitas = find.text('Ali (Anggota #${anggota.n('id')})');
    await tunggu(tester, () => identitas.evaluate().isNotEmpty);
    expect(find.text('08123'), findsOneWidget);
  });

  testWidgets('ekspor PDF rentang mencakup anggota yang dicatat belakangan', (
    tester,
  ) async {
    const channel = MethodChannel('org.haluboy.pemudamasjid/laporan');
    final messenger = tester.binding.defaultBinaryMessenger;
    final unduhan = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'simpan');
      expect(call.arguments['bytes'], isNotEmpty);
      unduhan.add(call.arguments['nama'] as String);
      return {'uri': 'content://uji/laporan'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final hariIni = DateTime.parse(store.hariIni);
    final akhir = tanggalIso(DateTime(hariIni.year, hariIni.month, 0));
    final filter = (
      buku: null,
      dari: akhir,
      sampai: akhir,
      label: 'Bulan lalu',
      pekerjaan: null,
      kategori: null,
      dana: null,
      kegiatan: null,
    );
    await tester.runAsync(() async {
      await store.bukaBuku('Buku Uji', akhir, danaBawaan, namaDanaBawaan);
      final hadir = await store.simpanAnggota({
        'nama': 'Ali',
        'aktif': 1,
        'tanggal': akhir,
      });
      final baru = await store.simpanAnggota({
        'nama': 'Budi',
        'aktif': 1,
        'tanggal': store.hariIni,
      });
      final belumTercatat = await store.simpanAnggota({
        'nama': 'Citra',
        'aktif': 1,
        'tanggal': store.hariIni,
      });
      final lamaTanpaAktivitas = await store.simpanAnggota({
        'nama': 'Dewi',
        'aktif': 0,
        'tanggal': akhir,
      });
      await store.simpanPekerjaan(
        {'nama': 'Bersih halaman', 'pemberi': 'Pak Hasan', 'nominal': 100000},
        {akhir: {hadir: Kehadiran.hadir, baru: Kehadiran.tidakHadir}},
        finalkan: true,
      );
      await store.simpanPekerjaan(
        {'nama': 'Bersih masjid', 'pemberi': 'Pak Hasan', 'nominal': 100000},
        {store.hariIni: {belumTercatat: Kehadiran.hadir}},
        finalkan: true,
      );
      final data = await muatLaporan(store, filter);
      expect(data.anggota.map((a) => a.n('id')), [
        hadir,
        baru,
        lamaTanpaAktivitas,
      ]);
      expect(data.rekapDendaAnggota(baru).sisa, 100000);
      expect(await riwayatAnggota(store, baru, filter), hasLength(1));
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PratinjauLaporan(
          store: store,
          jenis: JenisLaporan.semuaAnggota,
          filter: filter,
        ),
      ),
    );
    final unduh = find.widgetWithText(FilledButton, 'Unduh PDF');
    await tunggu(tester, () => unduh.evaluate().isNotEmpty);
    await tester.ensureVisible(unduh);
    await tester.tap(unduh);
    await tunggu(
      tester,
      () =>
          find.textContaining('PDF tersimpan di Download').evaluate().isNotEmpty,
    );
    expect(unduhan, [
      'Laporan Ali Bulan lalu.pdf',
      'Laporan Budi Bulan lalu.pdf',
      'Laporan Dewi Bulan lalu.pdf',
    ]);
  });

  testWidgets('bagi saldo lama mengisi kolom dana yang masih dapat diedit', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: FormBuku(store: store)));
    Finder kolom(String teks) => find.widgetWithText(TextFormField, teks);
    await tunggu(tester, () => kolom('Nama periode').evaluate().isNotEmpty);
    await tester.enterText(kolom('Nama periode'), 'Buku saldo lama');
    final saldo = kolom('Total untuk dibagi');
    await tester.ensureVisible(saldo);
    await tester.enterText(saldo, '103');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final tombol = find.text('Bagi sesuai persen');
    await tester.ensureVisible(tombol);
    await tester.pumpAndSettle();
    await tester.tap(tombol);
    await tester.pumpAndSettle();
    final kolomDana = kolom('Saldo lama');
    expect(kolomDana, findsNWidgets(3));
    final nilai = tester
        .widgetList<EditableText>(
          find.descendant(of: kolomDana, matching: find.byType(EditableText)),
        )
        .map((w) => w.controller.text);
    expect(nilai, ['41', '31', '31']);
    await tester.ensureVisible(kolomDana.first);
    await tester.enterText(kolomDana.first, '42');
    await tester.pumpAndSettle();
    expect(
      find.text('Saldo lama yang dicatat: ${formatRupiah(104)}'),
      findsOneWidget,
    );
  });

  testWidgets(
    'buka buku menolak saldo berbeda lalu membagi jika hanya total terisi',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      );
      navigator.currentState!.push<void>(
        MaterialPageRoute(builder: (_) => FormBuku(store: store)),
      );
      Finder kolom(String teks) => find.widgetWithText(TextFormField, teks);
      await tunggu(tester, () => kolom('Nama periode').evaluate().isNotEmpty);
      await tester.enterText(kolom('Nama periode'), 'Buku saldo lama');
      final total = kolom('Total untuk dibagi');
      final dana = kolom('Saldo lama').first;
      final simpan = find.widgetWithText(FilledButton, 'Buka buku');
      await tester.ensureVisible(total);
      await tester.enterText(total, '103');
      await tester.ensureVisible(dana);
      await tester.enterText(dana, '41');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(simpan);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Jumlah saldo per dana harus sama'),
        findsOneWidget,
      );
      expect(await tester.runAsync(store.bukuAktif), isNull);
      await tester.ensureVisible(dana);
      await tester.enterText(dana, '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(simpan);
      await tunggu(tester, () => simpan.evaluate().isEmpty);
      final saldo = await tester.runAsync(() async {
        final buku = (await store.bukuAktif())!;
        return store.saldoAwalDana(buku.n('id'));
      });
      expect(saldo, {1: 41, 2: 31, 3: 31});
    },
  );

  testWidgets('pratinjau buku pertama kosong menawarkan tambah saldo lama', (
    tester,
  ) async {
    final buku = (await tester.runAsync(() async {
      await store.bukaBuku('Buku', store.hariIni, danaBawaan, namaDanaBawaan);
      return store.bukuAktif();
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        home: HasilBuku(store: store, buku: buku),
      ),
    );
    final tambah = find.widgetWithText(TextButton, 'Tambah saldo lama');
    await tunggu(
      tester,
      () => find.text('Pratinjau tutup buku').evaluate().isNotEmpty,
    );
    await tester.scrollUntilVisible(tambah, 150);
    await tester.ensureVisible(tambah);
    await tester.pumpAndSettle();
    await tester.tap(tambah);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Tambah saldo lama'), findsOneWidget);
    expect(
      find.widgetWithText(TextFormField, 'Alasan koreksi'),
      findsOneWidget,
    );
  });

  testWidgets('riwayat koreksi saldo lama menampilkan nilai tiap dana', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final id = await store.bukaBuku(
        'Buku',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
        saldoAwalPerDana: {1: 100},
      );
      await store.koreksiSaldoAwal(
        id,
        {2: 100},
        'Dana salah',
        idSaldo: (await store.saldoAwalAktif(id))!.n('id'),
      );
    });
    await tester.pumpWidget(MaterialApp(home: Audit(store: store)));
    final catatan = find.text('Saldo lama dikoreksi');
    await tunggu(tester, () => catatan.evaluate().isNotEmpty);
    await tester.tap(catatan);
    await tester.pumpAndSettle();
    final rincian = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((widget) => widget.data)
        .toList();
    expect(find.text('Sebelum'), findsOneWidget);
    expect(find.text('Sesudah'), findsOneWidget);
    expect(
      rincian.first,
      contains('${namaDanaBawaan[1]}: Rp 100\n${namaDanaBawaan[2]}: Rp 0'),
    );
    expect(
      rincian.last,
      contains('${namaDanaBawaan[1]}: Rp 0\n${namaDanaBawaan[2]}: Rp 100'),
    );
  });

  testWidgets('tutup buku menautkan pekerjaan berjalan dengan nama lengkap', (
    tester,
  ) async {
    const nama = 'Penataan taman dan pembersihan lingkungan pemuda masjid';
    final buku = (await tester.runAsync(() async {
      final hari = store.hariIni;
      final buku = await store.bukaBuku(
        'Buku',
        hari,
        danaBawaan,
        namaDanaBawaan,
      );
      final ali = await store.simpanAnggota({
        'nama': 'Ali',
        'aktif': 1,
        'tanggal': hari,
      });
      for (final finalkan in [false, true]) {
        await store.simpanPekerjaan(
          {
            'nama': finalkan ? 'Pekerjaan selesai' : nama,
            'pemberi': 'Pak Yanto',
            'nominal': 100000,
          },
          {
            hari: {ali: Kehadiran.hadir},
          },
          finalkan: finalkan,
        );
      }
      return (await store.baca('SELECT * FROM periode_buku WHERE id=?', [
        buku,
      ])).single;
    }))!;
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: 1.3,
          child: child!,
        ),
        home: HasilBuku(store: store, buku: buku),
      ),
    );
    await tunggu(tester, () => find.text(nama).evaluate().isNotEmpty);
    expect(find.text('Buku belum bisa ditutup'), findsOneWidget);
    expect(find.text('Pekerjaan selesai'), findsNothing);
    await tester.tap(find.text(nama));
    await tunggu(
      tester,
      () => find.text('Rincian pekerjaan').evaluate().isNotEmpty,
    );
    final judul = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.byType(BagianForm), matching: find.text(nama)),
    );
    expect(judul.didExceedMaxLines, isFalse);
    expect(judul.size.height, greaterThan(30));
  });

  testWidgets('ubah dan nonaktifkan PIN meminta PIN lama di popup', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final pin = PinAplikasi();
    await tester.runAsync(() => pin.simpan('123456'));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => bukaHalaman(context, PengaturanPin(pin: pin)),
              child: const Text('Buka pengaturan PIN'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String teks) async {
      final tombol = find.text(teks);
      await tester.ensureVisible(tombol);
      await tester.tap(tombol);
      await tester.pumpAndSettle();
    }

    final dialog = find.byType(AlertDialog);
    final kode = find.descendant(of: dialog, matching: find.byType(TextField));
    Future<void> konfirmasiDengan(String pin) async {
      await tester.enterText(kode, pin);
      await tap('Konfirmasi');
    }

    await tap('Buka pengaturan PIN');
    expect(find.text('PIN saat ini'), findsNothing);
    await tap('Nonaktifkan PIN');
    expect(find.text('Masukkan PIN'), findsOneWidget);
    await konfirmasiDengan('111111');
    await tunggu(
      tester,
      () => find.text('PIN saat ini tidak cocok.').evaluate().isNotEmpty,
    );
    expect(pin.aktif, isTrue);
    await tap('Batal');
    expect(pin.aktif, isTrue);

    await tester.enterText(
      find.widgetWithText(TextField, 'PIN baru'),
      '765432',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Ulangi PIN baru'),
      '765432',
    );
    await tap('Simpan');
    expect(find.text('Masukkan PIN'), findsOneWidget);
    await konfirmasiDengan('123456');
    await tunggu(
      tester,
      () =>
          find.text('Buka pengaturan PIN').hitTestable().evaluate().isNotEmpty,
    );
    expect(await tester.runAsync(() => pin.cocok('765432')), isTrue);

    await tap('Buka pengaturan PIN');
    await tap('Nonaktifkan PIN');
    await konfirmasiDengan('765432');
    await tunggu(tester, () => !pin.aktif);
    await tester.pumpAndSettle();
    expect(find.text('Buka pengaturan PIN'), findsOneWidget);
  });

  testWidgets('audit menampilkan kategori dan komponen dana saat tutup buku', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await siapkanMutasiKas(store);
      final buku = (await store.baca('SELECT id FROM periode_buku')).single;
      await store.tutupBuku(buku.n('id'), store.hariIni);
    });
    await tester.pumpWidget(MaterialApp(home: Audit(store: store)));
    final tutup = find.text('Buku ditutup');
    await tunggu(tester, () => tutup.evaluate().isNotEmpty);
    await tester.tap(tutup);
    await tester.pumpAndSettle();
    final isi = find.byType(SelectableText);
    expect(
      tester.widget<SelectableText>(isi.last).data,
      contains(
        'Kas Pemuda\nSaldo awal: Rp 450.000\nMasuk: Rp 675.000\n'
        'Keluar: Rp 115.000\nSisa: Rp 1.010.000',
      ),
    );
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
    final sedekah = find.text('Sedekah Jumat');
    await tester.scrollUntilVisible(sedekah, 100);
    await tester.tap(sedekah);
    await tester.pumpAndSettle();
    expect(
      tester.widget<SelectableText>(isi.last).data,
      contains('Kategori: Donasi'),
    );
  });

  testWidgets('audit pindah dana memakai nama dana dari buku transaksi', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.bukaBuku(
        'Buku dengan nama dana khusus',
        store.hariIni,
        danaBawaan,
        {...namaDanaBawaan, danaKas: 'Dana perawatan'},
        saldoAwalPerDana: {danaKas: 100000},
      );
      await store.catatKas('pemindahan_dana', {
        'dari': danaKas,
        'ke': danaSosial,
        'tanggal': store.hariIni,
        'nominal': 1000,
        'alasan': 'Bantuan warga',
      });
    });
    await tester.pumpWidget(MaterialApp(home: Audit(store: store)));
    final pindah = find.text('Pindah dana');
    await tunggu(tester, () => pindah.evaluate().isNotEmpty);
    await tester.tap(pindah);
    await tester.pumpAndSettle();
    final isi = tester
        .widget<SelectableText>(find.byType(SelectableText).last)
        .data;
    expect(isi, contains('Dari dana: Dana perawatan'));
    expect(isi, isNot(contains('Dari dana: Kas Pemuda')));
  });

  testWidgets('audit pembayaran dan penghapusan menunjukkan denda yang tepat', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await siapkanMutasiKas(store);
      final denda = (await store.baca('SELECT id FROM denda')).single;
      await store.terima(
        'denda',
        denda.n('id'),
        store.hariIni,
        10000,
        hapus: 'Koreksi tagihan',
      );
    });
    await tester.pumpWidget(MaterialApp(home: Audit(store: store)));
    await tunggu(
      tester,
      () => find.text('Penghapusan piutang').evaluate().isNotEmpty,
    );
    for (final judul in ['Penghapusan piutang', 'Pembayaran denda']) {
      final baris = find.text(judul);
      await tester.scrollUntilVisible(baris, 100);
      await tester.tap(baris);
      await tester.pumpAndSettle();
      final isi = tester
          .widget<SelectableText>(find.byType(SelectableText).last)
          .data;
      expect(isi, contains('Anggota: Budi'));
      expect(isi, contains('Pekerjaan: Bersih halaman'));
      expect(isi, contains('Pemberi kerja: Pak Hasan'));
      expect(
        isi,
        contains('Hari kerja: Hari ke-1, ${tanggalTeks(store.hariIni)}'),
      );
      await tester.tap(find.text('Tutup'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('rincian audit pekerjaan menampilkan status Berjalan', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final hari = store.hariIni;
      await store.bukaBuku('Buku', hari, danaBawaan, namaDanaBawaan);
      final anggota = await store.simpanAnggota({
        'nama': 'Ali',
        'aktif': 1,
        'tanggal': hari,
      });
      final kehadiran = {
        hari: {anggota: Kehadiran.hadir},
      };
      final pekerjaan = await store.simpanPekerjaan({
        'nama': 'Kerja bakti',
        'pemberi': 'Pak Amir',
        'nominal': 200000,
      }, kehadiran);
      await store.simpanPekerjaan(
        {
          'nama': 'Kerja bakti',
          'pemberi': 'Pak Amir',
          'nominal': 300000,
          'catatan': 'Data internal: draf',
        },
        kehadiran,
        id: pekerjaan,
      );
    });
    await tester.pumpWidget(MaterialApp(home: Audit(store: store)));
    final entri = find.descendant(
      of: find.widgetWithText(ListTile, 'Diubah'),
      matching: find.text('Kerja bakti'),
    );
    await tunggu(tester, () => entri.evaluate().isNotEmpty);
    await tester.tap(entri);
    await tester.pumpAndSettle();
    final isi = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((widget) => widget.data!)
        .toList();
    expect(find.text('Sebelum'), findsOneWidget);
    expect(find.text('Sesudah'), findsOneWidget);
    expect(isi, hasLength(2));
    expect(isi.every((teks) => teks.contains('Status: Berjalan')), isTrue);
    expect(isi.every((teks) => teks.contains('Ali: Hadir')), isTrue);
    expect(isi.first, contains('Nominal: Rp 200.000'));
    expect(isi.last, contains('Nominal: Rp 300.000'));
    expect(isi.last, contains('Data internal: draf'));
    expect(
      isi.join(),
      isNot(contains(RegExp(r'periode_id|PEKERJAAN-|"status"'))),
    );
  });

  testWidgets('rincian denda batal menyimpan konteks sebelum koreksi', (
    tester,
  ) async {
    final id = (await tester.runAsync(() async {
      final hari = store.hariIni;
      final awal = tanggalIso(
        DateTime.parse(hari).subtract(const Duration(days: 1)),
      );
      await store.bukaBuku('Buku', awal, danaBawaan, namaDanaBawaan);
      Future<int> anggota(String nama) =>
          store.simpanAnggota({'nama': nama, 'aktif': 1, 'tanggal': awal});
      final ali = await anggota('Ali');
      final budi = await anggota('Budi');
      final pekerjaan = await store.simpanPekerjaan(
        {'nama': 'Macul', 'pemberi': 'Pak Amir', 'nominal': 2000000},
        {
          awal: {ali: Kehadiran.hadir, budi: Kehadiran.hadir},
          hari: {ali: Kehadiran.hadir, budi: Kehadiran.tidakHadir},
        },
        finalkan: true,
      );
      final denda = (await store.baca('SELECT id FROM denda')).single.n('id');
      await store.simpanPekerjaan(
        {'nama': 'Bersih kebun', 'pemberi': 'Pak Yanto', 'nominal': 1500000},
        {
          hari: {ali: Kehadiran.hadir, budi: Kehadiran.hadir},
        },
        id: pekerjaan,
        finalkan: true,
        alasan: 'Perbaiki data pekerjaan dan kehadiran',
      );
      return denda;
    }))!;

    await tester.pumpWidget(
      MaterialApp(
        home: DetailPiutang(store: store, jenis: 'denda', id: id),
      ),
    );
    await tunggu(
      tester,
      () => find.text('Pembayaran denda').evaluate().isNotEmpty,
    );
    expect(find.text('Macul'), findsOneWidget);
    expect(find.text('Pemberi kerja: Pak Amir'), findsOneWidget);
    expect(
      find.text('Hari ke-2, ${tanggalTeks(store.hariIni)}'),
      findsOneWidget,
    );
    expect(find.text('Kehadiran: Alpa'), findsOneWidget);
    expect(
      find.text('Rp 2.000.000 ÷ 2 hari ÷ 1 hadir = Rp 1.000.000'),
      findsOneWidget,
    );
    expect(find.text('Dibatalkan'), findsOneWidget);
    expect(find.text('Kehadiran: Hadir'), findsNothing);
  });

  testWidgets('rincian draf menambah dan mengedit kehadiran per hari', (
    tester,
  ) async {
    final (buku, id, ali, budi) = (await tester.runAsync(() async {
      final pertama = tanggalIso(
        DateTime.parse(store.hariIni).subtract(const Duration(days: 2)),
      );
      final kedua = tanggalIso(
        DateTime.parse(store.hariIni).subtract(const Duration(days: 1)),
      );
      final buku = await store.bukaBuku(
        'Buku',
        pertama,
        danaBawaan,
        namaDanaBawaan,
      );
      Future<int> anggota(String nama) =>
          store.simpanAnggota({'nama': nama, 'aktif': 1, 'tanggal': pertama});
      final ali = await anggota('Ali');
      final budi = await store.simpanAnggota({
        'nama': 'Budi',
        'aktif': 1,
        'tanggal': pertama,
        'no_hp': '08123456',
      });
      final id = await store.simpanPekerjaan(
        {'nama': 'Kerja bakti', 'pemberi': 'Pak Hasan', 'nominal': 900000},
        {
          pertama: {ali: Kehadiran.hadir, budi: Kehadiran.hadir},
          kedua: {ali: Kehadiran.izin, budi: Kehadiran.hadir},
        },
      );
      return (
        (await store.baca('SELECT * FROM periode_buku WHERE id=?', [
          buku,
        ])).single,
        id,
        ali,
        budi,
      );
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DaftarPekerjaan(store: store, buku: [buku]),
        ),
      ),
    );
    final nama = find.text('Kerja bakti');
    await tunggu(tester, () => nama.evaluate().isNotEmpty);
    expect(find.textContaining('Pemberi kerja: Pak Hasan'), findsOneWidget);
    expect(find.text('Berjalan'), findsOneWidget);
    expect(find.text('Draf'), findsNothing);
    await tester.tap(nama);
    final tambah = find.text('Tambah hari kerja');
    await tunggu(tester, () => tambah.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Pemberi kerja: Pak Hasan'), findsOneWidget);
    expect(find.text('Berjalan'), findsOneWidget);
    expect(find.text('Draf'), findsNothing);
    expect(
      find.text(
        'Tambah hari kerja selama pekerjaan masih berjalan. Ketuk Tandai selesai bila sudah rampung.',
      ),
      findsOneWidget,
    );
    expect(find.text('Rp 450.000 per orang'), findsOneWidget);
    await tester.tap(tambah);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tunggu(tester, () => find.text('Budi').evaluate().isNotEmpty);
    await cekPencarianPeserta(tester, 'Cari anggota', ali, budi);
    final barisBudi = find.ancestor(
      of: find.text('Budi'),
      matching: find.byType(ListTile),
    );
    Finder statusBudi(String status) =>
        find.descendant(of: barisBudi, matching: find.text(status));
    expect(statusBudi('Hadir'), findsOneWidget);
    await tester.ensureVisible(find.text('Budi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Budi'));
    await tester.pump();
    expect(statusBudi('Alpa'), findsOneWidget);
    await tester.tap(find.text('Simpan kehadiran'));
    final gulirRincian = find.descendant(
      of: find.byType(DetailPekerjaan),
      matching: find.byType(Scrollable),
    );
    await tunggu(
      tester,
      () =>
          tambah.hitTestable().evaluate().isNotEmpty &&
          find.text('3 hari kerja').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    await tunggu(tester, () => gulirRincian.evaluate().length == 1);
    final hariTiga = find.text('Hari 3');
    await tester.scrollUntilVisible(hariTiga, 120, scrollable: gulirRincian);
    expect(find.text('Rp 450.000 per orang'), findsNothing);
    expect(find.text('Rp 300.000 per orang'), findsNWidgets(2));
    final kartu = find.ancestor(of: hariTiga, matching: find.byType(Card));
    final edit = find.descendant(of: kartu, matching: find.text('Edit'));
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tunggu(tester, () => find.text('Budi').evaluate().isNotEmpty);
    expect(statusBudi('Alpa'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    final kembali = find.byType(BackButton).hitTestable();
    await tunggu(tester, () => kembali.evaluate().length == 1);
    await tester.tap(kembali);
    await tester.pump(const Duration(milliseconds: 400));
    await tunggu(
      tester,
      () => find.text('Simpan kehadiran').evaluate().isEmpty,
    );
    expect(
      (await tester.runAsync(() => store.baca('SELECT id FROM denda')))!,
      isEmpty,
    );
    final selesai = find.text('Tandai selesai');
    await tester.scrollUntilVisible(selesai, -120, scrollable: gulirRincian);
    await tester.tap(selesai.hitTestable());
    await tester.pumpAndSettle();
    final konfirmasiSelesai = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Tandai selesai'),
    );
    await tester.tap(konfirmasiSelesai);
    await tester.pumpAndSettle();
    await tunggu(tester, () => selesai.evaluate().isEmpty);
    await tester.scrollUntilVisible(
      find.text('Penerimaan upah'),
      -120,
      scrollable: gulirRincian,
    );
    expect(find.text('Edit'), findsNothing);
    final denda = (await tester.runAsync(
      () => store.baca(
        'SELECT * FROM denda WHERE pekerjaan_id=? ORDER BY tanggal',
        [id],
      ),
    ))!;
    expect(denda.map((r) => r.n('nominal')), [300000, 300000]);
    expect(denda.last.s('tanggal'), store.hariIni);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final finalkan in [false, true]) {
    testWidgets(
      'form menyimpan perubahan pekerjaan ${finalkan ? 'final' : 'draf'}',
      (tester) async {
        final (buku, pekerjaan, ali, budi) = (await tester.runAsync(() async {
          final hari = store.hariIni;
          await store.bukaBuku('Buku', hari, danaBawaan, namaDanaBawaan);
          Future<int> anggota(String nama) =>
              store.simpanAnggota({'nama': nama, 'aktif': 1, 'tanggal': hari});
          final ali = await anggota('Ali');
          final budi = await store.simpanAnggota({
            'nama': 'Budi',
            'aktif': 1,
            'tanggal': hari,
            'no_hp': '08123456',
          });
          final id = await store.simpanPekerjaan(
            {'nama': 'Kerja bakti', 'pemberi': 'Pak Hasan', 'nominal': 900000},
            {
              hari: {ali: Kehadiran.hadir, budi: Kehadiran.tidakHadir},
            },
            finalkan: finalkan,
          );
          return (
            (await store.bukuAktif())!,
            (await store.baca('SELECT * FROM pekerjaan WHERE id=?', [
              id,
            ])).single,
            ali,
            budi,
          );
        }))!;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => bukaHalaman(
                    context,
                    FormPekerjaan(store: store, buku: buku, awal: pekerjaan),
                  ),
                  child: const Text('Buka formulir'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Buka formulir'));
        final simpan = find.text(
          finalkan ? 'Simpan koreksi' : 'Simpan perubahan',
        );
        await tunggu(tester, () => simpan.evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.first, 'Bersih masjid');
        await tester.enterText(fields.at(1), 'Pak Amir');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        if (!finalkan) {
          await cekPencarianPeserta(tester, 'Cari peserta', ali, budi);
        }
        final sakit = find.widgetWithText(ChoiceChip, 'Sakit').last;
        await tester.ensureVisible(sakit);
        await tester.pumpAndSettle();
        await tester.tap(sakit);
        await tester.pumpAndSettle();
        if (finalkan) {
          await tester.tap(simpan);
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byType(SnackBar),
              matching: find.text('Alasan koreksi wajib diisi.'),
            ),
            findsOneWidget,
          );
          final alasan = find.widgetWithText(TextFormField, 'Alasan koreksi');
          expect(alasan.hitTestable(), findsOneWidget);
          await tester.enterText(alasan, 'Koreksi kehadiran');
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
        }
        await tester.tap(simpan);
        if (finalkan) {
          await tester.pumpAndSettle();
          await tester.tap(find.text('Terapkan koreksi'));
        }
        await tunggu(
          tester,
          () => find.text('Buka formulir').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        final hasil = (await tester.runAsync(
          () async => (
            (await store.baca(
              'SELECT nama,pemberi,status FROM pekerjaan',
            )).single,
            (await store.baca(
              'SELECT hadir FROM peserta_pekerjaan ORDER BY anggota_id',
            )).last,
          ),
        ))!;
        expect(hasil.$1, {
          'nama': 'Bersih masjid',
          'pemberi': 'Pak Amir',
          'status': finalkan ? 'final' : 'draf',
        });
        expect(hasil.$2.s('hadir'), 'sakit');
      },
    );
  }

  testWidgets('hari tanpa anggota hadir mencegah pekerjaan diselesaikan', (
    tester,
  ) async {
    final (buku, id) = (await tester.runAsync(() async {
      final idBuku = await store.bukaBuku(
        'Buku',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
      );
      final id = await store.simpanPekerjaan(
        {'nama': 'Macul', 'nominal': 3000000},
        {store.hariIni: {}},
      );
      return (
        (await store.baca('SELECT * FROM periode_buku WHERE id=?', [
          idBuku,
        ])).single,
        id,
      );
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        home: DetailPekerjaan(store: store, buku: buku, id: id),
      ),
    );
    final selesai = find.widgetWithText(FilledButton, 'Tandai selesai');
    await tunggu(tester, () => selesai.evaluate().isNotEmpty);
    expect(
      find.textContaining('Hari 1 belum memiliki anggota Hadir'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(selesai).onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('tambah hari tetap membuka kalender jika buku dibuka hari ini', (
    tester,
  ) async {
    final (buku, id) = (await tester.runAsync(() async {
      final idBuku = await store.bukaBuku(
        'Buku',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
      );
      final id = await store.simpanPekerjaan(
        {'nama': 'Draf', 'nominal': 400000},
        {store.hariIni: {}},
      );
      return (
        (await store.baca('SELECT * FROM periode_buku WHERE id=?', [
          idBuku,
        ])).single,
        id,
      );
    }))!;
    final tambah = find.text('Tambah hari kerja');
    for (final (i, layar) in [
      DetailPekerjaan(store: store, buku: buku, id: id),
      FormPekerjaan(store: store, buku: buku),
    ].indexed) {
      await tester.pumpWidget(MaterialApp(key: ValueKey(i), home: layar));
      await tunggu(tester, () => tambah.evaluate().isNotEmpty);
      if (layar is FormPekerjaan) {
        expect(find.text('Simpan (berjalan)'), findsOneWidget);
        expect(find.text('Simpan & tandai selesai'), findsOneWidget);
      }
      await tester.ensureVisible(tambah);
      await tester.pumpAndSettle();
      await tester.tap(tambah);
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tanggal sudah digunakan'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('kolom manual mengapitalkan huruf pertama dari teks tempelan', (
    tester,
  ) async {
    var nilai = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: kolom('Nama pekerjaan', '', (v) => nilai = v)),
      ),
    );
    await tester.enterText(find.byType(TextFormField), '  3. kerja bakti');
    expect(nilai, '  3. Kerja bakti');
  });

  testWidgets('foto profil bisa digeser dan dizum sebelum disimpan', (
    tester,
  ) async {
    final sumber = img.Image(width: 480, height: 160, numChannels: 4);
    img.fillRect(
      sumber,
      x1: 0,
      y1: 75,
      x2: 159,
      y2: 159,
      color: img.ColorRgba8(255, 0, 0, 255),
    );
    img.fillRect(
      sumber,
      x1: 160,
      y1: 75,
      x2: 479,
      y2: 159,
      color: img.ColorRgba8(0, 0, 255, 255),
    );
    final foto = img.encodePng(sumber);
    Uint8List? hasil;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              hasil = await Navigator.of(context).push<Uint8List>(
                MaterialPageRoute(builder: (_) => PangkasFoto(foto: foto)),
              );
            },
            child: const Text('Pilih gambar'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pilih gambar'));
    final bingkai = find.byType(InteractiveViewer);
    await tunggu(tester, () => bingkai.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    final transformasi = tester
        .widget<InteractiveViewer>(bingkai)
        .transformationController!;
    final titik = tester.getCenter(bingkai);
    final semula = transformasi.value.getTranslation().x;
    await tester.timedDrag(
      bingkai,
      const Offset(300, 0),
      const Duration(milliseconds: 500),
    );
    await tester.pumpAndSettle();
    expect(transformasi.value.getTranslation().x, greaterThan(semula));
    final kiri = await tester.startGesture(titik - const Offset(35, 0));
    final kanan = await tester.startGesture(titik + const Offset(35, 0));
    await kiri.moveBy(const Offset(-45, 0));
    await kanan.moveBy(const Offset(45, 0));
    await kiri.up();
    await kanan.up();
    await tester.pumpAndSettle();
    expect(transformasi.value.getMaxScaleOnAxis(), greaterThan(1));
    await tester.tap(find.text('Gunakan foto ini'));
    await tunggu(tester, () => hasil != null);
    final gambar = img.decodePng(hasil!)!;
    expect((gambar.width, gambar.height), (512, 512));
    expect(gambar.getPixel(256, 350).r, greaterThan(240));
    expect(gambar.getPixel(256, 20).a, 0);
  });

  testWidgets('Kas mencatat pinjaman, membuka piutang, dan menerima cicilan', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final buku = (await tester.runAsync(() async {
      await store.bukaBuku(
        'Buku kas',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
        saldoAwalPerDana: {danaKas: 500000},
      );
      await store.simpanAnggota({
        'nama': 'Ahmad',
        'tanggal': store.hariIni,
        'aktif': 1,
      });
      await store.simpanAnggota({
        'nama': 'Ahmad',
        'tanggal': store.hariIni,
        'aktif': 1,
      });
      return store.bukuAktif();
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        home: Kas(store: store, buku: [buku]),
      ),
    );
    await tester.tap(find.text('Pinjaman diberikan'));
    await tester.pump();
    await tester.tap(find.byTooltip('Tambah pinjaman'));
    await tunggu(tester, () => find.text('Sumber dana').evaluate().isNotEmpty);
    final namaBebas = find.widgetWithText(TextFormField, 'Nama peminjam');
    final nominalPinjaman = find.widgetWithText(TextFormField, 'Nominal');
    await tester.enterText(namaBebas, 'Rina');
    await tester.enterText(nominalPinjaman, '200000');
    Future<void> pilihPeminjam(String opsi) async {
      await tester.tap(find.byType(DropdownButtonFormField<int>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(opsi).last);
      await tester.pumpAndSettle();
    }

    String isiKolom(Finder kolom) => tester
        .widget<EditableText>(
          find.descendant(of: kolom, matching: find.byType(EditableText)),
        )
        .controller
        .text;

    await pilihPeminjam('Anggota #1 · Ahmad');
    expect(isiKolom(nominalPinjaman), '200.000');
    await pilihPeminjam('Ketik nama peminjam');
    expect(isiKolom(namaBebas), 'Rina');
    expect(isiKolom(nominalPinjaman), '200.000');
    await tester.tap(find.byType(DropdownButtonFormField<int>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anggota #2 · Ahmad').last);
    await tester.pumpAndSettle();
    expect(find.text('Nama peminjam'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nominal'),
      '200000',
    );
    await tester.tap(find.byType(DropdownButtonFormField<int>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kas Pemuda').last);
    await tester.pumpAndSettle();
    final simpan = find.widgetWithText(FilledButton, 'Simpan');
    await tester.ensureVisible(simpan);
    await tester.tap(simpan);
    await tunggu(
      tester,
      () => find.text('Belum dibayar').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Belum masuk'));
    final kategori = find.text('Pinjaman belum kembali');
    await tunggu(tester, () => kategori.evaluate().isNotEmpty);
    await tester.tap(kategori);
    await tunggu(
      tester,
      () => find.text('Total belum masuk kas').evaluate().isNotEmpty,
    );
    await tester.tap(find.widgetWithText(ListTile, 'Ahmad'));
    await tunggu(
      tester,
      () => find.text('Catat cicilan').evaluate().isNotEmpty,
    );
    expect(find.text('Anggota #2'), findsOneWidget);
    await tester.tap(find.text('Catat cicilan'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nominal'),
      '75000',
    );
    await tester.tap(simpan);
    await tunggu(tester, () => find.text('Dicicil').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Rp 125.000'), findsOneWidget);
    await tester.tap(find.text('Catat cicilan'));
    await tester.pumpAndSettle();
    await tester.tap(simpan);
    await tunggu(tester, () => find.text('Lunas').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Catat cicilan'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: Scaffold(
          body: RiwayatKas(store: store, buku: buku),
        ),
      ),
    );
    await tunggu(
      tester,
      () => find.text('Saldo kas akhir').evaluate().isNotEmpty,
    );
    await tester.scrollUntilVisible(find.text('Pinjaman diberikan'), 100);
    await tester.tap(find.text('Pengembalian pinjaman').first);
    await tunggu(
      tester,
      () => find.text('Lihat pinjaman terkait').evaluate().isNotEmpty,
    );
    expect(find.text('Batalkan transaksi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Beranda menampilkan profil tersimpan tanpa overflow', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.binding.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(
      tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
    );
    const nama = 'Persatuan Pemuda Masjid untuk Kegiatan Sosial dan Lingkungan';
    const nominal = 12345678900;
    await tester.runAsync(() async {
      await store.simpanOrganisasi(nama, '', null);
      await store.bukaBuku(
        'Buku kas pemuda',
        store.hariIni,
        danaBawaan,
        namaDanaBawaan,
      );
      await store.catatKas('pemasukan_lain', {
        'nama': 'Donasi latihan',
        'jenis': 'Donasi',
        'nominal': nominal,
        'tanggal': store.hariIni,
      });
    });
    await tester.pumpWidget(PemudaMasjidApp(store: store));
    await tunggu(tester, () => find.text(nama).evaluate().isNotEmpty);
    expect(
      tester.widget<Text>(find.text(nama)).overflow,
      TextOverflow.ellipsis,
    );
    expect(tester.widget<Text>(find.text(nama)).maxLines, 2);
    expect(find.text('Buku kas pemuda'), findsOneWidget);
    Rect kartuRingkasan(String label) => tester.getRect(
      find.ancestor(of: find.text(label), matching: find.byType(Card)).first,
    );
    final pemasukan = kartuRingkasan('Pemasukan tercatat');
    final kas = kartuRingkasan('Uang kas nyata');
    final upah = kartuRingkasan('Piutang pemberi kerja');
    final denda = kartuRingkasan('Denda anggota');
    expect(pemasukan.top, kas.top);
    expect(pemasukan.size, kas.size);
    expect(pemasukan.right, lessThan(kas.left));
    expect(upah.top, denda.top);
    expect(upah.size, denda.size);
    expect(upah.left, pemasukan.left);
    expect(upah.top, greaterThan(pemasukan.bottom));
    final angka = find.descendant(
      of: find
          .ancestor(
            of: find.text('Pemasukan tercatat'),
            matching: find.byType(Card),
          )
          .first,
      matching: find.text(formatRupiah(nominal)),
    );
    final batasAngka = tester.getRect(angka);
    expect(batasAngka.left, greaterThan(pemasukan.left));
    expect(batasAngka.right, lessThan(pemasukan.right));
    final avatar = find.descendant(
      of: find.byType(FotoOrganisasi),
      matching: find.byType(Image),
    );
    expect(tester.widget<Image>(avatar).image, isA<AssetImage>());
    final foto = await tester.runAsync(() async {
      final data = await rootBundle.load('assets/kaskita.png');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      await store.simpanOrganisasi(nama, '', bytes);
      return bytes;
    });
    await tunggu(tester, () {
      final gambar = tester.widgetList<Image>(avatar).firstOrNull?.image;
      return gambar is MemoryImage;
    });
    expect((tester.widget<Image>(avatar).image as MemoryImage).bytes, foto);
    expect(tester.takeException(), isNull);
  });

  testWidgets('kartu foto profil hanya menawarkan ganti dan hapus', (
    tester,
  ) async {
    final foto = (await rootBundle.load(
      'assets/kaskita.png',
    )).buffer.asUint8List();
    await tester.pumpWidget(
      MaterialApp(
        home: FormOrganisasi(store: store, awal: {'nilai': '{}', 'foto': foto}),
      ),
    );
    expect(find.text('Ganti foto'), findsOneWidget);
    expect(find.text('Hapus foto'), findsOneWidget);
    expect(find.text('Sesuaikan foto'), findsNothing);

    await tester.tap(find.text('Hapus foto'));
    await tester.pumpAndSettle();
    expect(find.text('Pilih foto'), findsOneWidget);
    expect(find.text('Hapus foto'), findsNothing);
  });

  testWidgets('riwayat kas membuka rincian tepat untuk setiap jenis transaksi', (
    tester,
  ) async {
    await tester.runAsync(() => siapkanMutasiKas(store));
    await tester.pumpWidget(PemudaMasjidApp(store: store));
    final kas = find.text('Uang kas nyata');
    await tunggu(tester, () => kas.evaluate().isNotEmpty);
    await tester.tap(kas);
    await tunggu(
      tester,
      () => find.text('Saldo kas akhir').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    for (final (jenis, nominal, rincian) in [
      ('Pemasukan lain', 250000, 'Donasi'),
      ('Penerimaan upah', 200000, 'Pak Hasan'),
      ('Penerimaan upah', 300000, 'Pak Hasan'),
      ('Pembayaran denda', 50000, 'Budi'),
      ('Pengeluaran', 85000, 'Perlengkapan'),
      ('Pindah dana', 30000, 'Tambahan bantuan warga'),
      ('Saldo lama', 550000, 'Saldo lama per dana'),
    ]) {
      final entri = find.ancestor(
        of: find.text(
          jenis == 'Pindah dana'
              ? formatRupiah(nominal)
              : '${jenis == 'Pengeluaran' ? '−' : '+'}${formatRupiah(nominal)}',
        ),
        matching: find.byType(KartuBaris),
      );
      await tester.scrollUntilVisible(
        entri,
        160,
        scrollable: find.descendant(
          of: find.byType(RiwayatKas),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(entri);
      await tester.pumpAndSettle();
      await tester.tap(entri);
      await tunggu(tester, () => find.text(rincian).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, jenis), findsOneWidget);
      expect(find.text(formatRupiah(nominal)), findsWidgets);
      expect(find.text('Rincian transaksi'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^[A-Z_]+-\d+$')), findsNothing);
      if (jenis == 'Saldo lama') {
        await tester.scrollUntilVisible(
          find.text('Cocokkan catatan kas lama'),
          120,
        );
        expect(find.text(formatRupiah(450000)), findsOneWidget);
        expect(find.text(formatRupiah(400000)), findsOneWidget);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 2000));
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'rincian transaksi batal menampilkan alasan, bukan tombol batal',
    (tester) async {
      final id = (await tester.runAsync(() async {
        await siapkanMutasiKas(store);
        final id = (await store.baca(
          'SELECT id FROM pemasukan_lain',
        )).single.n('id');
        await store.batalkan('pemasukan_lain', id, 'Pencatatan ganda');
        return id;
      }))!;
      await tester.pumpWidget(
        MaterialApp(
          home: DetailArus(store: store, tabel: 'pemasukan_lain', id: id),
        ),
      );
      await tunggu(tester, () => find.text('Dibatalkan').evaluate().isNotEmpty);
      expect(find.text('Pencatatan ganda'), findsOneWidget);
      expect(find.text('Batalkan transaksi'), findsNothing);
    },
  );

  testWidgets('Beranda membuka piutang menurut jenis dan riwayat dana buku', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => '/unused-backup');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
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
    expect(find.text('Simpan cadangan di luar HP'), findsNothing);
    await tester.tap(find.byTooltip('Pengaturan'));
    await tunggu(tester, () => find.text('Cadangan').evaluate().isNotEmpty);
    await tester.ensureVisible(find.text('Cadangan'));
    await tester.tap(find.text('Cadangan'));
    await tunggu(
      tester,
      () =>
          find.text('Belum ada ekspor cadangan tercatat').evaluate().isNotEmpty,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final kas = find.text('Uang kas nyata');
    await tester.ensureVisible(kas);
    await tester.tap(kas);
    await tunggu(
      tester,
      () => find.text('Saldo kas awal').evaluate().isNotEmpty,
    );
    expect(find.text('Saldo kas akhir'), findsOneWidget);
    expect(find.text('Belum ada mutasi kas.'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    for (final (label, nama, lain) in [
      ('Piutang pemberi kerja', 'Pak Hasan', 'Budi'),
      ('Denda anggota', 'Budi', 'Pak Hasan'),
    ]) {
      final kartu = find.text(label);
      await tester.ensureVisible(kartu);
      await tester.tap(kartu);
      await tunggu(tester, () => find.text(nama).evaluate().isNotEmpty);
      expect(find.text(lain), findsNothing);
      if (label == 'Denda anggota') {
        final hari = find.textContaining('Hari ke-1,');
        expect(hari, findsOneWidget);
        expect(find.text('Pemberi kerja: Pak Hasan'), findsOneWidget);
        expect(find.text('Kehadiran: Alpa'), findsOneWidget);
        expect(
          find.text('Rp 2.000.000 ÷ 1 hari ÷ 1 hadir = Rp 2.000.000'),
          findsOneWidget,
        );
        await tester.tap(hari);
        await tunggu(
          tester,
          () => find.text('Pembayaran denda').evaluate().isNotEmpty,
        );
        await tunggu(tester, () => hari.evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        final lihat = find.text('Lihat denda anggota');
        await tester.ensureVisible(lihat);
        await tester.tap(lihat);
        final tagih = find.text('Tagih denda');
        await tunggu(tester, () => tagih.evaluate().isNotEmpty);
        expect(find.textContaining('Bergabung'), findsNothing);
        expect(tester.widget<TabBar>(find.byType(TabBar)).isScrollable, isTrue);
        await tester.ensureVisible(tagih);
        await tester.pumpAndSettle();
        await tester.tap(tagih);
        await tester.pumpAndSettle();
        final pesan = tester
            .widget<SelectableText>(
              find.descendant(
                of: find.byType(AlertDialog),
                matching: find.byType(SelectableText),
              ),
            )
            .data!;
        expect(pesan, contains('Bersih halaman — Pemberi kerja: Pak Hasan'));
        expect(pesan, contains('Total yang harus dibayar: Rp 2.000.000'));
        expect(find.text('Bagikan pesan'), findsOneWidget);
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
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
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Transaksi terakhir'), 200);
    expect(find.text('Alokasi pemasukan per dana'), findsOneWidget);
    expect(find.text('Pemasukan dan pengeluaran bulanan'), findsNothing);
  });

  testWidgets('saldo awal kas mencakup penerimaan sebelum tanggal buka', (
    tester,
  ) async {
    const tutup = '2024-10-10';
    const jeda = '2024-10-11';
    const buka = '2024-10-12';
    final buku = (await tester.runAsync(() async {
      final pertama = await store.bukaBuku(
        'Buku lama',
        tutup,
        danaBawaan,
        namaDanaBawaan,
      );
      final anggota = await store.simpanAnggota({
        'nama': 'Ahmad',
        'aktif': 1,
        'tanggal': tutup,
      });
      final upah = await store.simpanPekerjaan(
        {'nama': 'Bersih halaman', 'pemberi': 'Pak Hasan', 'nominal': 2000000},
        {
          tutup: {anggota: Kehadiran.hadir},
        },
        finalkan: true,
      );
      await store.terima('upah', upah, tutup, 200000);
      await store.tutupBuku(pertama, tutup);
      final penerimaan = await store.terima('upah', upah, jeda, 300000);
      final kedua = await store.bukaBuku(
        'Buku baru',
        buka,
        danaBawaan,
        namaDanaBawaan,
      );
      final pindah = (await store.baca(
        'SELECT periode_id,tanggal FROM penerimaan_upah WHERE id=?',
        [penerimaan],
      )).single;
      expect(pindah, {'periode_id': kedua, 'tanggal': jeda});
      await store.terima('upah', upah, buka, 125000);
      await store.catatKas('pemasukan_lain', {
        'nama': 'Donasi',
        'jenis': 'Donasi',
        'tanggal': '2024-10-13',
        'nominal': 25000,
      });
      return store.bukuAktif();
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RiwayatKas(store: store, buku: buku),
        ),
      ),
    );
    await tunggu(
      tester,
      () => find.text('Saldo kas awal').evaluate().isNotEmpty,
    );
    final awal = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Saldo kas awal'),
    );
    final akhir = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Saldo kas akhir'),
    );
    expect((awal.trailing! as Text).data, 'Rp 500.000');
    expect((akhir.trailing! as Text).data, 'Rp 650.000');
    final laporan = (await tester.runAsync(
      () => muatLaporan(store, (
        buku: buku,
        dari: buka,
        sampai: '2024-10-13',
        label: 'Buku baru',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      )),
    ))!;
    expect(formatRupiah(laporan.kasAwal), (awal.trailing! as Text).data);
    expect(laporan.penerimaanLama, 125000);
    expect(
      laporan.kasAwal +
          laporan.sudahDiterima +
          laporan.penerimaanLama -
          laporan.ringkas.pengeluaran,
      laporan.ringkas.kas,
    );
    expect(find.textContaining('Saldo: Rp 625.000'), findsOneWidget);
    expect(find.textContaining('Saldo: Rp 650.000'), findsOneWidget);
    expect(find.textContaining('Saldo: Rp 500.000'), findsNothing);
    await tester.tap(find.text('Penerimaan sebelum buka buku'));
    await tester.pumpAndSettle();
    expect(find.textContaining('11 Oktober 2024'), findsOneWidget);
    expect(find.text('+Rp 300.000'), findsOneWidget);
    expect(find.textContaining('Saldo: Rp 500.000'), findsNothing);
  });

  testWidgets('kartu beraksen tidak menumpuk pada 360 dp dan teks 130%', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    const judul = 'Piutang pemberi kerja';
    const rincian = 'Pemeliharaan halaman Masjid Al-Ikhlas';
    const jumlah = 'Rp 12.345.678.900';
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: temaPemuda(brightness: brightness),
          home: Scaffold(
            body: ListView(
              children: const [
                KartuBaris(
                  aksen: WarnaKartu.upah,
                  title: Text(judul),
                  subtitle: Text(rincian),
                  trailing: Text(jumlah),
                ),
                KartuBaris(
                  aksen: WarnaKartu.denda,
                  title: Text('Denda anggota'),
                ),
              ],
            ),
          ),
        ),
      );
      final kartu = find.byType(Card);
      Rect batasKartu(Finder kartu) => tester.getRect(
        find.descendant(of: kartu, matching: find.byType(Material)).first,
      );
      final rect = batasKartu(kartu.first);
      final title = tester.getRect(find.text(judul));
      final subtitle = tester.getRect(find.text(rincian));
      final nominal = tester.getRect(find.text(jumlah));
      expect(title.bottom, lessThanOrEqualTo(subtitle.top));
      expect(subtitle.bottom, lessThan(nominal.top));
      expect(rect.contains(nominal.bottomRight), isTrue);
      expect(batasKartu(kartu.last).top - rect.bottom, 8);
      expect(find.byIcon(WarnaKartu.upah.ikon), findsOneWidget);
      expect(find.byIcon(WarnaKartu.denda.ikon), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Kartu piutang membedakan nilai awal, pembayaran dan sisa', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await siapkanMutasiKas(store);
      final denda = (await store.piutang()).singleWhere(
        (r) => r.s('jenis') == 'denda',
      );
      await store.terima(
        'denda',
        denda.n('sumber_id'),
        store.hariIni,
        100000,
        hapus: 'Keringanan',
      );
      final pinjaman = await store.catatPinjaman(
        periode: (await store.bukuAktif())!.n('id'),
        nama: 'Pak Yusuf',
        dana: danaKas,
        tanggal: store.hariIni,
        nominal: 200000,
        catatan: '',
      );
      await store.cicilPinjaman(pinjaman, store.hariIni, 75000);
    });
    for (final (jenis, pihak, total, dibayar, dihapus, sisa) in [
      (
        'denda',
        'Budi',
        'Total denda: Rp 1.000.000',
        'Rp 50.000',
        true,
        'Rp 850.000',
      ),
      (
        'upah',
        'Pak Hasan',
        'Total upah: Rp 1.000.000',
        'Rp 500.000',
        false,
        'Rp 500.000',
      ),
      (
        'pinjaman',
        'Pak Yusuf',
        'Total pinjaman: Rp 200.000',
        'Rp 75.000',
        false,
        'Rp 125.000',
      ),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DaftarPiutang(
              key: ValueKey(jenis),
              store: store,
              jenis: jenis,
            ),
          ),
        ),
      );
      await tunggu(tester, () => find.text(pihak).evaluate().isNotEmpty);
      final kartu = find.widgetWithText(ListTile, pihak);
      Finder rincian(String isi) =>
          find.descendant(of: kartu, matching: find.text(isi));
      expect(rincian(total), findsOneWidget);
      expect(rincian('Sudah dibayar: $dibayar'), findsOneWidget);
      expect(
        rincian('Dihapus dari tagihan: Rp 100.000'),
        dihapus ? findsOneWidget : findsNothing,
      );
      expect(rincian('Sisa: $sisa'), findsOneWidget);
    }
  });

  testWidgets('Pencarian anggota tetap terlihat saat keyboard terbuka', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    await tester.runAsync(() => siapkanMutasiKas(store));
    await tester.pumpWidget(PemudaMasjidApp(store: store));
    final tabAnggota = find.widgetWithText(NavigationDestination, 'Anggota');
    await tunggu(tester, () => tabAnggota.evaluate().isNotEmpty);
    await tester.tap(tabAnggota);
    final hasil = find.descendant(
      of: find.byType(KartuBaris),
      matching: find.text('Budi'),
    );
    await tunggu(tester, () => hasil.evaluate().isNotEmpty);
    final tombol = find.byTooltip('Tambah anggota');
    expect(tombol, findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Cari anggota'),
      'Budi',
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 310);
    await tester.pumpAndSettle();
    expect(hasil.hitTestable(), findsOneWidget);
    expect(
      tester.getBottomRight(hasil).dy,
      lessThanOrEqualTo(tester.getBottomRight(find.byType(ListView)).dy),
    );
    expect(find.text('Ahmad'), findsNothing);
    expect(find.text('Status anggota'), findsNothing);
    expect(tombol, findsNothing);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('Status anggota'), findsOneWidget);
    expect(tombol, findsOneWidget);
  });

  testWidgets('Daftar pemasukan tidak berada di belakang tombol tambah', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    final buku = await tester.runAsync(() async {
      await siapkanMutasiKas(store);
      return (await store.bukuAktif())!;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Kas(store: store, buku: [buku!], bagianAwal: 'pemasukan_lain'),
      ),
    );
    final daftar = find.byType(ListView);
    await tunggu(tester, () => daftar.evaluate().isNotEmpty);
    final batas = tester.getRect(daftar);
    final tombol = tester.getRect(find.byType(FloatingActionButton));
    expect(batas.bottom, lessThanOrEqualTo(tombol.top));
    final terakhir = find.byWidget(tester.widget(find.byType(KartuBaris).last));
    await Scrollable.ensureVisible(tester.element(terakhir), alignment: 1);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(terakhir).bottom,
      lessThanOrEqualTo(batas.bottom),
    );
  });

  testWidgets('Kas menggabungkan dan menyaring tiga jenis pemasukan', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final buku = await tester.runAsync(() async {
      await siapkanMutasiKas(store);
      final lain = (await store.baca('SELECT id FROM pemasukan_lain')).single;
      await store.batalkan('pemasukan_lain', lain.n('id'), 'Duplikat catatan');
      return (await store.bukuAktif())!;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Kas(store: store, buku: [buku!], bagianAwal: 'pemasukan_lain'),
      ),
    );
    final upah = find.text('Upah macul');
    final denda = find.text('Pembayaran denda');
    final lain = find.text('Pemasukan lain');
    await tunggu(tester, () => lain.evaluate().isNotEmpty);
    expect(upah, findsNWidgets(2));
    expect(denda, findsOneWidget);
    expect(find.text('Pak Hasan'), findsNWidgets(2));
    expect(find.text('Budi'), findsOneWidget);
    expect(find.text('Dibatalkan'), findsOneWidget);
    expect(tester.getTopLeft(lain).dy, lessThan(tester.getTopLeft(denda).dy));
    expect(
      tester.getTopLeft(denda).dy,
      lessThan(tester.getTopLeft(upah.first).dy),
    );
    for (final (filter, tampil, tersembunyi, jumlah, detail) in [
      ('Upah', upah, denda, 2, 'Penerimaan upah'),
      ('Denda', denda, lain, 1, 'Pembayaran denda'),
      ('Lainnya', lain, upah, 1, 'Pemasukan lain'),
    ]) {
      await tester.tap(find.widgetWithText(ChoiceChip, filter));
      await tunggu(
        tester,
        () =>
            tampil.evaluate().length == jumlah &&
            tersembunyi.evaluate().isEmpty,
      );
      expect(tampil, findsNWidgets(jumlah));
      expect(tersembunyi, findsNothing);
      await tester.tap(tampil.first);
      await tunggu(tester, () => find.byType(DetailArus).evaluate().isNotEmpty);
      expect(find.widgetWithText(AppBar, detail), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    expect(find.byTooltip('Tambah pemasukan lain'), findsOneWidget);
  });

  testWidgets(
    'Kas menampilkan penerimaan di antara buku hanya di buku terbaru',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 1200);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final buku = await tester.runAsync(() async {
        final tanggal = store.hariIni;
        final lama = await store.bukaBuku(
          'Buku lama',
          tanggal,
          danaBawaan,
          namaDanaBawaan,
        );
        await store.tutupBuku(lama, tanggal);
        final terbaru = await store.bukaBuku(
          'Buku kas pemuda',
          tanggal,
          danaBawaan,
          namaDanaBawaan,
        );
        final hadir = await store.simpanAnggota({
          'nama': 'Ahmad',
          'aktif': 1,
          'tanggal': tanggal,
        });
        final alpa = await store.simpanAnggota({
          'nama': 'Budi',
          'aktif': 1,
          'tanggal': tanggal,
        });
        final pekerjaan = await store.simpanPekerjaan(
          {'nama': 'Bersih halaman', 'pemberi': 'Pak Hasan', 'nominal': 500000},
          {
            tanggal: {hadir: Kehadiran.hadir, alpa: Kehadiran.tidakHadir},
          },
          finalkan: true,
        );
        final denda = (await store.baca('SELECT id FROM denda')).single;
        await store.tutupBuku(terbaru, tanggal);
        await store.terima('upah', pekerjaan, tanggal, 120000);
        await store.terima('denda', denda.n('id'), tanggal, 35000);
        return store.baca('SELECT * FROM periode_buku ORDER BY id DESC');
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Kas(store: store, buku: buku!, bagianAwal: 'pemasukan_lain'),
        ),
      );
      final jeda = find.text('Di antara buku');
      final upah = find.text('Rp 120.000');
      final denda = find.text('Rp 35.000');
      await tunggu(tester, () => jeda.evaluate().length == 2);
      expect(upah, findsOneWidget);
      expect(denda, findsOneWidget);
      await tester.tap(find.text('Buku kas pemuda'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buku lama').last);
      await tunggu(
        tester,
        () =>
            find.text('Belum ada transaksi yang sesuai.').evaluate().isNotEmpty,
      );
      expect(jeda, findsNothing);
      expect(upah, findsNothing);
      expect(denda, findsNothing);
    },
  );

  testWidgets('seluruh menu Kas langsung terlihat pada lebar 360 dp', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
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
    final tombolGrup = find.widgetWithText(TextButton, 'Uang masuk');
    final ukuranGrup = tester.getRect(tombolGrup);
    for (final label in ['Uang masuk', 'Uang keluar', 'Belum masuk']) {
      final pilih = find.widgetWithText(TextButton, label);
      expect(pilih.hitTestable(), findsOneWidget);
      expect(tester.getRect(pilih).right, lessThanOrEqualTo(360));
      expect(tester.getRect(pilih).top, ukuranGrup.top);
      expect(tester.getRect(pilih).width, closeTo(ukuranGrup.width, 0.01));
      final teks = find.descendant(of: pilih, matching: find.text(label));
      final paragraf = tester.renderObject<RenderParagraph>(teks);
      final batas = tester.getRect(pilih);
      for (var i = 0; i < label.length; i++) {
        if (label[i] == ' ') continue;
        final kotak = paragraf
            .getBoxesForSelection(
              TextSelection(baseOffset: i, extentOffset: i + 1),
            )
            .single
            .toRect();
        expect(batas.contains(paragraf.localToGlobal(kotak.topLeft)), isTrue);
        expect(
          batas.contains(paragraf.localToGlobal(kotak.bottomRight)),
          isTrue,
        );
      }
    }
    final pengeluaran = tester.getRect(
      find.widgetWithText(TextButton, 'Pengeluaran'),
    );
    final pinjaman = tester.getRect(
      find.widgetWithText(TextButton, 'Pinjaman diberikan'),
    );
    expect(pengeluaran.top, pinjaman.top);
    expect(pengeluaran.width, closeTo(pinjaman.width, 0.01));
    expect(pengeluaran.left, ukuranGrup.left);
    expect(find.text('Buku transaksi'), findsNothing);
    final picker = find.byType(DropdownButtonFormField<int>);
    final ukuranPicker = tester.getSize(picker);
    expect(find.byTooltip('Tambah pengeluaran'), findsOneWidget);
    await tester.tap(tombolGrup);
    await tunggu(
      tester,
      () =>
          find.byTooltip('Tambah pemasukan lain').evaluate().isNotEmpty &&
          picker.evaluate().isNotEmpty,
    );
    expect(tester.getSize(picker), ukuranPicker);
    final menu = find.byTooltip('Menu Kas lainnya');
    expect(
      find.descendant(of: find.byType(AppBar), matching: menu),
      findsOneWidget,
    );
    await tester.tap(menu);
    await tester.pumpAndSettle();
    for (final label in ['Pindah dana', 'Kegiatan', 'Riwayat denda']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
  });

  testWidgets(
    'Terang tetap putih saat sistem gelap dan pilihan Gelap bertahan saat dibuka kembali',
    (tester) async {
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.dark;
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );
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
        ThemeMode.light,
      );
      final beranda = tester.element(find.byTooltip('Pengaturan'));
      expect(Theme.of(beranda).brightness, Brightness.light);
      expect(Theme.of(beranda).scaffoldBackgroundColor, Colors.white);
      expect(Theme.of(beranda).appBarTheme.backgroundColor, Colors.white);
      await tester.tap(find.byTooltip('Pengaturan'));
      await tunggu(tester, () => find.text('Tema').evaluate().isNotEmpty);
      expect(find.text('Terang'), findsOneWidget);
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
      await tester.pumpAndSettle();
      final gelap = Theme.of(tester.element(find.byTooltip('Pengaturan')));
      expect(gelap.scaffoldBackgroundColor, const Color(0xFF1C1C1C));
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
    'label navigasi tetap utuh satu baris pada 360 dp dan teks 130%',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      await tester.runAsync(() async {
        await (FontLoader('Plus Jakarta Sans')..addFont(
              rootBundle.load(
                'assets/fonts/plus_jakarta_sans/PlusJakartaSans-SemiBold.ttf',
              ),
            ))
            .load();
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
        () => find.byType(NavigationBar).evaluate().isNotEmpty,
      );
      for (final label in [
        'Beranda',
        'Anggota',
        'Pekerjaan',
        'Kas',
        'Laporan',
      ]) {
        final teks = find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        );
        final paragraf = tester.renderObject<RenderParagraph>(teks);
        final kotak = paragraf
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: label.length),
            )
            .single;
        final tujuan = find.ancestor(
          of: teks,
          matching: find.byType(NavigationDestination),
        );
        final batas = tester.getRect(tujuan);
        expect(
          paragraf.localToGlobal(kotak.toRect().topLeft).dx,
          greaterThanOrEqualTo(batas.left),
        );
        expect(
          paragraf.localToGlobal(kotak.toRect().bottomRight).dx,
          lessThanOrEqualTo(batas.right),
        );
        expect(
          paragraf.getBoxesForSelection(
            TextSelection(
              baseOffset: label.length - 1,
              extentOffset: label.length,
            ),
          ),
          hasLength(1),
        );
      }
    },
  );

  testWidgets(
    'kembali menutup formulir, lalu membuka Beranda dari tab Anggota',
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
      await tester.tap(find.byType(BackButton));
      await tunggu(
        tester,
        () => find.byTooltip('Tambah anggota').evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tunggu(
        tester,
        () => find.text('Buku pertama').evaluate().isNotEmpty,
      );
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
    },
  );
}
