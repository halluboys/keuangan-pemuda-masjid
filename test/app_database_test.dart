import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pemudamasjid/core/database/app_database.dart';
import 'package:pemudamasjid/core/database/skema.dart';
import 'package:pemudamasjid/core/keuangan/hitung.dart';
import 'package:pemudamasjid/core/services/cadangan_lokal.dart';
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

  test('cicilan memulihkan saldo bawaan dana yang dikunci', () async {
    final pertama = await db.bukaBuku(
      'Pertama',
      '2026-10-01',
      danaBawaan,
      namaDanaBawaan,
      saldoAwalPerDana: {danaKas: 500000},
    );
    await db.tutupBuku(pertama, '2026-10-02');
    final kedua = await db.bukaBuku(
      'Kedua',
      '2026-10-03',
      danaBawaan,
      namaDanaBawaan,
      terkunci: {danaKas},
    );
    final pinjaman = await db.catatPinjaman(
      periode: kedua,
      nama: 'Rina',
      dana: danaKas,
      tanggal: '2026-10-03',
      nominal: 200000,
      catatan: '',
    );
    Future<int> pindah() => db.catatKas('pemindahan_dana', {
      'dari': danaKas,
      'ke': danaSosial,
      'nominal': 400000,
      'tanggal': hari,
      'alasan': 'Kebutuhan dana sosial',
    });
    await expectLater(pindah(), throwsStateError);
    await db.cicilPinjaman(pinjaman, '2026-10-04', 100000);
    await pindah();
    expect((await db.ringkasan(kedua)).dana[danaKas]!.saldo, 0);
  });

  test(
    'pinjaman tetap menjadi piutang dan cicilan kembali ke dana asal',
    () async {
      final pertama = await db.bukaBuku(
        'Pertama',
        '2026-10-01',
        danaBawaan,
        namaDanaBawaan,
        saldoAwalPerDana: {danaKas: 700000},
      );
      final pinjaman = await db.catatPinjaman(
        periode: pertama,
        nama: 'Rina',
        dana: danaKas,
        tanggal: '2026-10-02',
        nominal: 300000,
        catatan: 'Keperluan mendesak',
      );
      final pinjam = await db.ringkasan(pertama);
      expect(
        (pinjam.kas, pinjam.dana[danaKas]!.saldo, pinjam.piutang),
        (400000, 400000, 300000),
      );
      expect((pinjam.tercatat, pinjam.diterima, pinjam.pengeluaran), (0, 0, 0));
      expect(pinjam.seimbang, isTrue);
      expect((await db.piutang()).single.s('jenis'), 'pinjaman');

      await db.tutupBuku(pertama, '2026-10-03');
      final kedua = await db.bukaBuku('Kedua', '2026-10-04', {
        danaKegiatan: 5000,
        danaSosial: 5000,
      }, namaDanaBawaan);
      expect((await db.ringkasan(kedua)).piutangPinjaman, 300000);
      final cicilan = await db.cicilPinjaman(pinjaman, '2026-10-05', 100000);
      final dicicil = await db.ringkasan(kedua);
      expect(
        (dicicil.kas, dicicil.dana[danaKas]!.saldo, dicicil.piutang),
        (500000, 500000, 200000),
      );
      expect(
        (dicicil.tercatat, dicicil.diterimaLama, dicicil.pengeluaran),
        (0, 0, 0),
      );
      expect(dicicil.seimbang, isTrue);
      expect(
        (await db.piutang(periode: pertama, resmi: true)).single.n('sisa'),
        300000,
      );
      expect((await db.piutangPada('2026-10-04')).single.n('sisa'), 300000);
      expect((await db.piutangPada('2026-10-05')).single.n('sisa'), 200000);
      expect((await db.mutasiKas(pertama)).last.n('perubahan'), -300000);
      expect((await db.mutasiKas(kedua)).single.n('perubahan'), 100000);
      await expectLater(
        db.cicilPinjaman(pinjaman, hari, 200001),
        throwsStateError,
      );
      await expectLater(
        db.batalkan('pengembalian_pinjaman', cicilan, ''),
        throwsStateError,
      );
      await db.batalkan(
        'pengembalian_pinjaman',
        cicilan,
        'Cicilan salah catat',
      );
      expect((await db.ringkasan(kedua)).kas, 400000);
      expect((await db.piutang()).single.n('sisa'), 300000);
      await db.cicilPinjaman(pinjaman, hari, 300000);
      expect(await db.piutang(), isEmpty);
      expect((await db.ringkasan(kedua)).dana[danaKas]!.saldo, 700000);

      final peminjam = await anggota('Ahmad');
      final baru = await db.catatPinjaman(
        periode: kedua,
        nama: '',
        anggota: peminjam,
        dana: danaKas,
        tanggal: hari,
        nominal: 50000,
        catatan: '',
      );
      expect((await db.daftarPinjaman(id: baru)).single.s('nama'), 'Ahmad');
      final pembayaran = await db.cicilPinjaman(baru, hari, 10000);
      await expectLater(
        db.batalkan('pinjaman', baru, 'Koreksi'),
        throwsStateError,
      );
      await db.batalkan('pengembalian_pinjaman', pembayaran, 'Koreksi cicilan');
      await db.batalkan('pinjaman', baru, 'Koreksi pinjaman');
      expect((await db.ringkasan(kedua)).kas, 700000);
      final audit = (await db.baca(
        "SELECT * FROM log_audit WHERE tabel='pinjaman' AND aksi='batal'",
      )).single;
      expect(audit.s('alasan'), 'Koreksi pinjaman');
      expect((jsonDecode(audit.s('data_lama')) as Map)['status'], 'aktif');
      expect((jsonDecode(audit.s('data_baru')) as Map)['status'], 'batal');

      final dir = await Directory.systemTemp.createTemp('pinjaman-test-');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/pinjaman.db';
      await db.cadangkan(path);
      final pulih = AppDatabase(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(() async {
        await pulih.close();
        pulih.dispose();
      });
      expect(await pulih.pulihkan(path), isTrue);
      expect((await pulih.ringkasan(kedua)).kas, 700000);
      expect(
        (await pulih.daftarPinjaman(id: pinjaman)).single.n('dibayar'),
        300000,
      );
      expect(
        (await pulih.daftarPinjaman(id: baru)).single.s('status'),
        'batal',
      );
    },
  );

  test('saldo awal menambah kas dan dana tanpa menjadi pemasukan', () async {
    final pertama = await db.bukaBuku(
      'Pertama',
      '2026-10-01',
      danaBawaan,
      namaDanaBawaan,
      saldoAwalPerDana: {1: 40, 2: 30, 3: 31},
    );
    final awal = await db.ringkasan(pertama);
    expect(awal.kas, 101);
    expect((awal.tercatat, awal.diterima, awal.piutang), (0, 0, 0));
    expect(awal.seimbang, isTrue);
    expect(await db.saldoAwalDana(pertama), {1: 40, 2: 30, 3: 31});
    expect((await db.saldoPada('2026-09-30')).kas, 0);
    expect((await db.mutasiKas(pertama)).single.s('jenis'), 'Saldo lama');
    final lama = (await db.saldoAwalAktif(pertama))!.n('id');
    await expectLater(
      db.koreksiSaldoAwal(pertama, {2: 80}, '', idSaldo: lama),
      throwsStateError,
    );
    await expectLater(
      db.koreksiSaldoAwal(
        pertama,
        {2: -1, 3: 80},
        'Rekonsiliasi',
        idSaldo: lama,
      ),
      throwsStateError,
    );
    expect((await db.saldoAwalAktif(pertama))!.n('id'), lama);
    await db.koreksiSaldoAwal(pertama, {2: 80}, 'Rekonsiliasi', idSaldo: lama);
    expect((await db.ringkasan(pertama)).kas, 80);
    final baru = (await db.saldoAwalAktif(pertama))!.n('id');
    await db.batalkan('saldo_awal', baru, 'Kas tidak diterima');
    expect((await db.ringkasan(pertama)).kas, 0);
    expect(await db.saldoAwalAktif(pertama), isNull);
    expect(
      (await db.baca(
        "SELECT alasan FROM log_audit WHERE tabel='saldo_awal' AND aksi='batal' ORDER BY id",
      )).map((r) => r.s('alasan')),
      ['Rekonsiliasi', 'Kas tidak diterima'],
    );
  });

  test(
    'saldo lama kosong bisa ditambahkan ke buku pertama dengan alasan',
    () async {
      final pertama = await buka();
      expect(await db.saldoAwalAktif(pertama), isNull);
      await expectLater(
        db.koreksiSaldoAwal(pertama, {2: 50}, ''),
        throwsStateError,
      );
      await db.koreksiSaldoAwal(pertama, {2: 50}, 'Catatan lama ditemukan');
      expect(await db.saldoAwalDana(pertama), {2: 50});
      expect((await db.ringkasan(pertama)).tercatat, 0);
      expect(
        (await db.baca(
          "SELECT alasan FROM log_audit WHERE aksi='tambah saldo lama'",
        )).single.s('alasan'),
        'Catatan lama ditemukan',
      );
      await expectLater(
        db.koreksiSaldoAwal(pertama, {2: 60}, 'Formulir lama'),
        throwsStateError,
      );
      await db.tutupBuku(pertama, hari);
      await expectLater(
        db.koreksiSaldoAwal(pertama, {2: 60}, 'Sudah tutup'),
        throwsStateError,
      );
      final kedua = await buka();
      await expectLater(
        db.koreksiSaldoAwal(kedua, {2: 60}, 'Saldo bawaan'),
        throwsStateError,
      );
    },
  );

  test(
    'audit koreksi saldo lama menyimpan pemindahan nominal meski total tetap',
    () async {
      final buku = await db.bukaBuku(
        'Buku',
        hari,
        danaBawaan,
        namaDanaBawaan,
        saldoAwalPerDana: {1: 100},
      );
      await db.koreksiSaldoAwal(
        buku,
        {2: 100},
        'Dana salah',
        idSaldo: (await db.saldoAwalAktif(buku))!.n('id'),
      );
      final catatan = (await db.baca(
        "SELECT * FROM log_audit WHERE tabel='saldo_awal' AND aksi='koreksi saldo lama'",
      )).single;
      expect(catatan.s('alasan'), 'Dana salah');
      for (final (kolom, a, b) in [
        ('data_lama', 100, 0),
        ('data_baru', 0, 100),
      ]) {
        expect(jsonDecode(catatan.s(kolom)), {
          'nominal': 100,
          'per_dana': [
            {'dana_id': 1, 'nama': namaDanaBawaan[1], 'nominal': a},
            {'dana_id': 2, 'nama': namaDanaBawaan[2], 'nominal': b},
          ],
        });
      }
    },
  );

  test(
    'buku berikutnya membawa saldo tutup tanpa catatan saldo lama baru',
    () async {
      final pertama = await db.bukaBuku(
        'Pertama',
        '2026-10-01',
        danaBawaan,
        namaDanaBawaan,
        saldoAwalPerDana: {1: 40, 2: 30, 3: 31},
      );
      await db.tutupBuku(pertama, '2026-10-03');
      expect((await db.ringkasan(pertama)).dana[3]!.alokasi, 0);
      await expectLater(
        db.bukaBuku(
          'Kedua',
          '2026-10-04',
          danaBawaan,
          namaDanaBawaan,
          saldoAwalPerDana: {2: 90},
        ),
        throwsStateError,
      );

      final kedua = await db.bukaBuku(
        'Kedua',
        '2026-10-04',
        {...danaBawaan, -1: 0},
        {...namaDanaBawaan, -1: 'Peralatan'},
      );
      final danaBaru = (await db.danaPeriode(
        kedua,
      )).singleWhere((d) => d.s('nama') == 'Peralatan').n('id');
      final gabung = await db.ringkasan(kedua);
      expect(gabung.kas, 101);
      expect(gabung.dana[2]!.awal, 30);
      expect(gabung.dana[danaBaru]!.awal, 0);
      expect(gabung.seimbang, isTrue);

      expect(await db.saldoAwalAktif(kedua), isNull);
    },
  );

  test(
    'cadangan menyimpan saldo awal dan migrasi v4 memakai saldo kosong',
    () async {
      final dir = await Directory.systemTemp.createTemp('saldo-awal-test-');
      addTearDown(() => dir.delete(recursive: true));
      final id = await buka();
      final lama = '${dir.path}/v4.db';
      await db.cadangkan(lama);
      final raw = await databaseFactoryFfi.openDatabase(lama);
      await raw.execute('DROP TABLE rincian_saldo_awal');
      await raw.execute('DROP TABLE saldo_awal');
      await raw.execute('DROP TABLE pengembalian_pinjaman');
      await raw.execute('DROP TABLE pinjaman');
      await raw.setVersion(4);
      await raw.close();
      final migrasi = AppDatabase(factory: databaseFactoryFfi, path: lama);
      try {
        expect(await migrasi.saldoAwalAktif(id), isNull);
        expect((await migrasi.ringkasan(id)).kas, 0);
      } finally {
        await migrasi.close();
        migrasi.dispose();
      }
      final denganSaldo = AppDatabase(
        factory: databaseFactoryFfi,
        path: '${dir.path}/dengan-saldo.db',
        sekarang: () => DateTime.parse(hari),
      );
      addTearDown(() async {
        await denganSaldo.close();
        denganSaldo.dispose();
      });
      final awal = await denganSaldo.bukaBuku(
        'Pertama',
        hari,
        danaBawaan,
        namaDanaBawaan,
        saldoAwalPerDana: {1: 40, 2: 30, 3: 30},
      );
      final backup = '${dir.path}/baru.db';
      await denganSaldo.cadangkan(backup);
      await db.pulihkan(lama);
      expect(await db.saldoAwalAktif(id), isNull);
      await db.pulihkan(backup);
      expect((await db.ringkasan(awal)).kas, 100);
      expect(await db.saldoAwalDana(awal), {1: 40, 2: 30, 3: 30});
    },
  );
  Future<Database> buatCadanganV2(String path) async {
    await db.cadangkan(path);
    final lama = await databaseFactoryFfi.openDatabase(path);
    await lama.execute('DROP TABLE rincian_saldo_awal');
    await lama.execute('DROP TABLE saldo_awal');
    await lama.execute('DROP TABLE pengembalian_pinjaman');
    await lama.execute('DROP TABLE pinjaman');
    await lama.execute('ALTER TABLE pekerjaan DROP COLUMN versi_denda');
    for (final kolom in [
      'nama_pekerjaan',
      'pemberi',
      'upah',
      'hari_ke',
      'jumlah_hari',
      'jumlah_hadir',
      'kehadiran',
    ]) {
      await lama.execute('ALTER TABLE denda DROP COLUMN $kolom');
    }
    await lama.setVersion(2);
    return lama;
  }

  Future<int> pekerjaan(Map<int, Kehadiran> peserta, {bool finalkan = true}) =>
      db.simpanPekerjaan(
        {
          'nama': 'Macul',
          'jenis': 'Sawah',
          'pemberi': 'Pak Amir',
          'nominal': 10000000,
          'tanggal': hari,
        },
        {hari: peserta},
        finalkan: finalkan,
      );

  test(
    'impor memvalidasi dahulu, meminta konfirmasi, lalu membuat salinan lokal',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'cadangan-pemuda-test-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final lokal = CadanganLokal(db, folderAplikasi: () async => dir);
      final impor = '${dir.path}/impor.db';
      await buka();
      await anggota('Anggota dari cadangan');
      await db.cadangkan(impor);
      await anggota('Anggota di perangkat');
      final rusak = await File(
        '${dir.path}/rusak.db',
      ).writeAsString('bukan sqlite');
      var konfirmasi = 0;
      Future<void> salin() async {
        await lokal.simpan(JenisCadanganLokal.sebelumImpor);
      }

      await expectLater(
        db.pulihkan(
          rusak.path,
          konfirmasi: () async {
            konfirmasi++;
            return true;
          },
          cadangkanSebelum: salin,
        ),
        throwsFormatException,
      );
      expect(konfirmasi, 0);
      expect(
        await db.pulihkan(
          impor,
          konfirmasi: () async => false,
          cadangkanSebelum: salin,
        ),
        isFalse,
      );
      expect(await lokal.daftar(JenisCadanganLokal.sebelumImpor), isEmpty);
      Future<List<String>> nama() async => [
        for (final r in await db.baca('SELECT nama FROM anggota ORDER BY id'))
          r.s('nama'),
      ];
      expect(await nama(), ['Anggota dari cadangan', 'Anggota di perangkat']);
      await expectLater(
        db.pulihkan(
          impor,
          konfirmasi: () async => true,
          cadangkanSebelum: () async => throw StateError('Penyimpanan penuh'),
        ),
        throwsStateError,
      );
      expect(await nama(), ['Anggota dari cadangan', 'Anggota di perangkat']);
      expect(
        await db.pulihkan(
          impor,
          konfirmasi: () async => true,
          cadangkanSebelum: salin,
        ),
        isTrue,
      );
      expect(await nama(), ['Anggota dari cadangan']);
      final salinan = (await lokal.daftar(
        JenisCadanganLokal.sebelumImpor,
      )).single;
      final isiSalinan = await salinan.readAsBytes();
      const jenis = JenisCadanganLokal.sebelumImpor;
      for (var i = 1; i < CadanganLokal.batasSalinanImpor; i++) {
        await lokal.simpan(jenis);
      }
      final lama = (await lokal.daftar(jenis)).map((f) => f.path).toSet();
      await db.baca("""
        CREATE TRIGGER gagal_impor BEFORE INSERT ON anggota
        BEGIN SELECT RAISE(ABORT, 'impor gagal'); END
        """);
      await expectLater(
        lokal.pulihkan(salinan.path),
        throwsA(isA<DatabaseException>()),
      );
      expect(await nama(), ['Anggota dari cadangan']);
      final setelahGagal = (await lokal.daftar(jenis)).map((f) => f.path);
      expect(setelahGagal, containsAll(lama));
      expect(setelahGagal, hasLength(lama.length + 1));
      await db.baca('DROP TRIGGER gagal_impor');
      expect(await lokal.pulihkan(salinan.path), isTrue);
      expect(
        await lokal.daftar(JenisCadanganLokal.sebelumImpor),
        hasLength(CadanganLokal.batasSalinanImpor),
      );
      expect(await salinan.readAsBytes(), isiSalinan);
      expect(await nama(), ['Anggota dari cadangan', 'Anggota di perangkat']);
    },
  );

  test('salinan otomatis tutup buku tidak menandai ekspor', () async {
    final dir = await Directory.systemTemp.createTemp('cadangan-pemuda-test-');
    addTearDown(() => dir.delete(recursive: true));
    final lokal = CadanganLokal(db, folderAplikasi: () async => dir);
    final id = await buka();
    expect(await lokal.tutupBuku(id, hari), isTrue);
    final snapshot = await lokal.file(JenisCadanganLokal.tutupBuku);
    expect(await snapshot.exists(), isTrue);
    expect(await db.cadanganTerakhir(), isEmpty);
    await buka();
    expect(await db.bukuAktif(), isNotNull);
    await db.pulihkan(snapshot.path);
    expect(await db.bukuAktif(), isNull);
    expect(db.perluCadangan(await db.cadanganTerakhir()), isTrue);
    expect(db.perluCadangan('2026-10-02'), isTrue);
    expect(db.perluCadangan('2026-10-03'), isFalse);
    await db.tandaiEksporCadangan();
    expect(await db.cadanganTerakhir(), hari);
    expect(db.perluCadangan(await db.cadanganTerakhir()), isFalse);
  });

  test(
    'mutasi kas mencatat semua jenis dan penerimaan setelah tutup',
    () async {
      final pertama = await buka();
      final upah = await pekerjaan({
        await anggota('Ali'): Kehadiran.hadir,
        await anggota('Budi'): Kehadiran.tidakHadir,
      });
      final denda = (await db.piutang())
          .singleWhere((r) => r.s('jenis') == 'denda')
          .n('sumber_id');
      await db.terima('upah', upah, hari, 800000);
      await db.terima('denda', denda, hari, 200000);
      await db.catatKas('pemasukan_lain', {
        'nama': 'Donasi',
        'jenis': 'Donasi',
        'tanggal': hari,
        'nominal': 100000,
      });
      final kategori = await db.simpanKategori('Belanja', danaKas);
      await db.catatKas('pengeluaran', {
        'nama': 'Belanja',
        'kategori_id': kategori,
        'dana_id': danaKas,
        'tanggal': hari,
        'nominal': 50000,
      });
      await db.catatKas('pemindahan_dana', {
        'dari': danaKas,
        'ke': danaSosial,
        'alasan': 'Uji',
        'tanggal': hari,
        'nominal': 30000,
      });
      final mutasi = await db.mutasiKas(pertama);
      expect(
        {for (final r in mutasi) r.s('jenis'): r.n('perubahan')},
        {
          'Penerimaan upah': 800000,
          'Pembayaran denda': 200000,
          'Pemasukan lain': 100000,
          'Pengeluaran': -50000,
          'Pindah dana': 0,
        },
      );
      expect(
        mutasi.singleWhere((r) => r.s('jenis') == 'Pindah dana').n('nominal'),
        30000,
      );
      expect(
        jumlah(mutasi.map((r) => r.n('perubahan'))),
        (await db.ringkasan(pertama)).kas,
      );

      await db.tutupBuku(pertama, hari);
      await db.terima('upah', upah, hari, 60000);
      expect(await db.kasSetelahTutup(pertama), 60000);
      expect((await db.mutasiKas(pertama)).length, 6);
      final kedua = await buka();
      expect(await db.kasSetelahTutup(pertama), 0);
      expect((await db.mutasiKas(pertama)).length, 5);
      expect((await db.mutasiKas(kedua)).single.n('perubahan'), 60000);
    },
  );

  test(
    'piutang denda yang sama dibedakan menurut hari di buku aktif dan resmi',
    () async {
      const kemarin = '2026-10-09';
      final periode = await db.bukaBuku(
        'Buku',
        kemarin,
        danaBawaan,
        namaDanaBawaan,
      );
      final hadir = await anggota('Ali');
      final alpa = await anggota('Budi');
      final peserta = {hadir: Kehadiran.hadir, alpa: Kehadiran.tidakHadir};
      await db.simpanPekerjaan(
        {'nama': 'Macul', 'nominal': 2000000},
        {kemarin: peserta, hari: peserta},
        finalkan: true,
      );
      Future<void> cek({bool resmi = false}) async {
        final denda = (await db.piutang(
          periode: periode,
          resmi: resmi,
        )).where((r) => r.s('jenis') == 'denda');
        expect(
          denda.map((r) => (r.n('hari_ke'), r.s('tanggal'), r.n('sisa'))),
          [(1, kemarin, 1000000), (2, hari, 1000000)],
        );
      }

      await cek();
      await db.tutupBuku(periode, hari);
      await cek(resmi: true);
    },
  );

  test(
    'lima dana dan dua kunci membatasi pengeluaran dan transfer pada saldo buku tertutup',
    () async {
      Future<int> bukaDana(
        Map<int, int> alokasi,
        Map<int, String> nama,
        Set<int> kunci,
      ) => db.bukaBuku('Dana mandiri', hari, alokasi, nama, terkunci: kunci);
      final awal = await bukaDana(
        {1: 4000, 2: 2000, 3: 1000, -1: 2000, -2: 1000},
        {1: 'Kegiatan', 2: 'Sosial', 3: 'Kas', -1: 'Liburan', -2: 'Tabungan'},
        {-1, -2},
      );
      final dana = await db.danaPeriode(awal);
      final liburan = dana.singleWhere((d) => d.s('nama') == 'Liburan').n('id');
      final tabungan = dana
          .singleWhere((d) => d.s('nama') == 'Tabungan')
          .n('id');
      final kategori = await db.simpanKategori('Kategori Uji', liburan);
      Future<int> donasi(int nominal) => db.catatKas('pemasukan_lain', {
        'nama': 'Donasi',
        'jenis': 'Donasi/Infak',
        'tanggal': hari,
        'nominal': nominal,
      });
      Future<int> belanja(int id, int nominal) => db.catatKas('pengeluaran', {
        'nama': 'Belanja',
        'kategori_id': kategori,
        'dana_id': id,
        'tanggal': hari,
        'nominal': nominal,
      });
      Future<int> pindah(int dari, int ke, int nominal) =>
          db.catatKas('pemindahan_dana', {
            'dari': dari,
            'ke': ke,
            'alasan': 'Uji',
            'tanggal': hari,
            'nominal': nominal,
          });
      await donasi(1000);
      expect(dana.length, 5);
      await expectLater(belanja(liburan, 1), throwsStateError);
      await expectLater(belanja(tabungan, 1), throwsStateError);
      await expectLater(pindah(liburan, 1, 1), throwsStateError);
      await db.tutupBuku(awal, hari);
      final baru = await bukaDana(
        {1: 7000, tabungan: 3000},
        {1: 'Kegiatan baru', tabungan: 'Tabungan'},
        {tabungan},
      );
      await donasi(1000);
      await pindah(1, tabungan, 10);
      await belanja(tabungan, 100);
      await expectLater(belanja(tabungan, 1), throwsStateError);
      await pindah(liburan, 1, 200);
      await expectLater(pindah(liburan, 1, 1), throwsStateError);
      final ringkas = await db.ringkasan(baru);
      expect(ringkas.dana[liburan]!.alokasi, 0);
      expect(ringkas.dana[liburan]!.saldo, 0);
      expect(ringkas.dana[tabungan]!.saldo, 310);
      expect(ringkas.seimbang, isTrue);
      expect((await db.danaPeriode(awal)).first.s('nama'), 'Kegiatan');
    },
  );

  test(
    'migrasi dan pemulihan v1 membawa tipe lama, hari kerja, denda, relasi, dan kunci liburan',
    () async {
      final dir = await Directory.systemTemp.createTemp('pemuda-v1-');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/lama.db';
      final lama = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            for (final sql in skema) {
              if (sql == skemaHariPekerjaan) continue;
              await db.execute(switch (sql) {
                skemaPekerjaan => sql.replaceFirst(
                  'nama TEXT NOT NULL,',
                  'nama TEXT NOT NULL, jenis TEXT NOT NULL,',
                ),
                skemaPesertaPekerjaan =>
                  '''
              CREATE TABLE peserta_pekerjaan(pekerjaan_id INTEGER NOT NULL REFERENCES pekerjaan,
                anggota_id INTEGER NOT NULL REFERENCES anggota, hadir TEXT NOT NULL,
                PRIMARY KEY(pekerjaan_id,anggota_id))
              ''',
                indeksDendaAktif => sql.replaceFirst(
                  'pekerjaan_id,tanggal,anggota_id',
                  'pekerjaan_id,anggota_id',
                ),
                _ when sql.startsWith('CREATE TABLE persentase_periode') =>
                  sql.replaceAll(
                    RegExp(
                      r'^.*(?:terkunci|alokasi_aktif).*\n',
                      multiLine: true,
                    ),
                    '',
                  ),
                _ when sql.startsWith('CREATE TABLE denda') => sql.replaceFirst(
                  ', tanggal TEXT NOT NULL,',
                  ',',
                ),
                _ => sql,
              });
            }
            await db.insert('periode_buku', {
              'id': 1,
              'nama': 'Lama',
              'tanggal_buka': hari,
            });
            for (final e in namaDanaBawaan.entries) {
              await db.insert('dana', {'id': e.key, 'nama': e.value});
              await db.insert('persentase_periode', {
                'periode_id': 1,
                'dana_id': e.key,
                'nama': e.value,
                'basis_poin': danaBawaan[e.key],
              });
            }
            for (final (id, nama) in [(1, 'Ali'), (2, 'Budi')]) {
              await db.insert('anggota', {
                'id': id,
                'nama': nama,
                'aktif': 1,
                'tanggal': hari,
                'no_hp': '',
                'alamat': '',
                'catatan': '',
              });
            }
            await db.insert('pekerjaan', {
              'id': 7,
              'nama': 'Macul',
              'jenis': 'Sawah',
              'pemberi': '',
              'tanggal': hari,
              'nominal': 1000,
              'periode_id': 1,
              'status': 'final',
              'catatan': '',
              'created_at': hari,
            });
            await db.insert('peserta_pekerjaan', {
              'pekerjaan_id': 7,
              'anggota_id': 1,
              'hadir': 'hadir',
            });
            await db.insert('peserta_pekerjaan', {
              'pekerjaan_id': 7,
              'anggota_id': 2,
              'hadir': 'tidakHadir',
            });
            await db.insert('denda', {
              'id': 9,
              'pekerjaan_id': 7,
              'periode_id': 1,
              'anggota_id': 2,
              'nominal': 1000,
              'created_at': hari,
            });
            await db.insert('pembayaran_denda', {
              'sumber_id': 9,
              'periode_id': 1,
              'tanggal': hari,
              'nominal': 250,
              'created_at': hari,
            });
          },
        ),
      );
      await lama.close();
      final upgrade = AppDatabase(factory: databaseFactoryFfi, path: path);
      addTearDown(() async {
        await upgrade.close();
        upgrade.dispose();
      });
      Future<void> cek(AppDatabase tujuan) async {
        expect(
          (await tujuan.baca('SELECT * FROM pekerjaan')).single,
          containsPair('nama', 'Macul'),
        );
        expect(
          (await tujuan.baca('SELECT * FROM pekerjaan')).single,
          isNot(contains('jenis')),
        );
        expect(
          (await tujuan.baca(
            'SELECT tanggal FROM hari_pekerjaan WHERE pekerjaan_id=7',
          )).single.s('tanggal'),
          hari,
        );
        expect(
          (await tujuan.baca(
            'SELECT tanggal FROM peserta_pekerjaan WHERE anggota_id=2',
          )).single.s('tanggal'),
          hari,
        );
        expect(
          (await tujuan.baca(
            'SELECT tanggal FROM denda WHERE id=9',
          )).single.s('tanggal'),
          hari,
        );
        expect(await tujuan.sisaPiutang('denda', 9), 750);
        expect((await tujuan.danaPeriode(1)).first.n('terkunci'), 2);
        expect(await tujuan.baca('PRAGMA foreign_key_check'), isEmpty);
        expect(
          (await tujuan.baca('PRAGMA foreign_keys')).single.values.single,
          1,
        );
      }

      await db.pulihkan(path);
      await cek(db);
      await cek(upgrade);
    },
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

  test('koreksi pekerjaan final v2 tidak menagih denda izin', () async {
    final dir = await Directory.systemTemp.createTemp('pemuda-v2-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/v2.db';
    await buka();
    final a = await anggota('Ali');
    final b = await anggota('Budi');
    final c = await anggota('Cahyo');
    final peserta = {
      a: Kehadiran.hadir,
      b: Kehadiran.tidakHadir,
      c: Kehadiran.izin,
    };
    final id = await pekerjaan(peserta);
    final lama = await buatCadanganV2(path);
    await lama.delete('denda', where: 'anggota_id=?', whereArgs: [c]);
    await lama.close();

    Future<void> koreksi(AppDatabase store) async {
      final p = (await store.baca('SELECT * FROM pekerjaan')).single;
      await store.simpanPekerjaan(
        {...p, 'pemberi': 'Pak Amir'},
        {hari: peserta},
        id: id,
        finalkan: true,
        alasan: 'Perbarui nama pemberi kerja',
      );
      expect(
        (await store.baca('SELECT pemberi FROM pekerjaan')).single.s('pemberi'),
        'Pak Amir',
      );
      expect(
        (await store.baca(
          "SELECT anggota_id FROM denda WHERE status='aktif'",
        )).map((r) => r.n('anggota_id')),
        [b],
      );
    }

    expect(await db.pulihkan(path), isTrue);
    await koreksi(db);
    final upgrade = AppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      sekarang: () => DateTime.parse(hari),
    );
    try {
      await koreksi(upgrade);
    } finally {
      await upgrade.close();
      upgrade.dispose();
    }
  });

  test(
    'upgrade dan impor v2 mempertahankan denda izin yang sudah dibukukan',
    () async {
      final dir = await Directory.systemTemp.createTemp('pemuda-v2-izin-');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/v2.db';
      await buka();
      final a = await anggota('Ali');
      final b = await anggota('Budi');
      final peserta = {a: Kehadiran.hadir, b: Kehadiran.izin};
      final id = await pekerjaan(peserta);
      await (await buatCadanganV2(path)).close();

      Future<void> koreksi(AppDatabase store) async {
        final p = (await store.baca('SELECT * FROM pekerjaan')).single;
        final lama = (await store.baca('SELECT * FROM denda')).single;
        expect(lama.s('nama_pekerjaan'), 'Macul');
        expect(lama.s('pemberi'), 'Pak Amir');
        expect(lama.s('kehadiran'), 'izin');
        expect(lama.n('jumlah_hadir'), 1);
        await store.simpanPekerjaan(
          {...p, 'pemberi': 'Pak Yanto'},
          {hari: peserta},
          id: id,
          finalkan: true,
          alasan: 'Perbarui nama pemberi kerja',
        );
        final denda = (await store.baca(
          "SELECT anggota_id,nominal FROM denda WHERE status='aktif'",
        )).single;
        expect(denda.n('anggota_id'), b);
        expect(denda.n('nominal'), 10000000);
      }

      expect(await db.pulihkan(path), isTrue);
      await koreksi(db);
      final upgrade = AppDatabase(
        factory: databaseFactoryFfi,
        path: path,
        sekarang: () => DateTime.parse(hari),
      );
      addTearDown(() async {
        await upgrade.close();
        upgrade.dispose();
      });
      await koreksi(upgrade);
    },
  );

  test(
    'izin dan alpa didenda, sakit bebas; pembatalan menunggu pembayaran dibatalkan',
    () async {
      final periode = await buka();
      final a = await anggota('Ali');
      final b = await anggota('Budi');
      final c = await anggota('Cahyo');
      final d = await anggota('Dani');
      final p = await pekerjaan({
        a: Kehadiran.hadir,
        b: Kehadiran.tidakHadir,
        c: Kehadiran.izin,
        d: Kehadiran.sakit,
      });
      final daftarDenda = await db.baca(
        'SELECT * FROM denda ORDER BY anggota_id',
      );
      expect(daftarDenda.map((r) => r.n('anggota_id')), [b, c]);
      expect(daftarDenda.map((r) => r.n('nominal')), [10000000, 10000000]);
      final denda = daftarDenda.first;
      expect(denda.n('anggota_id'), b);
      expect(denda.n('nominal'), 10000000);
      final bayar = await db.terima('denda', denda.n('id'), hari, 10);
      await expectLater(db.batalkan('pekerjaan', p, 'Salah'), throwsStateError);
      await db.batalkan('pembayaran_denda', bayar, 'Salah');
      await db.batalkan('pekerjaan', p, 'Salah');
      expect((await db.ringkasan(periode)).tercatat, 0);
      expect((await db.baca('SELECT * FROM denda')).map((r) => r.s('status')), [
        'batal',
        'batal',
      ]);
      expect(
        await db.baca("SELECT * FROM log_audit WHERE aksi='batal'"),
        hasLength(4),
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
        '2026-10-03': {a: Kehadiran.hadir},
      }, finalkan: true);
      final receipt = await db.terima('upah', p, '2026-10-05', 3000000);
      await db.terima('upah', p, '2026-10-07', 500000, hapus: 'Tidak tertagih');
      Future<int> koreksi(String tanggal) => db.simpanPekerjaan(
        {...data, 'tanggal': tanggal},
        {
          tanggal: {a: Kehadiran.hadir},
        },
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
        {
          '2026-10-08': {
            a: Kehadiran.hadir,
            b: Kehadiran.hadir,
            c: Kehadiran.tidakHadir,
          },
        },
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
