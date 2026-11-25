import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<void> bersihkanCacheCadangan([Directory? cache]) async {
  final folder = cache ?? await getTemporaryDirectory();
  if (!await folder.exists()) return;
  await for (final entri in folder.list(followLinks: false)) {
    if (entri is Directory && p.basename(entri.path).startsWith('cadangan-')) {
      await entri.delete(recursive: true);
    }
  }
  final berbagi = Directory(p.join(folder.path, 'share_plus'));
  if (!await berbagi.exists()) return;
  await for (final entri in berbagi.list(followLinks: false)) {
    final nama = p.basename(entri.path);
    if (entri is File &&
        nama.startsWith('Cadangan_Pemuda_Masjid_') &&
        nama.endsWith('.db')) {
      await entri.delete();
    }
  }
}
