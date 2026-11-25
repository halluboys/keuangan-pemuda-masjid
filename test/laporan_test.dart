import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pemudamasjid/core/database/app_database.dart';
import 'package:pemudamasjid/core/database/skema.dart';
import 'package:pemudamasjid/core/keuangan/hitung.dart';
import 'package:pemudamasjid/core/services/data_laporan.dart';
import 'package:pemudamasjid/core/services/laporan_pdf.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('id_ID'));

  test(
    'PDF resmi dan PDF anggota tetap melaporkan piutang pada saat buku ditutup',
    () async {
      final store = AppDatabase(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        sekarang: () => DateTime(2026, 10, 10),
      );
      addTearDown(() async {
        await store.close();
        store.dispose();
      });
      final id = await store.bukaBuku(
        'Oktober',
        '2026-10-01',
        danaBawaan,
        namaDanaBawaan,
      );
      await store.simpanOrganisasi('Pemuda Masjid Uji', '', null);
      final a = await store.simpanAnggota({
        'nama': 'Ali',
        'aktif': 1,
        'tanggal': '2026-10-01',
      });
      final b = await store.simpanAnggota({
        'nama': 'Budi',
        'aktif': 1,
        'tanggal': '2026-10-01',
      });
      final kerja = await store.simpanPekerjaan(
        {
          'nama': 'Macul',
          'jenis': 'Pertanian',
          'pemberi': 'Pak Amir',
          'tanggal': '2026-10-03',
          'nominal': 2000000,
        },
        {a: Kehadiran.hadir, b: Kehadiran.tidakHadir},
        finalkan: true,
      );
      await store.terima('upah', kerja, '2026-10-03', 2000000);
      await store.tutupBuku(id, '2026-10-04');
      await store.bukaBuku(
        'Buku baru',
        '2026-10-05',
        danaBawaan,
        namaDanaBawaan,
      );
      final d = (await store.baca('SELECT id FROM denda')).single.n('id');
      await store.terima('denda', d, '2026-10-09', 2000000);
      final buku = (await store.baca('SELECT * FROM periode_buku WHERE id=?', [
        id,
      ])).single;
      final data = await muatLaporan(store, (
        buku: buku,
        dari: '2026-10-01',
        sampai: '2026-10-04',
        label: 'Oktober',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      ));
      expect(data.ringkas.piutang, 2000000);
      expect(data.piutang.single.s('pihak'), 'Budi');
      expect(data.denda.single.n('dibayar'), 0);
      expect(data.sisaDendaAnggota[b], 2000000);
      final global = await buatPdfGlobal(data, JenisLaporan.global);
      final anggota = await buatPdfAnggota(
        store,
        data,
        data.anggota.singleWhere((r) => r.n('id') == b),
      );
      expect(anggota.nama, 'Laporan_PM-0002_Budi_Oktober.pdf');
      for (final file in [global, anggota]) {
        expect(ascii.decode(file.bytes.take(4).toList()), '%PDF');
        expect(file.bytes.length, greaterThan(10000));
      }

      final sebelumLunas = await muatLaporan(store, (
        buku: null,
        dari: '2026-10-05',
        sampai: '2026-10-08',
        label: 'Rentang tanggal',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      ));
      expect(sebelumLunas.denda, isEmpty);
      expect(sebelumLunas.piutang.single.n('sisa'), 2000000);
      final rekapBudi = await buatPdfAnggota(
        store,
        sebelumLunas,
        data.anggota.singleWhere((r) => r.n('id') == b),
      );
      expect(rekapBudi.bytes, isNotEmpty);
      expect(sebelumLunas.sisaDendaAnggota[b], 2000000);
    },
  );
}
