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
    'tanggal pekerjaan tidak boleh melewati tanggal pelunasan aktif',
    () async {
      await db.bukaBuku('Buku', '2026-10-01', danaBawaan, namaDanaBawaan);
      final a = await anggota('Ali');
      final data = {
        'nama': 'Macul',
        'jenis': 'Sawah',
        'pemberi': 'Pak Amir',
        'nominal': 10000000,
        'tanggal': '2026-10-03',
      };
      final p = await db.simpanPekerjaan(data, {
        a: Kehadiran.hadir,
      }, finalkan: true);
      final receipt = await db.terima('upah', p, '2026-10-05', 3000000);
      await db.terima('upah', p, '2026-10-07', 500000, hapus: 'Tidak tertagih');
      Future<int> koreksi(String tanggal) => db.simpanPekerjaan(
        {...data, 'tanggal': tanggal},
        {a: Kehadiran.hadir},
        id: p,
        finalkan: true,
        alasan: 'Salah tanggal',
      );
      await expectLater(koreksi('2026-10-06'), throwsStateError);
      await koreksi('2026-10-05');
      await db.batalkan('penerimaan_upah', receipt, 'Salah catat');
      await koreksi('2026-10-07');
      await expectLater(koreksi('2026-10-08'), throwsStateError);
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
    final audit = (await db.baca(
      "SELECT data_baru FROM log_audit WHERE tabel='pengeluaran' AND data_id=?",
      [id],
    )).single;
    expect(audit.s('data_baru'), contains('"foto":"[foto]"'));
    final path = '${dir.path}/backup.db';
    await db.cadangkan(path);
    await db.batalkan('pengeluaran', id, 'Data uji');
    final batal = (await db.baca(
      "SELECT data_lama,data_baru FROM log_audit WHERE tabel='pengeluaran' AND aksi='batal'",
    )).single;
    expect(batal.s('data_lama'), contains('"foto":"[foto]"'));
    expect(batal.s('data_baru'), contains('"foto":"[foto]"'));
    await db.pulihkan(path);
    final restored = (await db.baca(
      'SELECT foto,status FROM pengeluaran',
    )).single;
    expect(restored['foto'], [1, 2, 3]);
    expect(restored.s('status'), 'aktif');
  });

  test(
    'liburan tidak boleh memakai saldo yang sudah dipakai atau dipindah',
    () async {
      final pertama = await buka();
      final a = await anggota('Ali');
      final p = await pekerjaan({a: Kehadiran.hadir});
      await db.terima('upah', p, hari, 10000000);
      await db.tutupBuku(pertama, hari);
      await buka();
      await db.catatKas('pemasukan_lain', {
        'nama': 'Donasi',
        'jenis': 'Donasi/Infak',
        'tanggal': hari,
        'nominal': 9000000,
      });
      await db.catatKas('pengeluaran', {
        'nama': 'Acara',
        'tanggal': hari,
        'nominal': 2000000,
        'kategori_id': 1,
        'dana_id': danaKegiatan,
      });
      await db.catatKas('pemindahan_dana', {
        'tanggal': hari,
        'nominal': 1000000,
        'dari': danaKegiatan,
        'ke': danaSosial,
        'alasan': 'Bantuan sosial',
      });
      final kategori = (await db.baca(
        "SELECT id FROM kategori_pengeluaran WHERE nama='Liburan Anggota'",
      )).single.n('id');
      Future<int> liburan(int nominal) => db.catatKas('pengeluaran', {
        'nama': 'Liburan',
        'tanggal': hari,
        'nominal': nominal,
        'kategori_id': kategori,
        'dana_id': danaKegiatan,
      });
      await expectLater(liburan(1000001), throwsStateError);
      await liburan(1000000);
      await expectLater(liburan(1), throwsStateError);
    },
  );

  test(
    'kas, piutang, dan tiga dana tetap cocok sesudah cicilan, belanja, tutup, dan penghapusan',
    () async {
      final id = await db.bukaBuku(
        'Awal',
        '2026-10-01',
        danaBawaan,
        namaDanaBawaan,
      );
      final a = await anggota('Ali');
      final b = await anggota('Budi');
      final c = await anggota('Cahyo');
      final p = await db.simpanPekerjaan(
        {
          'nama': 'Macul',
          'jenis': 'Sawah',
          'pemberi': 'Pak Amir',
          'nominal': 2000000,
          'tanggal': '2026-10-08',
        },
        {a: Kehadiran.hadir, b: Kehadiran.hadir, c: Kehadiran.tidakHadir},
        finalkan: true,
      );
      final denda = (await db.baca('SELECT id,nominal FROM denda')).single;
      expect(denda.n('nominal'), 1000000);
      await db.terima('upah', p, hari, 800000);
      await db.terima('denda', denda.n('id'), hari, 250000);
      await db.catatKas('pengeluaran', {
        'nama': 'Belanja konsumsi',
        'tanggal': hari,
        'nominal': 150000,
        'kategori_id': 1,
        'dana_id': danaKegiatan,
        'kegiatan': 'Maulid',
      });

      void cek(
        Ringkasan r,
        int tercatat,
        int kas,
        int piutang,
        List<int> saldo,
      ) {
        expect(r.tercatat, tercatat);
        expect(r.kas, kas);
        expect(r.piutang, piutang);
        expect(r.dana.values.map((d) => d.saldo), saldo);
        expect(jumlah(r.dana.values.map((d) => d.saldo)), kas + piutang);
        expect(r.seimbang, isTrue);
      }

      await db.tutupBuku(id, hari);
      cek(await db.ringkasan(id), 3000000, 900000, 1950000, [
        1050000,
        900000,
        900000,
      ]);
      await expectLater(
        db.terima('upah', p, '2026-10-09', 1),
        throwsStateError,
      );
      await db.terima('upah', p, hari, 200000);
      cek(await db.saldoPada(hari), 3000000, 1100000, 1750000, [
        1050000,
        900000,
        900000,
      ]);
      cek(await db.ringkasan(id), 3000000, 900000, 1950000, [
        1050000,
        900000,
        900000,
      ]);

      final baru = await buka();
      await db.terima('denda', denda.n('id'), hari, 100000);
      final hapus = await db.terima(
        'denda',
        denda.n('id'),
        hari,
        50000,
        hapus: 'Tidak tertagih',
      );
      final berikut = await db.ringkasan(baru);
      cek(berikut, 0, 1200000, 1600000, [1030000, 885000, 885000]);
      expect(berikut.diterimaLama, 300000);
      expect(berikut.dana.values.map((d) => d.alokasi), [0, 0, 0]);
      expect(jumlah((await db.piutang()).map((r) => r.n('sisa'))), 1600000);
      final log = (await db.baca(
        "SELECT * FROM log_audit WHERE tabel='penghapusan_piutang' AND data_id=?",
        [hapus],
      )).single;
      expect(log.s('data_baru'), contains('Tidak tertagih'));
      await db.batalkan('penghapusan_piutang', hapus, 'Koreksi pengujian');
      cek(await db.ringkasan(baru), 0, 1200000, 1650000, [
        1050000,
        900000,
        900000,
      ]);
    },
  );
}
