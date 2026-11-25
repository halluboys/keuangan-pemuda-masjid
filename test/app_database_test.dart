import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pemudamasjid/core/database/app_database.dart';
import 'package:pemudamasjid/core/database/skema.dart';
import 'package:pemudamasjid/core/keuangan/hitung.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late AppDatabase db;
  const hari = '2026-10-10';

  setUp(() {
    db = AppDatabase(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
      sekarang: () => DateTime(2026, 10, 10),
    );
  });
  tearDown(() async {
    await db.close();
    db.dispose();
  });

  Future<int> buka() => db.bukaBuku('Buku', hari, danaBawaan, namaDanaBawaan);
  Future<int> anggota(String nama) =>
      db.simpanAnggota({'nama': nama, 'aktif': 1, 'tanggal': hari});
  Future<int> pekerjaan(Map<int, Kehadiran> peserta, {bool finalkan = true}) =>
      db.simpanPekerjaan(
        {
          'nama': 'Macul',
          'jenis': 'Sawah',
          'pemberi': 'Pak Amir',
          'nominal': 10000000,
          'tanggal': hari,
        },
        peserta,
        finalkan: finalkan,
      );

  test(
    'tutup buku menyimpan hak dana dan nama pemilik piutang; pelunasan tidak membagi ulang',
    () async {
      final periode = await buka();
      final a = await anggota('Ali');
      final p = await pekerjaan({a: Kehadiran.hadir});
      await db.terima('upah', p, hari, 8000000);
      await db.tutupBuku(periode, hari);
      final resmi = await db.ringkasan(periode);
      expect(resmi.tercatat, 10000000);
      expect(resmi.piutang, 2000000);
      final hutang = (await db.piutang(periode: periode, resmi: true)).single;
      expect(hutang.s('pihak'), 'Pak Amir');
      expect(hutang.n('sisa'), 2000000);

      await db.terima('upah', p, hari, 500000);
      final baru = await buka();
      await db.terima('upah', p, hari, 1500000);
      expect((await db.ringkasan(periode)).piutang, 2000000);
      expect(
        (await db.piutang(periode: periode, resmi: true)).single.n('sisa'),
        2000000,
      );
      expect(await db.piutang(), isEmpty);
      final live = await db.ringkasan(baru);
      expect(live.diterimaLama, 2000000);
      expect(live.tercatat, 0);
      expect(live.kas, 10000000);
      expect(live.dana[danaKegiatan]!.saldo, 4000000);
      expect(live.seimbang, isTrue);
      await expectLater(db.terima('upah', p, hari, 1), throwsStateError);
    },
  );

  test(
    'izin bebas denda; koreksi harus membatalkan pembayaran dahulu',
    () async {
      final periode = await buka();
      final a = await anggota('Ali');
      final b = await anggota('Budi');
      final c = await anggota('Cahyo');
      final p = await pekerjaan({
        a: Kehadiran.hadir,
        b: Kehadiran.tidakHadir,
        c: Kehadiran.izin,
      });
      final denda = (await db.baca('SELECT * FROM denda')).single;
      expect(denda.n('anggota_id'), b);
      expect(denda.n('nominal'), 10000000);
      final bayar = await db.terima('denda', denda.n('id'), hari, 10);
      await expectLater(db.batalkan('pekerjaan', p, 'Salah'), throwsStateError);
      await db.batalkan('pembayaran_denda', bayar, 'Salah');
      await db.batalkan('pekerjaan', p, 'Salah');
      expect((await db.ringkasan(periode)).tercatat, 0);
      expect(
        (await db.baca('SELECT * FROM denda')).single.s('status'),
        'batal',
      );
      expect(
        await db.baca("SELECT * FROM log_audit WHERE aksi='batal'"),
        hasLength(3),
      );
    },
  );

  test(
    'penghapusan piutang lama mengurangi hak dana tanpa mengurangi kas',
    () async {
      final pertama = await buka();
      final a = await anggota('Ali');
      final p = await pekerjaan({a: Kehadiran.hadir});
      await db.tutupBuku(pertama, hari);
      final kedua = await buka();
      await db.terima('upah', p, hari, 2000000, hapus: 'Tidak tertagih');
      final ringkas = await db.ringkasan(kedua);
      expect(ringkas.tercatat, 0);
      expect(ringkas.kas, 0);
      expect(ringkas.piutang, 8000000);
      expect(ringkas.dana[danaKegiatan]!.saldo, 3200000);
      expect(ringkas.seimbang, isTrue);
    },
  );

  test('liburan mengambil saldo awal dan cadangan menyertakan foto', () async {
    final dir = await Directory.systemTemp.createTemp('pemuda-test-');
    addTearDown(() => dir.delete(recursive: true));
    final pertama = await buka();
    final a = await anggota('Ali');
    final p = await pekerjaan({a: Kehadiran.hadir});
    await db.terima('upah', p, hari, 10000000);
    final kategori = (await db.baca(
      "SELECT id FROM kategori_pengeluaran WHERE nama='Liburan Anggota'",
    )).single.n('id');
    final data = {
      'nama': 'Liburan',
      'tanggal': hari,
      'nominal': 200000,
      'kategori_id': kategori,
      'dana_id': danaKegiatan,
      'foto': Uint8List.fromList([1, 2, 3]),
    };
    await expectLater(db.catatKas('pengeluaran', data), throwsStateError);
    await db.tutupBuku(pertama, hari);
    await buka();
    final id = await db.catatKas('pengeluaran', data);
    final path = '${dir.path}/backup.db';
    await db.cadangkan(path);
    await db.batalkan('pengeluaran', id, 'Data uji');
    await db.pulihkan(path);
    final restored = (await db.baca(
      'SELECT foto,status FROM pengeluaran',
    )).single;
    expect(restored['foto'], [1, 2, 3]);
    expect(restored.s('status'), 'aktif');
  });
}
