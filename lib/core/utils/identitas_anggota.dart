import '../database/app_database.dart';

(String, String) _kunci(Baris anggota) =>
    (anggota.s('nama').trim().toLowerCase(), anggota.s('no_hp').trim());

String _nomor(Baris anggota) => 'Anggota #${anggota.n('id')}';

Map<int, String> rincianPemilihAnggota(List<Baris> anggota) {
  final ditemukan = <(String, String), int>{};
  for (final a in anggota) {
    ditemukan.update(_kunci(a), (jumlah) => jumlah + 1, ifAbsent: () => 1);
  }
  return {
    for (final a in anggota)
      a.n('id'): [
        if (_kunci(a).$2.isNotEmpty) _kunci(a).$2,
        if (_kunci(a).$2.isEmpty || ditemukan[_kunci(a)]! > 1) _nomor(a),
      ].join(' · '),
  };
}

String namaAnggotaLaporan(Baris anggota, List<Baris> semuaAnggota) {
  final kunci = _kunci(anggota);
  final senama = semuaAnggota.any(
    (a) => a.n('id') != anggota.n('id') && _kunci(a) == kunci,
  );
  return senama
      ? '${anggota.s('nama')} (${_nomor(anggota)})'
      : anggota.s('nama');
}

Future<List<Baris>> muatIdentitasAnggota(AppDatabase store) =>
    store.baca('SELECT id, nama, no_hp FROM anggota');

final _polaNomor = RegExp(r'^(?:anggota\s*#\s*|#\s*)?([0-9]+)$');

Iterable<Baris> cariAnggota(List<Baris> anggota, String cari) {
  final kunci = cari.trim().toLowerCase();
  final nomor = _polaNomor.firstMatch(kunci);
  if (nomor != null) {
    final id = int.tryParse(nomor.group(1)!);
    final cocok = anggota.where((a) => a.n('id') == id).firstOrNull;
    if (cocok != null) return [cocok];
    if (kunci.contains('#')) return const [];
  }
  return anggota.where(
    (a) => [
      a.s('nama'),
      a.s('kode'),
      a.s('no_hp'),
    ].any((teks) => teks.toLowerCase().contains(kunci)),
  );
}
