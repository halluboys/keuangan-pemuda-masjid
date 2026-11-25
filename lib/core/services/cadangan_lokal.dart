import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/app_database.dart';

enum JenisCadanganLokal {
  tutupBuku('Cadangan_setelah_tutup_buku.db'),
  sebelumImpor('Cadangan_sebelum_impor.db');

  const JenisCadanganLokal(this.nama);
  final String nama;
}

class CadanganLokal {
  CadanganLokal(
    this.store, {
    this.folderAplikasi = getApplicationSupportDirectory,
  });
  final AppDatabase store;
  final Future<Directory> Function() folderAplikasi;
  static const batasSalinanImpor = 3;

  Future<File> file(JenisCadanganLokal jenis) async =>
      File(p.join((await folderAplikasi()).path, 'cadangan', jenis.nama));

  Future<List<File>> daftar(JenisCadanganLokal jenis) async {
    final tujuan = await file(jenis);
    if (!await tujuan.parent.exists()) return [];
    final awalan = '${p.basenameWithoutExtension(jenis.nama)}_';
    final hasil = <(File, DateTime)>[];
    await for (final entri in tujuan.parent.list(followLinks: false)) {
      if (entri is! File) continue;
      final nama = p.basename(entri.path);
      if (nama == jenis.nama ||
          (jenis == JenisCadanganLokal.sebelumImpor &&
              nama.startsWith(awalan) &&
              nama.endsWith('.db'))) {
        hasil.add((entri, await entri.lastModified()));
      }
    }
    hasil.sort((a, b) {
      final waktu = b.$2.compareTo(a.$2);
      return waktu == 0 ? b.$1.path.compareTo(a.$1.path) : waktu;
    });
    return [for (final (f, _) in hasil) f];
  }

  Future<File> simpan(JenisCadanganLokal jenis) async {
    var tujuan = await file(jenis);
    await tujuan.parent.create(recursive: true);
    final sementara = await tujuan.parent.createTemp('salin-');
    try {
      final asal = p.join(sementara.path, jenis.nama);
      await store.cadangkan(asal);
      if (jenis == JenisCadanganLokal.sebelumImpor) {
        final waktu = DateTime.now().toUtc().microsecondsSinceEpoch;
        final acak = p.basename(sementara.path).substring('salin-'.length);
        tujuan = File(
          p.join(
            tujuan.parent.path,
            '${p.basenameWithoutExtension(jenis.nama)}_${waktu}_$acak.db',
          ),
        );
        await tujuan.create(exclusive: true);
        try {
          await File(asal).rename(tujuan.path);
        } catch (_) {
          await tujuan.delete();
          rethrow;
        }
        return tujuan;
      }
      return await File(asal).rename(tujuan.path);
    } finally {
      await sementara.delete(recursive: true);
    }
  }

  Future<bool> pulihkan(
    String sumber, {
    Future<bool> Function()? konfirmasi,
  }) async {
    const jenis = JenisCadanganLokal.sebelumImpor;
    late File baru;
    final berhasil = await store.pulihkan(
      sumber,
      konfirmasi: konfirmasi,
      cadangkanSebelum: () async => baru = await simpan(jenis),
    );
    if (!berhasil) return false;

    final simpanPath = {
      p.normalize(p.absolute(baru.path)),
      p.normalize(p.absolute(sumber)),
    };
    try {
      final salinan = await daftar(jenis);
      final cadanganLama = salinan.where(
        (f) => !simpanPath.contains(p.normalize(p.absolute(f.path))),
      );
      final sisa = batasSalinanImpor - (salinan.length - cadanganLama.length);
      for (final f in cadanganLama.skip(sisa)) {
        await f.delete();
      }
    } on FileSystemException {
      // Impor sudah tersimpan; retensi dicoba lagi saat impor selanjutnya.
    }
    return true;
  }

  Future<bool> tutupBuku(int periode, String tanggal) async {
    await store.tutupBuku(periode, tanggal);
    try {
      await simpan(JenisCadanganLokal.tutupBuku);
      return true;
    } on Exception {
      return false;
    }
  }
}
