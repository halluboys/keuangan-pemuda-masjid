import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pemudamasjid/core/database/app_database.dart';
import 'package:pemudamasjid/core/database/skema.dart';
import 'package:pemudamasjid/core/keuangan/hitung.dart';
import 'package:pemudamasjid/core/services/data_laporan.dart';
import 'package:pemudamasjid/core/services/laporan_pdf.dart';
import 'package:pemudamasjid/core/theme/app_theme.dart';
import 'package:pemudamasjid/features/kas/kas.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'widget_test.dart' show tunggu;

void main() {
  sqfliteFfiInit();
  final keluaran = Platform.environment['KASKITA_SMOKE_DIR'];
  testWidgets('render alur pinjaman pada 360 dp', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var hariIni = DateTime(2026, 11, 25);
    final store = AppDatabase(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
      sekarang: () => hariIni,
    );
    addTearDown(() async {
      await store.close();
      store.dispose();
    });
    final buku = (await tester.runAsync(() async {
      await initializeDateFormatting('id_ID');
      await (FontLoader('Plus Jakarta Sans')..addFont(
            rootBundle.load(
              'assets/fonts/plus_jakarta_sans/PlusJakartaSans-Regular.ttf',
            ),
          ))
          .load();
      await store.simpanOrganisasi('Pemuda Masjid Al-Ikhlas', '', null);
      await store.bukaBuku(
        '2026',
        '2026-11-01',
        danaBawaan,
        namaDanaBawaan,
        saldoAwalPerDana: {danaKas: 500000},
      );
      await store.simpanAnggota({
        'nama': 'Ahmad Fauzi',
        'tanggal': '2026-11-01',
        'aktif': 1,
      });
      return store.bukuAktif();
    }))!;
    final boundary = GlobalKey();
    Widget app(Widget home) => RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: temaPemuda(),
        home: home,
      ),
    );
    Future<void> simpan(String nama) async {
      await tester.pumpAndSettle();
      if (keluaran == null) return;
      await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage(pixelRatio: 2);
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await File(
          '$keluaran/$nama.png',
        ).writeAsBytes(png.buffer.asUint8List());
        image.dispose();
      });
    }

    await tester.pumpWidget(app(Kas(store: store, buku: [buku])));
    await tester.tap(find.text('Uang keluar'));
    await tester.pump();
    await tester.tap(find.text('Pinjaman diberikan'));
    await tester.pump();
    await tester.tap(find.byTooltip('Tambah pinjaman'));
    await tunggu(tester, () => find.text('Sumber dana').evaluate().isNotEmpty);
    await tester.tap(find.byType(DropdownButtonFormField<int>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ahmad Fauzi').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nominal'),
      '200000',
    );
    await tester.tap(find.byType(DropdownButtonFormField<int>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kas Pemuda').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Catatan'),
      'Keperluan keluarga',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await simpan('01-catat-pinjaman');
    final tombol = find.widgetWithText(FilledButton, 'Simpan');
    await tester.ensureVisible(tombol);
    await tester.tap(tombol);
    await tunggu(
      tester,
      () => find.text('Belum dibayar').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Uang belum masuk'));
    final pinjaman = find.widgetWithText(ListTile, 'Pinjaman belum kembali');
    await tunggu(tester, () => pinjaman.evaluate().isNotEmpty);
    await tester.tap(pinjaman);
    await tunggu(
      tester,
      () => find.text('Total belum masuk kas').evaluate().isNotEmpty,
    );
    await simpan('02-piutang-pinjaman');
    await tester.tap(find.widgetWithText(ListTile, 'Ahmad Fauzi'));
    await tunggu(
      tester,
      () => find.text('Catat cicilan').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Catat cicilan'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nominal'),
      '75000',
    );
    await tester.tap(tombol);
    await tunggu(tester, () => find.text('Dicicil').evaluate().isNotEmpty);
    await simpan('03-rincian-pinjaman-dicicil');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await store.catatKas('pemasukan_lain', {
        'nama': 'Donasi penutup buku',
        'jenis': 'Donasi',
        'nominal': 3000000,
        'tanggal': '2026-11-25',
      });
      Future<void> tulisPdf(
        Baris periode,
        String nama, {
        bool rentang = false,
      }) async {
        final laporan = await muatLaporan(store, (
          buku: rentang ? null : periode,
          dari: periode.s('tanggal_buka'),
          sampai: tanggalIso(hariIni),
          label: periode.s('nama'),
          pekerjaan: null,
          kategori: null,
          dana: null,
          kegiatan: null,
        ));
        if (periode.s('nama') == '2027') {
          expect(laporan.ringkas.kas, 17400000);
          expect(ringkasanSaldoPdf(laporan), (
            saldoAkhir: 17500000,
            piutang: 100000,
            selisih: 0,
          ));
        }
        final pdf = await buatPdfGlobal(
          laporan,
          JenisLaporan.global,
          hariIni: hariIni,
        );
        expect(pdf.bytes, isNotEmpty);
        if (keluaran != null) {
          await File('$keluaran/$nama.pdf').writeAsBytes(pdf.bytes);
        }
      }

      await tulisPdf(buku, 'laporan-pinjaman');
      await store.tutupBuku(buku.n('id'), '2026-11-25');
      hariIni = DateTime(2027, 1, 10);
      await store.bukaBuku('2027', '2027-01-10', danaBawaan, namaDanaBawaan);
      final utang = (await store.daftarPinjaman()).single;
      await store.cicilPinjaman(utang.n('id'), '2027-01-10', 25000);
      await store.catatKas('pemasukan_lain', {
        'nama': 'Pemasukan kegiatan',
        'jenis': 'Donasi',
        'nominal': 30000000,
        'tanggal': '2027-01-10',
      });
      for (final (dana, nama, nilai) in [
        (danaKegiatan, 'Persiapan kegiatan pemuda', 11000000),
        (danaSosial, 'Bantuan warga', 5000000),
      ]) {
        final kategori = await store.simpanKategori(nama, dana);
        await store.catatKas('pengeluaran', {
          'nama': nama,
          'kategori_id': kategori,
          'dana_id': dana,
          'nominal': nilai,
          'tanggal': '2027-01-10',
        });
      }
      await store.catatKas('pemindahan_dana', {
        'dari': danaKas,
        'ke': danaSosial,
        'alasan': 'Tambahan dana bantuan',
        'nominal': 500000,
        'tanggal': '2027-01-10',
      });
      hariIni = DateTime(2027, 1, 31);
      final buku2027 = (await store.bukuAktif())!;
      await tulisPdf(buku2027, 'laporan-buku-2027');
      if (keluaran != null) {
        await tulisPdf(buku2027, 'laporan-rentang-2027', rentang: true);
      }
    });
  });
}
