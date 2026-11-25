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
  static const versi = 1;
  static const _transaksi = {
    'pekerjaan',
    'denda',
    'penerimaan_upah',
    'pembayaran_denda',
    'pengeluaran',
    'pemasukan_lain',
    'pemindahan_dana',
    'penghapusan_piutang',
  };

  Future<Database> get _db => _connection ??= _buka();
  Future<Database> _buka() async => _factory.openDatabase(
    _path ?? p.join(await _factory.getDatabasesPath(), 'pemuda_masjid.db'),
    options: OpenDatabaseOptions(
      version: versi,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await db.rawQuery('PRAGMA journal_mode = WAL');
      },
      onCreate: (db, _) async {
        for (final sql in skema) {
          await db.execute(sql);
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
    Map<int, String> namaDana,
  ) => _ubah((db) async {
    if (await bukuAktif(db) != null) {
      throw StateError('Masih ada buku yang terbuka.');
    }
    final sebelumnya = (await db.query(
      'periode_buku',
      orderBy: 'id DESC',
      limit: 1,
    )).firstOrNull;
    _tanggal(tanggal);
    if (sebelumnya != null &&
        tanggal.compareTo(sebelumnya.s('tanggal_tutup')) < 0) {
      throw StateError(
        'Tanggal buka tidak boleh mendahului penutupan buku sebelumnya.',
      );
    }
    alokasiDana(0, persentase);
    final id = await db.insert('periode_buku', {
      'nama': _isi(nama, 'Nama periode'),
      'tanggal_buka': tanggal,
    });
    for (final e in persentase.entries) {
      final label = _isi(namaDana[e.key] ?? '', 'Nama dana');
      await db.update(
        'dana',
        {'nama': label},
        where: 'id=?',
        whereArgs: [e.key],
      );
      await db.insert('persentase_periode', {
        'periode_id': id,
        'dana_id': e.key,
        'nama': label,
        'basis_poin': e.value,
      });
    }
    for (final tabel in ['penerimaan_upah', 'pembayaran_denda']) {
      await db.update(tabel, {'periode_id': id}, where: 'periode_id IS NULL');
    }
    await _audit(
      db,
      'periode_buku',
      id,
      'buka buku',
      baru: await _baris(db, 'periode_buku', id),
    );
    return id;
  });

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
    Map<int, Kehadiran> peserta, {
    int? id,
    bool finalkan = false,
    String alasan = '',
  }) => _ubah((db) async {
    final lama = id == null ? null : await _baris(db, 'pekerjaan', id);
    final buku = await _buku(db, lama?['periode_id'] as int?);
    final upah = nilai.n('nominal');
    _nominal(upah);
    _tanggal(nilai.s('tanggal'), awal: buku.s('tanggal_buka'));
    final denda = finalkan
        ? dasarDenda(
            upah,
            peserta.values.where((s) => s == Kehadiran.hadir).length,
          )
        : 0;
    if (lama?.s('status') == 'batal') {
      throw StateError('Pekerjaan sudah dibatalkan.');
    }
    if (lama?.s('status') == 'final') {
      _isi(alasan, 'Alasan koreksi');
      final terselesaikan = await _diselesaikan(db, 'upah', id!);
      if ((!finalkan && terselesaikan > 0) || terselesaikan > upah) {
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
          nilai.s('tanggal').compareTo(tanggalPelunasan) > 0) {
        throw StateError(
          'Tanggal pekerjaan tidak boleh melewati tanggal penerimaan atau penghapusan upah.',
        );
      }
      await _batalDendaPekerjaan(db, id, alasan);
    }
    final data = {
      'periode_id': buku.n('id'),
      'nama': _isi(nilai.s('nama'), 'Nama pekerjaan'),
      'jenis': _isi(nilai.s('jenis'), 'Jenis pekerjaan'),
      for (final k in ['pemberi', 'tanggal', 'catatan']) k: nilai.s(k).trim(),
      'nominal': upah,
      'status': finalkan ? 'final' : 'draf',
    };
    final pk = id ?? await _transaksiBaru(db, 'pekerjaan', data);
    if (id != null) {
      final lamaPeserta = await db.query(
        'peserta_pekerjaan',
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
      await _audit(
        db,
        'pekerjaan',
        pk,
        'ubah',
        lama: {...?lama, 'peserta': lamaPeserta},
        baru: {
          ...data,
          'peserta': peserta.map((k, v) => MapEntry('$k', v.name)),
        },
        alasan: alasan,
      );
    }
    for (final e in peserta.entries) {
      await db.insert('peserta_pekerjaan', {
        'pekerjaan_id': pk,
        'anggota_id': e.key,
        'hadir': e.value.name,
      });
      if (finalkan && e.value == Kehadiran.tidakHadir) {
        await _transaksiBaru(db, 'denda', {
          'pekerjaan_id': pk,
          'anggota_id': e.key,
          'periode_id': buku.n('id'),
          'nominal': denda,
        });
      }
    }
    if (finalkan) {
      await _audit(
        db,
        'pekerjaan',
        pk,
        'finalkan',
        baru: {
          ...data,
          'peserta': peserta.map((k, v) => MapEntry('$k', v.name)),
        },
        alasan: alasan,
      );
    }
    return pk;
  });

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

  Future<int> _diselesaikan(DatabaseExecutor db, String jenis, int id) async =>
      await _sum(
        db,
        "SELECT COALESCE(SUM(nominal),0) FROM ${_penerimaan(jenis)} WHERE sumber_id=? AND status='aktif'",
        [id],
      ) +
      await _sum(
        db,
        "SELECT COALESCE(SUM(nominal),0) FROM penghapusan_piutang WHERE jenis=? AND sumber_id=? AND status='aktif'",
        [jenis, id],
      );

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
    final tglSumber = jenis == 'upah'
        ? sumber.s('tanggal')
        : (await _baris(
            db,
            'pekerjaan',
            sumber.n('pekerjaan_id'),
          )).s('tanggal');
    final awal = [
      tglSumber,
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
    await _tandaiBatal(db, tabel, lama, alasan);
  });

  Future<int> simpanKategori(String nama, int dana) => _ubah(
    (db) async => db.insert('kategori_pengeluaran', {
      'nama': _isi(nama, 'Kategori'),
      'dana_id': dana,
    }),
  );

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
        if (kategoriBaris.s('nama') == 'Liburan Anggota') {
          final ringkas = await _ringkasan(db, id);
          final terpakai = await _sum(
            db,
            """SELECT COALESCE(SUM(nominal),0)
            FROM pengeluaran WHERE periode_id=? AND kategori_id=? AND status='aktif'""",
            [id, kategori],
          );
          if (dana != danaKegiatan ||
              nominal + terpakai > ringkas.dana[danaKegiatan]!.awal) {
            throw StateError(
              'Liburan hanya boleh menggunakan sisa Dana Kegiatan & Liburan dari buku yang sudah ditutup.',
            );
          }
        }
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
      return db.query(
        'piutang_tutup_buku',
        where: 'periode_id=?',
        whereArgs: [periode],
        orderBy: 'pihak,nama',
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
            : """SELECT d.id,d.periode_id,d.nominal,p.nama,p.tanggal,a.nama pihak FROM denda d
               JOIN anggota a ON a.id=d.anggota_id JOIN pekerjaan p ON p.id=d.pekerjaan_id
               WHERE d.status='aktif'""",
      )) {
        if (periode != null && sumber.n('periode_id') > periode) continue;
        if (hingga != null && sumber.s('tanggal').compareTo(hingga) > 0) {
          continue;
        }
        final id = sumber.n('id');
        final teratasi = hingga == null
            ? await _diselesaikan(db, jenis, id)
            : await _sum(
                    db,
                    "SELECT COALESCE(SUM(nominal),0) FROM ${_penerimaan(jenis)} WHERE sumber_id=? AND status='aktif' AND tanggal<=?",
                    [id, hingga],
                  ) +
                  await _sum(
                    db,
                    "SELECT COALESCE(SUM(nominal),0) FROM penghapusan_piutang WHERE jenis=? AND sumber_id=? AND status='aktif' AND tanggal<=?",
                    [jenis, id, hingga],
                  );
        final sisa = sumber.n('nominal') - teratasi;
        if (sisa > 0) {
          hasil.add({
            'jenis': jenis,
            'sumber_id': id,
            'pihak': sumber.s('pihak'),
            'nama': sumber.s('nama'),
            'sisa': sisa,
          });
        }
      }
    }
    return hasil;
  }

  Future<Map<int, int>> _persentase(DatabaseExecutor db, int periode) async => {
    for (final r in await db.query(
      'persentase_periode',
      where: 'periode_id=?',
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
        saldo: d.n('saldo'),
      );
    }
    return (
      tercatat: data.n('tercatat'),
      diterima: data.n('diterima'),
      diterimaLama: data.n('diterima_lama'),
      kas: data.n('kas'),
      piutang: data.n('piutang'),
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
    return (
      tercatat: resmi.tercatat,
      diterima: resmi.diterima,
      diterimaLama: resmi.diterimaLama + tambahan,
      kas: resmi.kas + tambahan,
      piutang: resmi.piutang - tambahan,
      pengeluaran: resmi.pengeluaran,
      dana: resmi.dana,
      seimbang: resmi.seimbang,
    );
  }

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
      """SELECT COALESCE(SUM(d.nominal),0) FROM denda d
      JOIN pekerjaan p ON p.id=d.pekerjaan_id WHERE d.periode_id=? AND d.status='aktif'${hingga == null ? '' : ' AND p.tanggal<=?'}""",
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
    return hitungBuku(
      tercatat: tercatat,
      diterima: diterima,
      persentase: await _persentase(db, id),
      kasAwal: awal?.kas ?? 0,
      piutangAwal: awal?.piutang ?? 0,
      diterimaLama: diterimaLama,
      saldoAwal: awal?.dana.map((id, d) => MapEntry(id, d.saldo)) ?? const {},
      pengeluaran: await perDana('pengeluaran', 'dana_id'),
      pindahMasuk: await perDana('pemindahan_dana', 'ke'),
      pindahKeluar: await perDana('pemindahan_dana', 'dari'),
      penghapusan: hapus,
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
        'Finalkan atau batalkan semua draf pekerjaan sebelum tutup buku.',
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
            'saldo': e.value.saldo,
          },
      },
    };
    await db.insert('hasil_tutup_buku', {
      'periode_id': id,
      'data': jsonEncode(data),
    });
    for (final r in hutang) {
      await db.insert('piutang_tutup_buku', {'periode_id': id, ...r});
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
    'anggota',
    'kategori_pengeluaran',
    'kegiatan',
    'pekerjaan',
    'peserta_pekerjaan',
    'denda',
    'penerimaan_upah',
    'pembayaran_denda',
    'penghapusan_piutang',
    'pemasukan_lain',
    'pengeluaran',
    'pemindahan_dana',
    'hasil_tutup_buku',
    'piutang_tutup_buku',
    'log_audit',
  ];

  Future<Map<String, List<Baris>>> _salin(DatabaseExecutor db) async => {
    for (final t in _tabelBackup) t: await db.query(t),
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

  Future<void> pulihkan(String path) async {
    final backup = await _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    late Map<String, List<Baris>> data;
    try {
      final cek = await backup.rawQuery('PRAGMA quick_check');
      if (await backup.getVersion() != versi ||
          cek.length != 1 ||
          cek.single.values.single != 'ok') {
        throw const FormatException(
          'File bukan cadangan Pemuda Masjid yang didukung.',
        );
      }
      data = await _salin(backup);
    } finally {
      await backup.close();
    }
    await _ubah((txn) => _tulis(txn, data));
  }
}
