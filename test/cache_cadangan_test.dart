import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pemudamasjid/core/services/cache_cadangan.dart';

void main() {
  test('pembersihan hanya menghapus ekspor cadangan', () async {
    final cache = await Directory.systemTemp.createTemp('cache-uji-');
    addTearDown(() => cache.delete(recursive: true));
    final sementara = await cache.createTemp('cadangan-');
    final berbagi = await Directory('${cache.path}/share_plus').create();
    final database = await File(
      '${berbagi.path}/Cadangan_Pemuda_Masjid_2026-10-10.db',
    ).create();
    final pdf = await File('${berbagi.path}/Laporan_Anggota.pdf').create();
    await bersihkanCacheCadangan(cache);
    expect(await sementara.exists(), isFalse);
    expect(await database.exists(), isFalse);
    expect(await pdf.exists(), isTrue);
    await bersihkanCacheCadangan(cache);
  });
}
