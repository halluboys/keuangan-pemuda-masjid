enum Kehadiran { hadir, tidakHadir, izin }

const danaKegiatan = 1;
const danaSosial = 2;
const danaKas = 3;
const danaBawaan = {danaKegiatan: 4000, danaSosial: 3000, danaKas: 3000};

int dasarDenda(int upah, int hadir) {
  if (upah <= 0 || hadir <= 0) {
    throw StateError('Pekerjaan harus memiliki upah dan anggota yang hadir.');
  }
  final sisa = upah % hadir;
  return upah ~/ hadir + (sisa >= (hadir + 1) ~/ 2 ? 1 : 0);
}

Map<int, int> alokasiDana(int total, Map<int, int> persentase) {
  if (persentase.length != danaBawaan.length ||
      !danaBawaan.keys.every(persentase.containsKey) ||
      persentase.values.any((v) => v < 0) ||
      jumlah(persentase.values) != 10000) {
    throw StateError('Total persentase ketiga dana harus 100%.');
  }
  final hasil = persentase.map(
    (id, poin) => MapEntry(
      id,
      (total ~/ 10000) * poin + ((total % 10000) * poin) ~/ 10000,
    ),
  );
  hasil[danaKas] = hasil[danaKas]! + total - jumlah(hasil.values);
  return hasil;
}

int jumlah(Iterable<int> nilai) => nilai.fold(0, (a, b) => a + b);

typedef SaldoDana = ({
  int awal,
  int alokasi,
  int pengeluaran,
  int masuk,
  int keluar,
  int penghapusan,
  int saldo,
});

void cekDanaLiburan(SaldoDana kegiatan, int dana, int nominal) {
  final tersedia =
      kegiatan.awal -
      kegiatan.pengeluaran -
      kegiatan.keluar -
      kegiatan.penghapusan;
  if (dana != danaKegiatan || nominal > tersedia) {
    throw StateError(
      'Liburan hanya boleh menggunakan sisa Dana Kegiatan & Liburan dari buku yang sudah ditutup.',
    );
  }
}

typedef Ringkasan = ({
  int tercatat,
  int diterima,
  int diterimaLama,
  int kas,
  int piutang,
  int pengeluaran,
  Map<int, SaldoDana> dana,
  bool seimbang,
});

Ringkasan hitungBuku({
  required int tercatat,
  required int diterima,
  required Map<int, int> persentase,
  int kasAwal = 0,
  int piutangAwal = 0,
  int diterimaLama = 0,
  Map<int, int> saldoAwal = const {},
  Map<int, int> pengeluaran = const {},
  Map<int, int> pindahMasuk = const {},
  Map<int, int> pindahKeluar = const {},
  Map<int, int> penghapusan = const {},
}) {
  final alokasi = alokasiDana(tercatat, persentase);
  final dana = <int, SaldoDana>{};
  for (final id in alokasi.keys) {
    final awal = saldoAwal[id] ?? 0;
    final biaya = pengeluaran[id] ?? 0;
    final masuk = pindahMasuk[id] ?? 0;
    final keluar = pindahKeluar[id] ?? 0;
    final hapus = penghapusan[id] ?? 0;
    dana[id] = (
      awal: awal,
      alokasi: alokasi[id]!,
      pengeluaran: biaya,
      masuk: masuk,
      keluar: keluar,
      penghapusan: hapus,
      saldo: awal + alokasi[id]! - biaya + masuk - keluar - hapus,
    );
  }
  final biaya = jumlah(pengeluaran.values);
  final kas = kasAwal + diterima + diterimaLama - biaya;
  final piutang =
      piutangAwal +
      tercatat -
      diterima -
      diterimaLama -
      jumlah(penghapusan.values);
  return (
    tercatat: tercatat,
    diterima: diterima,
    diterimaLama: diterimaLama,
    kas: kas,
    piutang: piutang,
    pengeluaran: biaya,
    dana: Map.unmodifiable(dana),
    seimbang: jumlah(dana.values.map((d) => d.saldo)) == kas + piutang,
  );
}
