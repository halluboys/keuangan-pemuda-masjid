import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../keuangan/hitung.dart';
import 'skema.dart';

typedef Baris = Map<String, Object?>;

extension NilaiBaris on Baris {
  int n(String k) => this[k] as int? ?? 0;
  String s(String k) => this[k] as String? ?? '';
}

Map<String, int> rekapPiutang(Iterable<Baris> piutang) {
  final hasil = {'upah': 0, 'denda': 0};
  for (final r in piutang) {
    final jenis = r.s('jenis');
    hasil[jenis] = (hasil[jenis] ?? 0) + r.n('sisa');
  }
  return hasil;
}

const labelPiutang = {
  'upah': 'Piutang pemberi kerja',
  'denda': 'Denda anggota',
  'pinjaman': 'Pinjaman belum kembali',
};

const namaPekerjaanDenda =
    "COALESCE(d.nama_pekerjaan,'Nama pekerjaan tidak tercatat')";
const _rincianHariDenda =
    'd.pemberi,d.upah,d.hari_ke,d.jumlah_hari,d.jumlah_hadir,d.kehadiran';

String tanggalIso(DateTime tanggal) =>
    tanggal.toIso8601String().split('T').first;

class AppDatabase extends ChangeNotifier {
  AppDatabase({
    DatabaseFactory? factory,
    String? path,
    DateTime Function()? sekarang,
  }) : _factory = factory ?? databaseFactory,
       _path = path,
       _sekarang = sekarang ?? DateTime.now;

  final DatabaseFactory _factory;
  final String? _path;
  final DateTime Function() _sekarang;
  Future<Database>? _connection;
  static const versi = 7;
  static const _kolomVersiDenda =
      'ALTER TABLE pekerjaan ADD COLUMN versi_denda INTEGER NOT NULL DEFAULT 1 CHECK(versi_denda IN (1,2))';
  static const _versiDendaDariCatatan = '''
    UPDATE pekerjaan SET versi_denda=2
    WHERE versi_denda=1 AND status='final' AND EXISTS (
      SELECT 1 FROM denda d JOIN peserta_pekerjaan s
        ON s.pekerjaan_id=d.pekerjaan_id AND s.tanggal=d.tanggal AND s.anggota_id=d.anggota_id
      WHERE d.pekerjaan_id=pekerjaan.id AND d.status='aktif' AND s.hadir='izin'
    )
  ''';
  static const _kolomRincianDenda = [
    'nama_pekerjaan TEXT',
    'pemberi TEXT',
    'upah INTEGER',
    'hari_ke INTEGER',
    'jumlah_hari INTEGER',
    'jumlah_hadir INTEGER',
    'kehadiran TEXT',
  ];
  static const _isiRincianDendaAktif = '''
    UPDATE denda SET
      nama_pekerjaan=(SELECT p.nama FROM pekerjaan p WHERE p.id=denda.pekerjaan_id),
      pemberi=(SELECT p.pemberi FROM pekerjaan p WHERE p.id=denda.pekerjaan_id),
      upah=(SELECT p.nominal FROM pekerjaan p WHERE p.id=denda.pekerjaan_id),
      hari_ke=(SELECT COUNT(*) FROM hari_pekerjaan h
        WHERE h.pekerjaan_id=denda.pekerjaan_id AND h.tanggal<=denda.tanggal),
      jumlah_hari=(SELECT COUNT(*) FROM hari_pekerjaan h WHERE h.pekerjaan_id=denda.pekerjaan_id),
      jumlah_hadir=(SELECT COUNT(*) FROM peserta_pekerjaan s
        WHERE s.pekerjaan_id=denda.pekerjaan_id AND s.tanggal=denda.tanggal AND s.hadir='hadir'),
      kehadiran=(SELECT s.hadir FROM peserta_pekerjaan s
        WHERE s.pekerjaan_id=denda.pekerjaan_id AND s.tanggal=denda.tanggal AND s.anggota_id=denda.anggota_id)
    WHERE nama_pekerjaan IS NULL AND status='aktif'
  ''';
  static const _bebas = 0;
  static const _setelahTutup = 1;
  static const _liburanLama = 2;
  static const _transaksi = {
    'pekerjaan',
    'denda',
    'penerimaan_upah',
    'pembayaran_denda',
    'pengeluaran',
    'pemasukan_lain',
    'pemindahan_dana',
    'penghapusan_piutang',
    'saldo_awal',
    'pinjaman',
    'pengembalian_pinjaman',
  };

  Future<Database> get _db => _connection ??= _buka();
  Future<Database> _buka({
    bool singleInstance = true,
  }) async => _factory.openDatabase(
    _path ?? p.join(await _factory.getDatabasesPath(), 'pemuda_masjid.db'),
    options: OpenDatabaseOptions(
      singleInstance: singleInstance,
      version: versi,
      onConfigure: (db) async {
        if (await db.getVersion() != 1) {
          await db.execute('PRAGMA foreign_keys = ON');
        }
        await db.rawQuery('PRAGMA journal_mode = WAL');
      },
      onOpen: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        for (final sql in [...skema, ...skemaSaldoAwal, ...skemaPinjaman]) {
          await db.execute(sql);
        }
        await db.execute(_kolomVersiDenda);
        for (final kolom in _kolomRincianDenda) {
          await db.execute('ALTER TABLE denda ADD COLUMN $kolom');
        }
        for (final e in namaDanaBawaan.entries) {
          await db.insert('dana', {'id': e.key, 'nama': e.value});
        }
        for (final e in kategoriBawaan.entries) {
          await db.insert('kategori_pengeluaran', {
            'nama': e.key,
            'dana_id': e.value,
          });
        }
      },
      onUpgrade: (db, lama, _) async {
        if (lama < 2) {
          await db.execute(
            'ALTER TABLE persentase_periode ADD COLUMN terkunci INTEGER NOT NULL DEFAULT 0 CHECK(terkunci IN (0,1,2))',
          );
          await db.execute(
            'ALTER TABLE persentase_periode ADD COLUMN alokasi_aktif INTEGER NOT NULL DEFAULT 1 CHECK(alokasi_aktif IN (0,1))',
          );
          await db.update(
            'persentase_periode',
            {'terkunci': _liburanLama},
            where: 'dana_id=?',
            whereArgs: [danaKegiatan],
          );
          await db.execute(
            skemaPekerjaan.replaceFirst('pekerjaan(', 'pekerjaan_baru('),
          );
          const kolom =
              'id,kode,periode_id,nama,pemberi,tanggal,nominal,status,catatan,created_at,updated_at,dibatalkan_at,alasan_batal';
          await db.execute(
            'INSERT INTO pekerjaan_baru ($kolom) SELECT $kolom FROM pekerjaan',
          );
          await db.execute('DROP TABLE pekerjaan');
          await db.execute('ALTER TABLE pekerjaan_baru RENAME TO pekerjaan');
          await db.execute(skemaHariPekerjaan);
          await db.execute(
            'INSERT INTO hari_pekerjaan SELECT id,tanggal FROM pekerjaan',
          );
          await db.execute(
            'ALTER TABLE peserta_pekerjaan RENAME TO peserta_pekerjaan_lama',
          );
          await db.execute(skemaPesertaPekerjaan);
          await db.execute('''
            INSERT INTO peserta_pekerjaan(pekerjaan_id,tanggal,anggota_id,hadir)
            SELECT s.pekerjaan_id,p.tanggal,s.anggota_id,s.hadir
            FROM peserta_pekerjaan_lama s JOIN pekerjaan p ON p.id=s.pekerjaan_id
          ''');
          await db.execute('DROP TABLE peserta_pekerjaan_lama');
          await db.execute(
            "ALTER TABLE denda ADD COLUMN tanggal TEXT NOT NULL DEFAULT ''",
          );
          await db.execute(
            'UPDATE denda SET tanggal=(SELECT p.tanggal FROM pekerjaan p WHERE p.id=denda.pekerjaan_id)',
          );
          await db.execute('DROP INDEX satu_denda_aktif');
          await db.execute(indeksDendaAktif);
          if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
            throw StateError('Hubungan data pembukuan tidak sah.');
          }
        }
        if (lama < 3) await db.execute(_kolomVersiDenda);
        if (lama < 4) {
          await db.execute(_versiDendaDariCatatan);
          for (final kolom in _kolomRincianDenda) {
            await db.execute('ALTER TABLE denda ADD COLUMN $kolom');
          }
          await db.execute(_isiRincianDendaAktif);
        }
        if (lama < 5) {
          for (final sql in skemaSaldoAwal) {
            await db.execute(sql);
          }
        }
        if (lama < 6) {
          for (final sql in skemaPinjaman) {
            await db.execute(sql);
          }
        } else if (lama < 7) {
          await db.execute(
            'ALTER TABLE pengembalian_pinjaman RENAME TO pengembalian_pinjaman_lama',
          );
          await db.execute(skemaPinjaman[1]);
          await db.execute(
            'INSERT INTO pengembalian_pinjaman SELECT * FROM pengembalian_pinjaman_lama',
          );
          await db.execute('DROP TABLE pengembalian_pinjaman_lama');
          await db.execute(skemaPinjaman[2]);
        }
      },
    ),
  );

  Future<void> close() async {
    await (await _connection)?.close();
    _connection = null;
  }

  Future<List<Baris>> baca(String sql, [List<Object?> arg = const []]) async =>
      (await _db).rawQuery(sql, arg);

  Future<T> _ubah<T>(Future<T> Function(Transaction) f) async {
    final value = await (await _db).transaction(f);
    notifyListeners();
    return value;
  }

  String get hariIni => tanggalIso(_sekarang());
  String get _waktu => _sekarang().toUtc().toIso8601String();

  Future<Baris?> bukuAktif([DatabaseExecutor? executor]) async {
    final db = executor ?? await _db;
    return (await db.query(
      'periode_buku',
      where: 'tanggal_tutup IS NULL',
    )).firstOrNull;
  }

  Future<Baris> _baris(DatabaseExecutor db, String tabel, int id) async =>
      (await db.query(tabel, where: 'id=?', whereArgs: [id])).single;

  Future<Baris> _buku(DatabaseExecutor db, [int? id]) async {
    final buka = await bukuAktif(db);
    if (buka == null || (id != null && buka.n('id') != id)) {
      throw StateError(
        'Perubahan ini membutuhkan periode buku yang masih buka.',
      );
    }
    return buka;
  }

  void _tanggal(String tanggal, {String awal = ''}) {
    final parsed = DateTime.tryParse(tanggal);
    if (parsed == null ||
        tanggalIso(parsed) != tanggal ||
        tanggal.compareTo(awal) < 0 ||
        tanggal.compareTo(hariIni) > 0) {
      throw StateError(
        'Tanggal tidak sah atau di luar periode yang diizinkan.',
      );
    }
  }

  void _nominal(int nominal) {
    if (nominal <= 0) throw StateError('Nominal harus lebih dari nol.');
  }

  String _isi(String nilai, String nama) {
    if (nilai.trim().isEmpty) throw StateError('$nama wajib diisi.');
    return nilai.trim();
  }

  Future<void> _audit(
    DatabaseExecutor db,
    String tabel,
    int id,
    String aksi, {
    Object? lama,
    Object? baru,
    String? alasan,
  }) async {
    Object? tanpaFoto(Object? data) => switch (data) {
      Uint8List() => '[foto]',
      Map<String, Object?>() => data.map(
        (key, value) => MapEntry(key, tanpaFoto(value)),
      ),
      List<Object?>() => data.map(tanpaFoto).toList(),
      _ => data,
    };
    String? encode(Object? data) =>
        data == null ? null : jsonEncode(tanpaFoto(data));
    await db.insert('log_audit', {
      'waktu': _waktu,
      'tabel': tabel,
      'data_id': id,
      'aksi': aksi,
      'data_lama': encode(lama),
      'data_baru': encode(baru),
      'alasan': alasan,
    });
  }

  Future<int> _transaksiBaru(Transaction db, String tabel, Baris nilai) async {
    final id = await db.insert(tabel, {...nilai, 'created_at': _waktu});
    await db.update(
      tabel,
      {'kode': '${tabel.toUpperCase()}-$id'},
      where: 'id=?',
      whereArgs: [id],
    );
    await _audit(db, tabel, id, 'buat', baru: await _baris(db, tabel, id));
    return id;
  }

  Future<String> bacaTema() async =>
      (await baca(
        "SELECT nilai FROM pengaturan WHERE kunci='tema'",
      )).firstOrNull?.s('nilai') ??
      '';

  Future<void> simpanTema(String nilai) => _ubah((db) async {
    await db.insert('pengaturan', {
      'kunci': 'tema',
      'nilai': nilai,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  Future<String> cadanganTerakhir() async =>
      (await baca(
        "SELECT nilai FROM pengaturan WHERE kunci='ekspor_cadangan'",
      )).firstOrNull?.s('nilai') ??
      '';

  int? usiaCadangan(String tanggal) {
    final terakhir = DateTime.tryParse('${tanggal}T00:00:00Z');
    if (terakhir == null) return null;
    return DateTime.parse('${hariIni}T00:00:00Z').difference(terakhir).inDays;
  }

  bool perluCadangan(String tanggal) => (usiaCadangan(tanggal) ?? 8) > 7;

  Future<void> tandaiEksporCadangan() => _ubah((db) async {
    await db.insert('pengaturan', {
      'kunci': 'ekspor_cadangan',
      'nilai': hariIni,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  Future<void> simpanOrganisasi(String nama, String alamat, Uint8List? foto) =>
      _ubah((db) async {
        final nilai = {
          'kunci': 'organisasi',
          'nilai': jsonEncode({
            'nama': _isi(nama, 'Nama organisasi'),
            'alamat': alamat.trim(),
          }),
          'foto': foto,
        };
        await db.insert(
          'pengaturan',
          nilai,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      });

  Future<int> bukaBuku(
    String nama,
    String tanggal,
    Map<int, int> persentase,
    Map<int, String> namaDana, {
    Set<int>? terkunci,
    Map<int, int> saldoAwalPerDana = const {},
  }) => _ubah((db) async {
    if (await bukuAktif(db) != null) {
      throw StateError('Masih ada buku yang terbuka.');
    }
    final sebelumnya = (await db.query(
      'periode_buku',
      orderBy: 'id DESC',
      limit: 1,
    )).firstOrNull;
    _tanggal(tanggal);
    if (sebelumnya != null && saldoAwalPerDana.values.any((v) => v != 0)) {
      throw StateError(
        'Saldo lama buku baru berasal dari penutupan buku sebelumnya.',
      );
    }
    if (sebelumnya != null &&
        tanggal.compareTo(sebelumnya.s('tanggal_tutup')) < 0) {
      throw StateError(
        'Tanggal buka tidak boleh mendahului penutupan buku sebelumnya.',
      );
    }
    alokasiDana(0, persentase);
    final danaLama = sebelumnya == null
        ? <Baris>[]
        : await db.query(
            'persentase_periode',
            where: 'periode_id=?',
            whereArgs: [sebelumnya.n('id')],
          );
    final id = await db.insert('periode_buku', {
      'nama': _isi(nama, 'Nama periode'),
      'tanggal_buka': tanggal,
    });
    final idDana = <int, int>{};
    for (final e in persentase.entries) {
      final label = _isi(namaDana[e.key] ?? '', 'Nama dana');
      final dana = e.key <= 0
          ? await db.insert('dana', {'nama': label})
          : e.key;
      idDana[e.key] = dana;
      if (e.key > 0) {
        await db.update(
          'dana',
          {'nama': label},
          where: 'id=?',
          whereArgs: [dana],
        );
      }
      await db.insert('persentase_periode', {
        'periode_id': id,
        'dana_id': dana,
        'nama': label,
        'basis_poin': e.value,
        'terkunci': terkunci == null && e.key == danaKegiatan
            ? _liburanLama
            : (terkunci?.contains(e.key) ?? false)
            ? _setelahTutup
            : _bebas,
      });
    }
    for (final d in danaLama.where(
      (d) => !persentase.containsKey(d.n('dana_id')),
    )) {
      await db.insert('persentase_periode', {
        ...d,
        'periode_id': id,
        'basis_poin': 0,
        'alokasi_aktif': 0,
      });
    }
    for (final tabel in [
      'penerimaan_upah',
      'pembayaran_denda',
      'pengembalian_pinjaman',
    ]) {
      await db.update(tabel, {'periode_id': id}, where: 'periode_id IS NULL');
    }
    await _audit(
      db,
      'periode_buku',
      id,
      'buka buku',
      baru: await _baris(db, 'periode_buku', id),
    );
    if (saldoAwalPerDana.keys.any((id) => !idDana.containsKey(id))) {
      throw StateError('Dana saldo awal tidak aktif pada buku ini.');
    }
    await _simpanSaldoAwal(
      db,
      id,
      tanggal,
      saldoAwalPerDana.map((k, v) => MapEntry(idDana[k]!, v)),
    );
    return id;
  });

  Future<int?> _simpanSaldoAwal(
    Transaction db,
    int periode,
    String tanggal,
    Map<int, int> perDana,
  ) async {
    if (perDana.isEmpty) return null;
    final persentase = await _persentase(db, periode);
    if (perDana.entries.any(
      (e) => !persentase.containsKey(e.key) || e.value < 0,
    )) {
      throw StateError(
        'Saldo lama harus berupa nominal positif atau nol pada dana yang aktif.',
      );
    }
    final nominal = jumlah(perDana.values);
    if (nominal == 0) return null;
    final id = await _transaksiBaru(db, 'saldo_awal', {
      'periode_id': periode,
      'tanggal': tanggal,
      'nominal': nominal,
    });
    for (final e in perDana.entries.where((e) => e.value > 0)) {
      await db.insert('rincian_saldo_awal', {
        'saldo_awal_id': id,
        'periode_id': periode,
        'dana_id': e.key,
        'nominal': e.value,
      });
    }
    return id;
  }

  Future<void> koreksiSaldoAwal(
    int periode,
    Map<int, int> perDana,
    String alasan, {
    int? idSaldo,
  }) => _ubah((db) async {
    final buku = await _buku(db, periode);
    final lama = (await db.query(
      'saldo_awal',
      where: "periode_id=? AND status='aktif'",
      whereArgs: [periode],
    )).firstOrNull;
    if (lama?.n('id') != idSaldo) {
      throw StateError('Saldo lama sudah berubah. Buka ulang formulir.');
    }
    if (lama == null &&
        (await db.query(
          'periode_buku',
          columns: ['id'],
          where: 'id<?',
          whereArgs: [periode],
          limit: 1,
        )).isNotEmpty) {
      throw StateError('Saldo lama berasal dari penutupan buku sebelumnya.');
    }
    alasan = _isi(alasan, 'Alasan koreksi');
    if (!perDana.values.any((v) => v > 0)) {
      throw StateError(
        lama == null
            ? 'Isi saldo lama pada setidaknya satu dana.'
            : 'Gunakan Batalkan saldo lama jika semua nominalnya nol.',
      );
    }
    final saldoLama = await _saldoAwalDana(db, periode);
    if (lama != null) await _tandaiBatal(db, 'saldo_awal', lama, alasan);
    final id = (await _simpanSaldoAwal(
      db,
      periode,
      lama?.s('tanggal') ?? buku.s('tanggal_buka'),
      perDana,
    ))!;
    final saldoBaru = await _saldoAwalDana(db, periode);
    final dana =
        (await db.query(
          'persentase_periode',
          columns: ['dana_id', 'nama'],
          where: 'periode_id=?',
          whereArgs: [periode],
          orderBy: 'dana_id',
        )).where(
          (d) =>
              saldoLama.containsKey(d.n('dana_id')) ||
              saldoBaru.containsKey(d.n('dana_id')),
        );
    Baris rincian(Map<int, int> saldo) => {
      'nominal': jumlah(saldo.values),
      'per_dana': [
        for (final d in dana) {...d, 'nominal': saldo[d.n('dana_id')] ?? 0},
      ],
    };
    await _audit(
      db,
      'saldo_awal',
      id,
      lama == null ? 'tambah saldo lama' : 'koreksi saldo lama',
      lama: rincian(saldoLama),
      baru: rincian(saldoBaru),
      alasan: alasan,
    );
  });

  Future<Baris?> saldoAwalAktif(int periode) async => (await baca(
    "SELECT * FROM saldo_awal WHERE periode_id=? AND status='aktif'",
    [periode],
  )).firstOrNull;

  Future<Map<int, int>> saldoAwalDana(int periode) async =>
      _saldoAwalDana(await _db, periode);

  Future<Map<int, int>> _saldoAwalDana(
    DatabaseExecutor db,
    int periode,
  ) async => {
    for (final r in await db.rawQuery(
      '''
      SELECT d.dana_id,d.nominal FROM rincian_saldo_awal d
      JOIN saldo_awal s ON s.id=d.saldo_awal_id
      WHERE s.periode_id=? AND s.status='aktif'
      ''',
      [periode],
    ))
      r.n('dana_id'): r.n('nominal'),
  };

  Future<int> simpanAnggota(Baris nilai, [int? id]) => _ubah((db) async {
    _tanggal(nilai.s('tanggal'));
    final data = {
      'nama': _isi(nilai.s('nama'), 'Nama anggota'),
      for (final k in ['no_hp', 'alamat', 'tanggal', 'catatan'])
        k: nilai.s(k).trim(),
      'aktif': nilai.n('aktif'),
    };
    final lama = id == null ? null : await _baris(db, 'anggota', id);
    final pk = id ?? await db.insert('anggota', data);
    if (id == null) {
      await db.update(
        'anggota',
        {'kode': 'PM-${pk.toString().padLeft(4, '0')}'},
        where: 'id=?',
        whereArgs: [pk],
      );
    } else {
      await db.update('anggota', data, where: 'id=?', whereArgs: [pk]);
    }
    await _audit(
      db,
      'anggota',
      pk,
      id == null ? 'buat' : 'ubah',
      lama: lama,
      baru: await _baris(db, 'anggota', pk),
    );
    return pk;
  });

  Future<int> simpanPekerjaan(
    Baris nilai,
    Map<String, Map<int, Kehadiran>> hariKerja, {
    int? id,
    bool finalkan = false,
    String alasan = '',
  }) => _ubah(
    (db) => _simpanPekerjaan(
      db,
      nilai,
      hariKerja,
      id: id,
      finalkan: finalkan,
      alasan: alasan,
    ),
  );

  Future<int> _simpanPekerjaan(
    Transaction db,
    Baris nilai,
    Map<String, Map<int, Kehadiran>> hariKerja, {
    int? id,
    bool finalkan = false,
    String alasan = '',
  }) async {
    final lama = id == null ? null : await _baris(db, 'pekerjaan', id);
    final buku = await _buku(db, lama?['periode_id'] as int?);
    final upah = nilai.n('nominal');
    _nominal(upah);
    if (hariKerja.isEmpty) {
      throw StateError('Tambahkan setidaknya satu hari kerja.');
    }
    final tanggal = hariKerja.keys.toList()..sort();
    for (final hari in tanggal) {
      _tanggal(hari, awal: buku.s('tanggal_buka'));
    }
    final versiDenda = lama?.s('status') == 'final'
        ? lama!.n('versi_denda')
        : 2;
    final denda = finalkan
        ? hitungDendaPesertaHarian(upah, [
            for (final hari in tanggal) hariKerja[hari]!,
          ], dendaIzin: versiDenda == 2)
        : const <Map<int, int>>[];
    if (lama?.s('status') == 'batal') {
      throw StateError('Pekerjaan sudah dibatalkan.');
    }
    if (lama?.s('status') == 'final') {
      if (!finalkan) {
        throw StateError(
          'Pekerjaan yang sudah selesai tidak bisa dibuka kembali.',
        );
      }
      _isi(alasan, 'Alasan koreksi');
      final terselesaikan = await _diselesaikan(db, 'upah', id!);
      if (terselesaikan > upah) {
        throw StateError(
          'Batalkan penerimaan atau penghapusan terkait terlebih dahulu.',
        );
      }
      final tanggalPelunasan = (await db.rawQuery(
        """SELECT MIN(tanggal) tanggal FROM (
        SELECT tanggal FROM penerimaan_upah WHERE sumber_id=? AND status='aktif'
        UNION ALL SELECT tanggal FROM penghapusan_piutang
        WHERE jenis='upah' AND sumber_id=? AND status='aktif')""",
        [id, id],
      )).single.s('tanggal');
      if (tanggalPelunasan.isNotEmpty &&
          tanggal.first.compareTo(tanggalPelunasan) > 0) {
        throw StateError(
          'Tanggal pekerjaan tidak boleh melewati tanggal penerimaan atau penghapusan upah.',
        );
      }
      await _batalDendaPekerjaan(db, id, alasan);
    }
    final data = {
      'periode_id': buku.n('id'),
      'nama': _isi(nilai.s('nama'), 'Nama pekerjaan'),
      for (final k in ['pemberi', 'catatan']) k: nilai.s(k).trim(),
      'tanggal': tanggal.first,
      'nominal': upah,
      'status': finalkan ? 'final' : 'draf',
      'versi_denda': versiDenda,
    };
    final pk = id ?? await _transaksiBaru(db, 'pekerjaan', data);
    final pesertaAudit = {
      for (final hari in tanggal)
        hari: hariKerja[hari]!.map((k, v) => MapEntry('$k', v.name)),
    };
    if (id != null) {
      final lamaPeserta = await db.query(
        'peserta_pekerjaan',
        where: 'pekerjaan_id=?',
        whereArgs: [id],
      );
      final lamaHari = await db.query(
        'hari_pekerjaan',
        where: 'pekerjaan_id=?',
        whereArgs: [id],
      );
      await db.update(
        'pekerjaan',
        {...data, 'updated_at': _waktu},
        where: 'id=?',
        whereArgs: [id],
      );
      await db.delete(
        'peserta_pekerjaan',
        where: 'pekerjaan_id=?',
        whereArgs: [id],
      );
      await db.delete(
        'hari_pekerjaan',
        where: 'pekerjaan_id=?',
        whereArgs: [id],
      );
      await _audit(
        db,
        'pekerjaan',
        pk,
        'ubah',
        lama: {...?lama, 'hari': lamaHari, 'peserta': lamaPeserta},
        baru: {...data, 'peserta': pesertaAudit},
        alasan: alasan,
      );
    }
    for (final (index, hari) in tanggal.indexed) {
      await db.insert('hari_pekerjaan', {'pekerjaan_id': pk, 'tanggal': hari});
      final pesertaHari = hariKerja[hari]!;
      final hadir = pesertaHari.values
          .where((s) => s == Kehadiran.hadir)
          .length;
      for (final e in pesertaHari.entries) {
        await db.insert('peserta_pekerjaan', {
          'pekerjaan_id': pk,
          'tanggal': hari,
          'anggota_id': e.key,
          'hadir': e.value.name,
        });
        if (finalkan && denda[index][e.key] != null) {
          await _transaksiBaru(db, 'denda', {
            'pekerjaan_id': pk,
            'tanggal': hari,
            'anggota_id': e.key,
            'periode_id': buku.n('id'),
            'nominal': denda[index][e.key],
            'nama_pekerjaan': data['nama'],
            'pemberi': data['pemberi'],
            'upah': upah,
            'hari_ke': index + 1,
            'jumlah_hari': tanggal.length,
            'jumlah_hadir': hadir,
            'kehadiran': e.value.name,
          });
        }
      }
    }
    if (finalkan) {
      await _audit(
        db,
        'pekerjaan',
        pk,
        'finalkan',
        baru: {...data, 'peserta': pesertaAudit},
        alasan: alasan,
      );
    }
    return pk;
  }

  Future<void> _ubahDrafPekerjaan(
    int id,
    void Function(Map<String, Map<int, Kehadiran>>) ubah, {
    bool finalkan = false,
  }) => _ubah((db) async {
    final pekerjaan = await _baris(db, 'pekerjaan', id);
    if (pekerjaan.s('status') != 'draf') {
      throw StateError(
        'Kehadiran hanya bisa diubah langsung pada pekerjaan yang masih berjalan.',
      );
    }
    final hari = {
      for (final h in await db.query(
        'hari_pekerjaan',
        where: 'pekerjaan_id=?',
        whereArgs: [id],
      ))
        h.s('tanggal'): <int, Kehadiran>{},
    };
    for (final p in await db.query(
      'peserta_pekerjaan',
      where: 'pekerjaan_id=?',
      whereArgs: [id],
    )) {
      hari[p.s('tanggal')]![p.n('anggota_id')] = Kehadiran.values.byName(
        p.s('hadir'),
      );
    }
    ubah(hari);
    await _simpanPekerjaan(db, pekerjaan, hari, id: id, finalkan: finalkan);
  });

  Future<void> simpanHariDraf(
    int id,
    String tanggal,
    Map<int, Kehadiran> peserta, {
    String? tanggalAwal,
  }) => _ubahDrafPekerjaan(id, (hari) {
    if (tanggalAwal != null && hari.remove(tanggalAwal) == null) {
      throw StateError(
        'Hari kerja sudah berubah. Buka kembali rincian pekerjaan.',
      );
    }
    if (hari.containsKey(tanggal)) {
      throw StateError('Tanggal sudah digunakan oleh hari kerja lain.');
    }
    hari[tanggal] = peserta;
  });

  Future<void> selesaikanDraf(int id) =>
      _ubahDrafPekerjaan(id, (_) {}, finalkan: true);

  String _sumber(String jenis) => switch (jenis) {
    'upah' => 'pekerjaan',
    'denda' => 'denda',
    _ => throw ArgumentError.value(jenis),
  };

  String _penerimaan(String jenis) =>
      jenis == 'upah' ? 'penerimaan_upah' : 'pembayaran_denda';

  Future<int> _sum(
    DatabaseExecutor db,
    String sql, [
    List<Object?> arg = const [],
  ]) async => (await db.rawQuery(sql, arg)).single.values.single as int;

  Future<({int dibayar, int dihapus})> _rincianPelunasan(
    DatabaseExecutor db,
    String jenis,
    int id, {
    String? hingga,
  }) async {
    final batas = hingga == null ? '' : ' AND tanggal<=?';
    return (
      dibayar: await _sum(
        db,
        "SELECT COALESCE(SUM(nominal),0) FROM ${_penerimaan(jenis)} WHERE sumber_id=? AND status='aktif'$batas",
        [id, if (hingga != null) hingga],
      ),
      dihapus: await _sum(
        db,
        "SELECT COALESCE(SUM(nominal),0) FROM penghapusan_piutang WHERE jenis=? AND sumber_id=? AND status='aktif'$batas",
        [jenis, id, if (hingga != null) hingga],
      ),
    );
  }

  Future<int> _diselesaikan(DatabaseExecutor db, String jenis, int id) async {
    final (:dibayar, :dihapus) = await _rincianPelunasan(db, jenis, id);
    return dibayar + dihapus;
  }

  Future<int> sisaPiutang(String jenis, int id) async {
    final db = await _db;
    return (await _baris(db, _sumber(jenis), id)).n('nominal') -
        await _diselesaikan(db, jenis, id);
  }

  Future<int> terima(
    String jenis,
    int id,
    String tanggal,
    int nominal, {
    String? hapus,
  }) => _ubah((db) async {
    final sumber = await _baris(db, _sumber(jenis), id);
    if (sumber.s('status') != (jenis == 'upah' ? 'final' : 'aktif')) {
      throw StateError('Piutang tidak aktif.');
    }
    final buku = hapus == null ? await bukuAktif(db) : await _buku(db);
    final tutupTerakhir = buku != null
        ? ''
        : (await db.rawQuery(
            'SELECT MAX(tanggal_tutup) tanggal FROM periode_buku',
          )).single.s('tanggal');
    final asal = await _baris(db, 'periode_buku', sumber.n('periode_id'));
    final awal = [
      sumber.s('tanggal'),
      if (buku != null) buku.s('tanggal_buka'),
      if (buku == null) tutupTerakhir,
      if (buku?.n('id') != asal.n('id')) asal.s('tanggal_tutup'),
    ]..sort();
    _tanggal(tanggal, awal: awal.last);
    _nominal(nominal);
    if (nominal > sumber.n('nominal') - await _diselesaikan(db, jenis, id)) {
      throw StateError('Nominal melebihi sisa piutang.');
    }
    return _transaksiBaru(
      db,
      hapus == null ? _penerimaan(jenis) : 'penghapusan_piutang',
      {
        'sumber_id': id,
        'periode_id': buku?['id'],
        'tanggal': tanggal,
        'nominal': nominal,
        if (hapus != null) 'alasan': _isi(hapus, 'Alasan'),
        if (hapus != null) 'jenis': jenis,
      },
    );
  });

  Future<void> _batalDendaPekerjaan(
    Transaction db,
    int id,
    String alasan,
  ) async {
    for (final denda in await db.query(
      'denda',
      where: "pekerjaan_id=? AND status='aktif'",
      whereArgs: [id],
    )) {
      if (await _diselesaikan(db, 'denda', denda.n('id')) > 0) {
        throw StateError(
          'Batalkan pembayaran atau penghapusan denda terkait terlebih dahulu.',
        );
      }
      await _tandaiBatal(db, 'denda', denda, alasan);
    }
  }

  Future<void> _tandaiBatal(
    Transaction db,
    String tabel,
    Baris lama,
    String alasan,
  ) async {
    final data = {
      'status': 'batal',
      'dibatalkan_at': _waktu,
      'alasan_batal': alasan,
    };
    await db.update(tabel, data, where: 'id=?', whereArgs: [lama.n('id')]);
    await _audit(
      db,
      tabel,
      lama.n('id'),
      'batal',
      lama: lama,
      baru: {...lama, ...data},
      alasan: alasan,
    );
  }

  Future<void> batalkan(String tabel, int id, String alasan) => _ubah((
    db,
  ) async {
    if (!_transaksi.contains(tabel) || tabel == 'denda') {
      throw ArgumentError.value(tabel);
    }
    final lama = await _baris(db, tabel, id);
    if (lama.s('status') == 'batal') {
      throw StateError('Transaksi sudah dibatalkan.');
    }
    if (lama['periode_id'] != null) await _buku(db, lama.n('periode_id'));
    _isi(alasan, 'Alasan pembatalan');
    if (tabel == 'pekerjaan') {
      if (await _diselesaikan(db, 'upah', id) > 0) {
        throw StateError(
          'Batalkan penerimaan atau penghapusan upah terkait terlebih dahulu.',
        );
      }
      await _batalDendaPekerjaan(db, id, alasan);
    }
    if (tabel == 'pinjaman' && await _pengembalianPinjaman(db, id) > 0) {
      throw StateError('Batalkan cicilan terkait terlebih dahulu.');
    }
    await _tandaiBatal(db, tabel, lama, alasan);
  });

  Future<int> catatPinjaman({
    required int periode,
    required String nama,
    int? anggota,
    required int dana,
    required String tanggal,
    required int nominal,
    required String catatan,
  }) => _ubah((db) async {
    final buku = await _buku(db, periode);
    _tanggal(tanggal, awal: buku.s('tanggal_buka'));
    _nominal(nominal);
    await _cekSumberDana(db, periode, dana, nominal);
    return _transaksiBaru(db, 'pinjaman', {
      'periode_id': periode,
      'anggota_id': anggota,
      'nama': _isi(
        anggota == null
            ? nama
            : (await _baris(db, 'anggota', anggota)).s('nama'),
        'Nama peminjam',
      ),
      'dana_id': dana,
      'tanggal': tanggal,
      'nominal': nominal,
      'catatan': catatan.trim(),
    });
  });

  Future<int> _pengembalianPinjaman(DatabaseExecutor db, int id) => _sum(
    db,
    "SELECT COALESCE(SUM(nominal),0) FROM pengembalian_pinjaman WHERE pinjaman_id=? AND status='aktif'",
    [id],
  );

  Future<int> cicilPinjaman(int id, String tanggal, int nominal) => _ubah((
    db,
  ) async {
    final buku = await bukuAktif(db);
    final pinjaman = await _baris(db, 'pinjaman', id);
    if (pinjaman.s('status') != 'aktif') {
      throw StateError('Pinjaman tidak aktif.');
    }
    _tanggal(tanggal, awal: await _awalCicilan(db, pinjaman.s('tanggal')));
    _nominal(nominal);
    if (nominal > pinjaman.n('nominal') - await _pengembalianPinjaman(db, id)) {
      throw StateError('Nominal melebihi sisa pinjaman.');
    }
    return _transaksiBaru(db, 'pengembalian_pinjaman', {
      'periode_id': buku?['id'],
      'pinjaman_id': id,
      'tanggal': tanggal,
      'nominal': nominal,
    });
  });

  Future<String> awalCicilan(String tanggalPinjaman) async =>
      _awalCicilan(await _db, tanggalPinjaman);

  Future<String> _awalCicilan(
    DatabaseExecutor db,
    String tanggalPinjaman,
  ) async {
    final tanggalBuku =
        (await db.rawQuery(
          'SELECT COALESCE(tanggal_tutup,tanggal_buka) tanggal FROM periode_buku ORDER BY id DESC LIMIT 1',
        )).firstOrNull?.s('tanggal') ??
        '';
    return tanggalBuku.compareTo(tanggalPinjaman) > 0
        ? tanggalBuku
        : tanggalPinjaman;
  }

  Future<List<Baris>> daftarPinjaman({int? id}) => baca(
    '''
    SELECT p.*,d.nama dana,COALESCE((
      SELECT SUM(x.nominal) FROM pengembalian_pinjaman x
      WHERE x.pinjaman_id=p.id AND x.status='aktif'
    ),0) dibayar
    FROM pinjaman p JOIN persentase_periode d
      ON d.periode_id=p.periode_id AND d.dana_id=p.dana_id
    ${id == null ? '' : 'WHERE p.id=?'} ORDER BY p.tanggal DESC,p.id DESC
    ''',
    [if (id != null) id],
  );

  Future<List<Baris>> mutasiPinjaman(
    String dari,
    String sampai, {
    int? periode,
  }) => baca(
    '''
    WITH batas(awal, akhir, buku) AS (VALUES (?, ?, ?))
    SELECT p.id,p.anggota_id,p.nama,
      CASE WHEN p.tanggal>=b.awal AND (b.buku IS NULL OR p.periode_id=b.buku)
        THEN p.nominal ELSE 0 END diberikan,
      COALESCE((
        SELECT SUM(x.nominal) FROM pengembalian_pinjaman x
        WHERE x.pinjaman_id=p.id AND x.status='aktif'
          AND x.tanggal BETWEEN b.awal AND b.akhir
          AND (b.buku IS NULL OR x.periode_id=b.buku)
      ),0) kembali
    FROM pinjaman p CROSS JOIN batas b
    WHERE p.status='aktif' AND p.tanggal<=b.akhir
      AND (b.buku IS NULL OR p.periode_id<=b.buku)
    ORDER BY p.nama COLLATE NOCASE,p.id
    ''',
    [dari, sampai, periode],
  );

  Future<int> simpanKategori(String nama, int dana) => _ubah(
    (db) async => db.insert('kategori_pengeluaran', {
      'nama': _isi(nama, 'Kategori'),
      'dana_id': dana,
    }),
  );

  Future<List<Baris>> danaPeriode(int id) => baca(
    'SELECT dana_id id,* FROM persentase_periode WHERE periode_id=? ORDER BY alokasi_aktif DESC,dana_id',
    [id],
  );

  Future<void> cekPenggunaanDana(
    int periode,
    int dana,
    int nominal, {
    bool liburan = false,
  }) async =>
      _cekSumberDana(await _db, periode, dana, nominal, liburan: liburan);

  Future<void> _cekSumberDana(
    DatabaseExecutor db,
    int periode,
    int dana,
    int nominal, {
    bool liburan = false,
  }) async {
    final baris = (await db.query(
      'persentase_periode',
      where: 'periode_id=? AND dana_id=?',
      whereArgs: [periode, dana],
    )).firstOrNull;
    if (baris == null) throw StateError('Dana tidak tersedia pada buku ini.');
    if (liburan &&
        dana != danaKegiatan &&
        await _sum(
              db,
              'SELECT COUNT(*) FROM persentase_periode WHERE periode_id=? AND terkunci=? AND alokasi_aktif=1',
              [periode, _liburanLama],
            ) >
            0) {
      throw StateError(
        'Liburan hanya boleh menggunakan Dana Kegiatan & Liburan.',
      );
    }
    final kunci = baris.n('terkunci');
    final terkunci =
        kunci == _setelahTutup || (kunci == _liburanLama && liburan);
    if (terkunci || baris.n('alokasi_aktif') == 0) {
      final ringkas = await _ringkasan(db, periode);
      final saldo = ringkas.dana[dana]!;
      final tambahan = terkunci
          ? (await _saldoAwalDana(db, periode))[dana] ?? 0
          : 0;
      if (terkunci && nominal > saldoDariBukuTertutup(saldo) - tambahan) {
        throw StateError(
          '${baris.s('nama')} hanya boleh menggunakan saldo bawaan dari buku yang sudah ditutup.',
        );
      }
      if (baris.n('alokasi_aktif') == 0 && nominal > saldo.saldo) {
        throw StateError('Nominal melebihi saldo bawaan ${baris.s('nama')}.');
      }
    }
  }

  Future<int> catatKas(String tabel, Baris data) => _ubah((db) async {
    final buku = await _buku(db);
    final id = buku.n('id');
    final tanggal = data.s('tanggal');
    final nominal = data.n('nominal');
    _tanggal(tanggal, awal: buku.s('tanggal_buka'));
    _nominal(nominal);
    final nilai = <String, Object?>{
      'periode_id': id,
      'tanggal': tanggal,
      'nominal': nominal,
    };
    switch (tabel) {
      case 'pengeluaran':
        final kategori = data.n('kategori_id');
        final dana = data.n('dana_id');
        final kategoriBaris = await _baris(
          db,
          'kategori_pengeluaran',
          kategori,
        );
        await _cekSumberDana(
          db,
          id,
          dana,
          nominal,
          liburan: kategoriBaris.s('nama') == 'Liburan Anggota',
        );
        final kegiatan = data.s('kegiatan').trim();
        int? kegiatanId;
        if (kegiatan.isNotEmpty) {
          await db.insert('kegiatan', {
            'periode_id': id,
            'nama': kegiatan,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
          kegiatanId = (await db.query(
            'kegiatan',
            where: 'periode_id=? AND nama=?',
            whereArgs: [id, kegiatan],
          )).single.n('id');
        }
        nilai.addAll({
          'nama': _isi(data.s('nama'), 'Nama pengeluaran'),
          'kategori_id': kategori,
          'dana_id': dana,
          'kegiatan_id': kegiatanId,
          'catatan': data.s('catatan').trim(),
          'foto': data['foto'],
        });
      case 'pemasukan_lain':
        nilai.addAll({
          'nama': _isi(data.s('nama'), 'Nama pemasukan'),
          'jenis': _isi(data.s('jenis'), 'Jenis pemasukan'),
          'catatan': data.s('catatan').trim(),
        });
      case 'pemindahan_dana':
        if (data.n('dari') == data.n('ke')) {
          throw StateError('Pilih dua dana yang berbeda.');
        }
        await _cekSumberDana(db, id, data.n('dari'), nominal);
        if (await _sum(
              db,
              'SELECT COUNT(*) FROM persentase_periode WHERE periode_id=? AND dana_id=? AND alokasi_aktif=1',
              [id, data.n('ke')],
            ) ==
            0) {
          throw StateError('Dana tujuan tidak aktif pada buku ini.');
        }
        nilai.addAll({
          'dari': data.n('dari'),
          'ke': data.n('ke'),
          'alasan': _isi(data.s('alasan'), 'Alasan'),
        });
      default:
        throw ArgumentError.value(tabel);
    }
    return _transaksiBaru(db, tabel, nilai);
  });

  Future<List<Baris>> piutang({int? periode, bool resmi = false}) async {
    final db = await _db;
    if (resmi && periode != null) {
      return db.rawQuery(
        '''
        SELECT s.*,COALESCE(k.periode_id,d.periode_id) sumber_periode_id,
          COALESCE(d.tanggal,p.tanggal) tanggal,
          COALESCE(d.nominal,p.nominal) nominal,$_rincianHariDenda FROM piutang_tutup_buku s
        LEFT JOIN pekerjaan k ON s.jenis='upah' AND k.id=s.sumber_id
        LEFT JOIN denda d ON s.jenis='denda' AND d.id=s.sumber_id
        LEFT JOIN pinjaman p ON s.jenis='pinjaman' AND p.id=s.sumber_id
        WHERE s.periode_id=? ORDER BY s.pihak,s.nama,d.tanggal
        ''',
        [periode],
      );
    }
    return _piutang(db, periode);
  }

  Future<List<Baris>> piutangPada(String tanggal) async =>
      _piutang(await _db, null, hingga: tanggal);

  Future<List<Baris>> _piutang(
    DatabaseExecutor db,
    int? periode, {
    String? hingga,
  }) async {
    final hasil = <Baris>[];
    for (final jenis in ['upah', 'denda']) {
      for (final sumber in await db.rawQuery(
        jenis == 'upah'
            ? """SELECT p.id,p.periode_id,p.nominal,p.nama,p.tanggal,
               COALESCE(NULLIF(p.pemberi,''),'Pemberi kerja belum diisi') pihak
               FROM pekerjaan p WHERE p.status='final'"""
            : """SELECT d.id,d.periode_id,d.nominal,$namaPekerjaanDenda nama,d.tanggal,a.nama pihak,
               $_rincianHariDenda FROM denda d
               JOIN anggota a ON a.id=d.anggota_id
               WHERE d.status='aktif'""",
      )) {
        if (periode != null && sumber.n('periode_id') > periode) continue;
        if (hingga != null && sumber.s('tanggal').compareTo(hingga) > 0) {
          continue;
        }
        final id = sumber.n('id');
        final (:dibayar, :dihapus) = await _rincianPelunasan(
          db,
          jenis,
          id,
          hingga: hingga,
        );
        final sisa = sumber.n('nominal') - dibayar - dihapus;
        if (sisa > 0) {
          hasil.add({
            'jenis': jenis,
            'sumber_id': id,
            'sumber_periode_id': sumber.n('periode_id'),
            'pihak': sumber.s('pihak'),
            'nama': sumber.s('nama'),
            'nominal': sumber.n('nominal'),
            'dibayar': dibayar,
            'dihapus': dihapus,
            'sisa': sisa,
            if (jenis == 'denda')
              for (final k in [
                'tanggal',
                'pemberi',
                'upah',
                'hari_ke',
                'jumlah_hari',
                'jumlah_hadir',
                'kehadiran',
              ])
                k: sumber[k],
          });
        }
      }
    }
    final batasCicilan = hingga != null
        ? ' AND x.tanggal<=?'
        : periode != null
        ? ' AND (x.periode_id<=? OR ($_jedaBuku))'
        : '';
    final batasPinjaman = hingga != null
        ? ' AND p.tanggal<=?'
        : periode != null
        ? ' AND p.periode_id<=?'
        : '';
    final batas = hingga ?? periode;
    hasil.addAll(
      await db.rawQuery(
        '''
      SELECT 'pinjaman' jenis,p.id sumber_id,p.nama pihak,'Pinjaman' nama,
        p.tanggal,p.nominal,p.nominal-COALESCE((
          SELECT SUM(x.nominal) FROM pengembalian_pinjaman x
          WHERE x.pinjaman_id=p.id AND x.status='aktif'$batasCicilan
        ),0) sisa
      FROM pinjaman p WHERE p.status='aktif'$batasPinjaman AND sisa>0
      ORDER BY p.tanggal,p.id
      ''',
        [
          if (batas != null) batas,
          if (hingga == null && periode != null) periode,
          if (batas != null) batas,
        ],
      ),
    );
    return hasil;
  }

  Future<Map<int, int>> _persentase(DatabaseExecutor db, int periode) async => {
    for (final r in await db.query(
      'persentase_periode',
      where: 'periode_id=? AND alokasi_aktif=1',
      whereArgs: [periode],
    ))
      r.n('dana_id'): r.n('basis_poin'),
  };

  Future<Ringkasan> ringkasan(int periode, {bool resmi = true}) async {
    final db = await _db;
    if (resmi) {
      final snapshot = await _snapshot(db, periode);
      if (snapshot != null) return snapshot;
    }
    return _ringkasan(db, periode);
  }

  static const _jedaBuku =
      'x.periode_id IS NULL AND ?=(SELECT MAX(id) FROM periode_buku)';

  Future<int> kasSetelahTutup(int periode) async => (await baca(
    '''SELECT COALESCE(SUM(nominal),0) total FROM (
    SELECT nominal FROM penerimaan_upah x WHERE $_jedaBuku AND status='aktif'
    UNION ALL SELECT nominal FROM pembayaran_denda x WHERE $_jedaBuku AND status='aktif'
    UNION ALL SELECT nominal FROM pengembalian_pinjaman x WHERE $_jedaBuku AND status='aktif')''',
    [periode, periode, periode],
  )).single.n('total');

  Future<int> kasAwalBuku(Baris buku, Ringkasan ringkas) async {
    final id = buku.n('id');
    final tanggal = buku.s('tanggal_buka');
    final penerimaan = (await baca(
      '''SELECT COALESCE(SUM(nominal),0) total FROM (
      SELECT nominal FROM penerimaan_upah WHERE periode_id=? AND tanggal<? AND status='aktif'
      UNION ALL SELECT nominal FROM pembayaran_denda WHERE periode_id=? AND tanggal<? AND status='aktif'
      UNION ALL SELECT nominal FROM pengembalian_pinjaman WHERE periode_id=? AND tanggal<? AND status='aktif')''',
      [id, tanggal, id, tanggal, id, tanggal],
    )).single.n('total');
    return ringkas.kas -
        ((await saldoAwalAktif(id))?.n('nominal') ?? 0) -
        ringkas.diterima -
        ringkas.diterimaLama +
        ringkas.pengeluaran +
        ringkas.pinjaman -
        ringkas.pengembalian +
        penerimaan;
  }

  Future<List<Baris>> mutasiKas(int periode) => baca('''
    SELECT x.id,x.tanggal,x.created_at,x.nominal,x.nominal perubahan,
      'Penerimaan upah' jenis,p.pemberi || ' · ' || p.nama nama,'penerimaan_upah' tabel
    FROM penerimaan_upah x JOIN pekerjaan p ON p.id=x.sumber_id
    WHERE (x.periode_id=? OR ($_jedaBuku)) AND x.status='aktif'
    UNION ALL SELECT x.id,x.tanggal,x.created_at,x.nominal,x.nominal,
      'Pembayaran denda',a.nama || ' · ' || $namaPekerjaanDenda,'pembayaran_denda'
    FROM pembayaran_denda x JOIN denda d ON d.id=x.sumber_id
    JOIN anggota a ON a.id=d.anggota_id
    WHERE (x.periode_id=? OR ($_jedaBuku)) AND x.status='aktif'
    UNION ALL SELECT id,tanggal,created_at,nominal,nominal,'Pemasukan lain',nama,'pemasukan_lain'
    FROM pemasukan_lain WHERE periode_id=? AND status='aktif'
    UNION ALL SELECT id,tanggal,'',nominal,nominal,'Saldo lama','Kas dari luar aplikasi','saldo_awal'
    FROM saldo_awal WHERE periode_id=? AND status='aktif'
    UNION ALL SELECT id,tanggal,created_at,nominal,-nominal,'Pengeluaran',nama,'pengeluaran'
    FROM pengeluaran WHERE periode_id=? AND status='aktif'
    UNION ALL SELECT x.id,x.tanggal,x.created_at,x.nominal,0,'Pindah dana',
      f.nama || ' → ' || k.nama,'pemindahan_dana'
    FROM pemindahan_dana x
    JOIN persentase_periode f ON f.periode_id=x.periode_id AND f.dana_id=x.dari
    JOIN persentase_periode k ON k.periode_id=x.periode_id AND k.dana_id=x.ke
    WHERE x.periode_id=? AND x.status='aktif'
    UNION ALL SELECT id,tanggal,created_at,nominal,-nominal,
      'Pinjaman diberikan',nama,'pinjaman'
    FROM pinjaman WHERE periode_id=? AND status='aktif'
    UNION ALL SELECT x.id,x.tanggal,x.created_at,x.nominal,x.nominal,
      'Pengembalian pinjaman',p.nama,'pengembalian_pinjaman'
    FROM pengembalian_pinjaman x JOIN pinjaman p ON p.id=x.pinjaman_id
    WHERE (x.periode_id=? OR ($_jedaBuku)) AND x.status='aktif'
    ORDER BY tanggal,created_at,jenis,id
    ''', List.filled(11, periode));

  Future<Ringkasan?> _snapshot(DatabaseExecutor db, int id) async {
    final baris = (await db.query(
      'hasil_tutup_buku',
      where: 'periode_id=?',
      whereArgs: [id],
    )).firstOrNull;
    if (baris == null) return null;
    final data = (jsonDecode(baris.s('data')) as Map).cast<String, Object?>();
    final dana = <int, SaldoDana>{};
    for (final e in (data['dana'] as Map).entries) {
      final d = (e.value as Map).cast<String, Object?>();
      dana[int.parse(e.key as String)] = (
        awal: d.n('awal'),
        alokasi: d.n('alokasi'),
        pengeluaran: d.n('pengeluaran'),
        masuk: d.n('masuk'),
        keluar: d.n('keluar'),
        penghapusan: d.n('penghapusan'),
        pinjaman: d.n('pinjaman'),
        pengembalian: d.n('pengembalian'),
        saldo: d.n('saldo'),
      );
    }
    return (
      tercatat: data.n('tercatat'),
      diterima: data.n('diterima'),
      diterimaLama: data.n('diterima_lama'),
      kas: data.n('kas'),
      piutang: data.n('piutang'),
      piutangPinjaman: data.n('piutang_pinjaman'),
      pinjaman: data.n('pinjaman'),
      pengembalian: data.n('pengembalian'),
      pengeluaran: data.n('pengeluaran'),
      dana: dana,
      seimbang: true,
    );
  }

  Future<Ringkasan> saldoPada(String tanggal) async {
    final db = await _db;
    final b = (await db.query(
      'periode_buku',
      where: 'tanggal_buka<=?',
      whereArgs: [tanggal],
      orderBy: 'id DESC',
      limit: 1,
    )).firstOrNull;
    if (b == null) {
      return hitungBuku(tercatat: 0, diterima: 0, persentase: danaBawaan);
    }
    if (b.s('tanggal_tutup').isEmpty ||
        b.s('tanggal_tutup').compareTo(tanggal) > 0) {
      return _ringkasan(db, b.n('id'), hingga: tanggal);
    }
    final resmi = (await _snapshot(db, b.n('id')))!;
    var tambahan = 0;
    for (final jenis in ['upah', 'denda']) {
      tambahan += await _sum(
        db,
        """SELECT COALESCE(SUM(nominal),0) FROM ${_penerimaan(jenis)}
        WHERE (periode_id IS NULL OR periode_id>?) AND status='aktif' AND tanggal<=?""",
        [b.n('id'), tanggal],
      );
    }
    final kembaliPerDana = {
      for (final x in await db.rawQuery(
        '''SELECT p.dana_id,SUM(x.nominal) total FROM pengembalian_pinjaman x
        JOIN pinjaman p ON p.id=x.pinjaman_id
        WHERE (x.periode_id IS NULL OR x.periode_id>?) AND x.status='aktif' AND x.tanggal<=?
        GROUP BY p.dana_id''',
        [b.n('id'), tanggal],
      ))
        x.n('dana_id'): x.n('total'),
    };
    final kembali = jumlah(kembaliPerDana.values);
    return (
      tercatat: resmi.tercatat,
      diterima: resmi.diterima,
      diterimaLama: resmi.diterimaLama + tambahan,
      kas: resmi.kas + tambahan + kembali,
      piutang: resmi.piutang - tambahan - kembali,
      piutangPinjaman: resmi.piutangPinjaman - kembali,
      pinjaman: resmi.pinjaman,
      pengembalian: resmi.pengembalian + kembali,
      pengeluaran: resmi.pengeluaran,
      dana: {
        for (final e in resmi.dana.entries)
          e.key: _tambahPengembalian(e.value, kembaliPerDana[e.key] ?? 0),
      },
      seimbang: resmi.seimbang,
    );
  }

  SaldoDana _tambahPengembalian(SaldoDana d, int kembali) => (
    awal: d.awal,
    alokasi: d.alokasi,
    pengeluaran: d.pengeluaran,
    masuk: d.masuk,
    keluar: d.keluar,
    penghapusan: d.penghapusan,
    pinjaman: d.pinjaman,
    pengembalian: d.pengembalian + kembali,
    saldo: d.saldo + kembali,
  );

  Future<Ringkasan> _ringkasan(
    DatabaseExecutor db,
    int id, {
    String? hingga,
  }) async {
    final prev = (await db.query(
      'periode_buku',
      where: 'id<? AND tanggal_tutup IS NOT NULL',
      whereArgs: [id],
      orderBy: 'id DESC',
      limit: 1,
    )).firstOrNull;
    final awal = prev == null ? null : await _snapshot(db, prev.n('id'));
    final batas = hingga == null ? '' : ' AND tanggal<=?';
    final batasArg = [if (hingga != null) hingga];
    Future<int> total(String tabel, [String status = 'aktif']) => _sum(
      db,
      'SELECT COALESCE(SUM(nominal),0) FROM $tabel WHERE periode_id=? AND status=?$batas',
      [id, status, ...batasArg],
    );
    Future<Map<int, int>> perDana(String tabel, String kolom) async => {
      for (final r in await db.rawQuery(
        """SELECT $kolom dana,SUM(nominal) total
        FROM $tabel WHERE periode_id=? AND status='aktif'$batas GROUP BY $kolom""",
        [id, ...batasArg],
      ))
        r.n('dana'): r.n('total'),
    };
    final lainnya = await total('pemasukan_lain');
    final denda = await _sum(
      db,
      """SELECT COALESCE(SUM(nominal),0) FROM denda
      WHERE periode_id=? AND status='aktif'$batas""",
      [id, ...batasArg],
    );
    final tercatat = await total('pekerjaan', 'final') + denda + lainnya;
    var diterima = lainnya;
    var diterimaLama = 0;
    for (final jenis in ['upah', 'denda']) {
      final sumber = _sumber(jenis);
      final penerimaan = _penerimaan(jenis);
      for (final r in await db.rawQuery(
        """SELECT p.nominal,s.periode_id asal
        FROM $penerimaan p JOIN $sumber s ON s.id=p.sumber_id
        WHERE p.periode_id=? AND p.status='aktif'${hingga == null ? '' : ' AND p.tanggal<=?'}""",
        [id, ...batasArg],
      )) {
        if (r.n('asal') == id) {
          diterima += r.n('nominal');
        } else {
          diterimaLama += r.n('nominal');
        }
      }
    }
    final hapus = <int, int>{};
    for (final row in await db.query(
      'penghapusan_piutang',
      where: "periode_id=? AND status='aktif'$batas",
      whereArgs: [id, ...batasArg],
    )) {
      final sumber = await _baris(
        db,
        _sumber(row.s('jenis')),
        row.n('sumber_id'),
      );
      final pembagian = alokasiDana(
        row.n('nominal'),
        await _persentase(db, sumber.n('periode_id')),
      );
      for (final e in pembagian.entries) {
        hapus.update(e.key, (v) => v + e.value, ifAbsent: () => e.value);
      }
    }
    final saldoAwal = await total('saldo_awal');
    final pengembalian = await db.rawQuery(
      '''
      SELECT p.dana_id,SUM(x.nominal) total FROM pengembalian_pinjaman x
      JOIN pinjaman p ON p.id=x.pinjaman_id
      WHERE x.periode_id=? AND x.status='aktif'${hingga == null ? '' : ' AND x.tanggal<=?'}
      GROUP BY p.dana_id
      ''',
      [id, ...batasArg],
    );
    final saldoPerDana = saldoAwal == 0
        ? const <int, int>{}
        : await _saldoAwalDana(db, id);
    return hitungBuku(
      tercatat: tercatat,
      diterima: diterima,
      persentase: await _persentase(db, id),
      kasAwal: (awal?.kas ?? 0) + saldoAwal,
      piutangAwal: awal?.piutang ?? 0,
      piutangPinjamanAwal: awal?.piutangPinjaman ?? 0,
      diterimaLama: diterimaLama,
      saldoAwal: {
        for (final d in (awal?.dana ?? const <int, SaldoDana>{}).entries)
          d.key: d.value.saldo,
        for (final e in saldoPerDana.entries)
          e.key: (awal?.dana[e.key]?.saldo ?? 0) + e.value,
      },
      pengeluaran: await perDana('pengeluaran', 'dana_id'),
      pindahMasuk: await perDana('pemindahan_dana', 'ke'),
      pindahKeluar: await perDana('pemindahan_dana', 'dari'),
      penghapusan: hapus,
      pinjaman: await perDana('pinjaman', 'dana_id'),
      pengembalian: {
        for (final r in pengembalian) r.n('dana_id'): r.n('total'),
      },
    );
  }

  Future<void> tutupBuku(int id, String tanggal) => _ubah((db) async {
    final buku = await _buku(db, id);
    _tanggal(tanggal, awal: buku.s('tanggal_buka'));
    if (await _sum(
          db,
          "SELECT COUNT(*) FROM pekerjaan WHERE periode_id=? AND status='draf'",
          [id],
        ) >
        0) {
      throw StateError(
        'Tandai selesai atau batalkan semua pekerjaan yang masih berjalan sebelum tutup buku.',
      );
    }
    for (final t in _transaksi.where((t) => t != 'denda')) {
      if (await _sum(
            db,
            "SELECT COUNT(*) FROM $t WHERE periode_id=? AND tanggal>? AND status<>'batal'",
            [id, tanggal],
          ) >
          0) {
        throw StateError(
          'Tanggal penutupan tidak boleh mendahului transaksi yang masih aktif.',
        );
      }
    }
    if (await _sum(
          db,
          '''
      SELECT COUNT(*) FROM hari_pekerjaan h JOIN pekerjaan p ON p.id=h.pekerjaan_id
      WHERE p.periode_id=? AND p.status='final' AND h.tanggal>?
      ''',
          [id, tanggal],
        ) >
        0) {
      throw StateError(
        'Tanggal penutupan tidak boleh mendahului hari kerja yang masih aktif.',
      );
    }
    final ringkas = await _ringkasan(db, id);
    final hutang = await _piutang(db, id);
    if (!ringkas.seimbang ||
        ringkas.piutang != jumlah(hutang.map((r) => r.n('sisa')))) {
      throw StateError('Kas, saldo dana, dan piutang tidak seimbang.');
    }
    final data = {
      'tercatat': ringkas.tercatat,
      'diterima': ringkas.diterima,
      'diterima_lama': ringkas.diterimaLama,
      'kas': ringkas.kas,
      'piutang': ringkas.piutang,
      'piutang_pinjaman': ringkas.piutangPinjaman,
      'pinjaman': ringkas.pinjaman,
      'pengembalian': ringkas.pengembalian,
      'pengeluaran': ringkas.pengeluaran,
      'anggota': await db.query('anggota', orderBy: 'nama COLLATE NOCASE'),
      'dana': {
        for (final e in ringkas.dana.entries)
          '${e.key}': {
            'awal': e.value.awal,
            'alokasi': e.value.alokasi,
            'pengeluaran': e.value.pengeluaran,
            'masuk': e.value.masuk,
            'keluar': e.value.keluar,
            'penghapusan': e.value.penghapusan,
            'pinjaman': e.value.pinjaman,
            'pengembalian': e.value.pengembalian,
            'saldo': e.value.saldo,
          },
      },
    };
    await db.insert('hasil_tutup_buku', {
      'periode_id': id,
      'data': jsonEncode(data),
    });
    for (final r in hutang) {
      await db.insert('piutang_tutup_buku', {
        'periode_id': id,
        'jenis': r.s('jenis'),
        'sumber_id': r.n('sumber_id'),
        'pihak': r.s('pihak'),
        'nama': r.s('nama'),
        'sisa': r.n('sisa'),
      });
    }
    await db.update(
      'periode_buku',
      {'tanggal_tutup': tanggal, 'ditutup_at': _waktu},
      where: 'id=?',
      whereArgs: [id],
    );
    await _audit(db, 'periode_buku', id, 'tutup buku', lama: buku, baru: data);
  });

  static const _tabelBackup = [
    'pengaturan',
    'dana',
    'periode_buku',
    'persentase_periode',
    'saldo_awal',
    'rincian_saldo_awal',
    'anggota',
    'kategori_pengeluaran',
    'kegiatan',
    'pekerjaan',
    'hari_pekerjaan',
    'peserta_pekerjaan',
    'denda',
    'penerimaan_upah',
    'pembayaran_denda',
    'penghapusan_piutang',
    'pemasukan_lain',
    'pengeluaran',
    'pemindahan_dana',
    'pinjaman',
    'pengembalian_pinjaman',
    'hasil_tutup_buku',
    'piutang_tutup_buku',
    'log_audit',
  ];

  Future<Map<String, List<Baris>>> _salin(
    DatabaseExecutor db, {
    int versiSumber = versi,
  }) async => {
    for (final t in _tabelBackup)
      t:
          ((versiSumber == 1 && t == 'hari_pekerjaan') ||
              (versiSumber < 5 &&
                  (t == 'saldo_awal' || t == 'rincian_saldo_awal')) ||
              (versiSumber < 6 &&
                  (t == 'pinjaman' || t == 'pengembalian_pinjaman')))
          ? []
          : await db.query(t),
  };

  Future<void> _tulis(Transaction db, Map<String, List<Baris>> data) async {
    for (final t in _tabelBackup.reversed) {
      await db.delete(t);
    }
    final batch = db.batch();
    for (final t in _tabelBackup) {
      for (final r in data[t]!) {
        batch.insert(t, r);
      }
    }
    await batch.commit(noResult: true);
    await db.execute(_versiDendaDariCatatan);
    await db.execute(_isiRincianDendaAktif);
    final saldoTidakSah = await db.rawQuery("""
      SELECT s.id FROM saldo_awal s
      JOIN periode_buku p ON p.id=s.periode_id
      LEFT JOIN rincian_saldo_awal r ON r.saldo_awal_id=s.id
      GROUP BY s.id
      HAVING s.tanggal<>p.tanggal_buka OR s.nominal<>COALESCE(SUM(r.nominal),0)
      """);
    if (saldoTidakSah.isNotEmpty) {
      throw const FormatException('Rincian saldo awal cadangan tidak sah.');
    }
    if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
      throw const FormatException(
        'Cadangan memiliki hubungan data yang tidak sah.',
      );
    }
  }

  Future<void> cadangkan(String path) async {
    final data = await (await _db).transaction(_salin);
    final backup = AppDatabase(factory: _factory, path: path);
    try {
      final db = await backup._db;
      await db.transaction((txn) => _tulis(txn, data));
      await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    } finally {
      await backup.close();
    }
  }

  Future<Map<String, List<Baris>>> _bacaCadangan(String path) async {
    final backup = await _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    late Map<String, List<Baris>> data;
    try {
      final cek = await backup.rawQuery('PRAGMA quick_check');
      final versiCadangan = await backup.getVersion();
      if (versiCadangan < 1 ||
          versiCadangan > versi ||
          cek.length != 1 ||
          cek.single.values.single != 'ok') {
        throw const FormatException(
          'File bukan cadangan KasKita yang didukung.',
        );
      }
      data = await _salin(backup, versiSumber: versiCadangan);
      if (versiCadangan == 1) {
        final hari = {
          for (final p in data['pekerjaan']!) p.n('id'): p.s('tanggal'),
        };
        data['hari_pekerjaan'] = [
          for (final e in hari.entries)
            {'pekerjaan_id': e.key, 'tanggal': e.value},
        ];
        for (final tabel in ['peserta_pekerjaan', 'denda']) {
          data[tabel] = [
            for (final r in data[tabel]!)
              {...r, 'tanggal': hari[r.n('pekerjaan_id')]},
          ];
        }
        data['pekerjaan'] = [
          for (final p in data['pekerjaan']!) {...p}..remove('jenis'),
        ];
        data['persentase_periode'] = [
          for (final d in data['persentase_periode']!)
            {
              ...d,
              'terkunci': d.n('dana_id') == danaKegiatan
                  ? _liburanLama
                  : _bebas,
            },
        ];
      }
    } finally {
      await backup.close();
    }
    return data;
  }

  Future<bool> pulihkan(
    String path, {
    Future<bool> Function()? konfirmasi,
    Future<void> Function()? cadangkanSebelum,
  }) async {
    final Map<String, List<Baris>> data;
    try {
      data = await _bacaCadangan(path);
      final pemeriksa = AppDatabase(
        factory: _factory,
        path: inMemoryDatabasePath,
      );
      final sementara = await pemeriksa._buka(singleInstance: false);
      try {
        await sementara.transaction((txn) => _tulis(txn, data));
      } finally {
        await sementara.close();
        pemeriksa.dispose();
      }
    } on DatabaseException {
      throw const FormatException('File bukan cadangan KasKita yang sah.');
    }
    if (konfirmasi != null && !await konfirmasi()) return false;
    await cadangkanSebelum?.call();
    await _ubah((txn) => _tulis(txn, data));
    return true;
  }
}
