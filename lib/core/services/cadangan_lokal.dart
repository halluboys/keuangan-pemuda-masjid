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

  Future<File> file(JenisCadanganLokal jenis) async =>
      File(p.join((await folderAplikasi()).path, 'cadangan', jenis.nama));

  Future<File> simpan(JenisCadanganLokal jenis) async {
    final tujuan = await file(jenis);
    await tujuan.parent.create(recursive: true);
    final sementara = await tujuan.parent.createTemp('salin-');
    try {
      final asal = p.join(sementara.path, jenis.nama);
      await store.cadangkan(asal);
      return await File(asal).rename(tujuan.path);
    } finally {
      await sementara.delete(recursive: true);
    }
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
