enum Kehadiran { hadir, tidakHadir, izin, sakit }

bool dikenaiDenda(Kehadiran status, {bool dendaIzin = true}) =>
    status == Kehadiran.tidakHadir || (dendaIzin && status == Kehadiran.izin);

const labelKehadiran = {
  Kehadiran.hadir: 'Hadir',
  Kehadiran.tidakHadir: 'Alpa',
  Kehadiran.izin: 'Izin',
  Kehadiran.sakit: 'Sakit',
};

String teksKehadiran(String nilai) =>
    labelKehadiran[Kehadiran.values.byName(nilai)]!;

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

int dendaPerAnggota(int upah, int jumlahHari, int hadir) {
  if (jumlahHari <= 0 || hadir <= 0) {
    throw StateError('Setiap hari kerja harus memiliki anggota yang hadir.');
  }
  return dasarDenda(upah, jumlahHari * hadir);
}

List<int> hitungDendaHarian(int upah, List<int> hadir) {
  if (hadir.isEmpty) {
    throw StateError('Setiap hari kerja harus memiliki anggota yang hadir.');
  }
  return [for (final n in hadir) dendaPerAnggota(upah, hadir.length, n)];
}

List<Map<int, int>> hitungDendaPesertaHarian(
  int upah,
  List<Map<int, Kehadiran>> hari, {
  bool dendaIzin = true,
}) {
  final dasar = hitungDendaHarian(upah, [
    for (final peserta in hari)
      peserta.values.where((status) => status == Kehadiran.hadir).length,
  ]);
  return [
    for (final (i, peserta) in hari.indexed)
      {
        for (final e in peserta.entries)
          if (dasar[i] > 0 && dikenaiDenda(e.value, dendaIzin: dendaIzin))
            e.key: dasar[i],
      },
  ];
}

Map<int, int> alokasiDana(int total, Map<int, int> persentase) {
  if (persentase.values.any((v) => v < 0) ||
      jumlah(persentase.values) != 10000) {
    throw StateError('Total persentase dana harus 100%.');
  }
  final hasil = persentase.map(
    (id, poin) => MapEntry(
      id,
      (total ~/ 10000) * poin + ((total % 10000) * poin) ~/ 10000,
    ),
  );
  final sisa = total - jumlah(hasil.values);
  final pembulatan = persentase.containsKey(danaKas)
      ? danaKas
      : (persentase.keys.toList()..sort((a, b) {
              final beda = persentase[b]!.compareTo(persentase[a]!);
              return beda == 0 ? a.compareTo(b) : beda;
            }))
            .first;
  hasil[pembulatan] = hasil[pembulatan]! + sisa;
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
  int pinjaman,
  int pengembalian,
  int saldo,
});

int saldoDariBukuTertutup(SaldoDana dana) =>
    dana.awal -
    dana.pengeluaran -
    dana.keluar -
    dana.penghapusan -
    dana.pinjaman +
    dana.pengembalian;

typedef Ringkasan = ({
  int tercatat,
  int diterima,
  int diterimaLama,
  int kas,
  int piutang,
  int piutangPinjaman,
  int pinjaman,
  int pengembalian,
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
  int piutangPinjamanAwal = 0,
  int diterimaLama = 0,
  Map<int, int> saldoAwal = const {},
  Map<int, int> pengeluaran = const {},
  Map<int, int> pindahMasuk = const {},
  Map<int, int> pindahKeluar = const {},
  Map<int, int> penghapusan = const {},
  Map<int, int> pinjaman = const {},
  Map<int, int> pengembalian = const {},
}) {
  final alokasi = alokasiDana(tercatat, persentase);
  final dana = <int, SaldoDana>{};
  for (final id in {
    ...alokasi.keys,
    ...saldoAwal.keys,
    ...pengeluaran.keys,
    ...pindahMasuk.keys,
    ...pindahKeluar.keys,
    ...penghapusan.keys,
    ...pinjaman.keys,
    ...pengembalian.keys,
  }) {
    final awal = saldoAwal[id] ?? 0;
    final biaya = pengeluaran[id] ?? 0;
    final masuk = pindahMasuk[id] ?? 0;
    final keluar = pindahKeluar[id] ?? 0;
    final hapus = penghapusan[id] ?? 0;
    final bagian = alokasi[id] ?? 0;
    final keluarPinjaman = pinjaman[id] ?? 0;
    final kembali = pengembalian[id] ?? 0;
    dana[id] = (
      awal: awal,
      alokasi: bagian,
      pengeluaran: biaya,
      masuk: masuk,
      keluar: keluar,
      penghapusan: hapus,
      pinjaman: keluarPinjaman,
      pengembalian: kembali,
      saldo:
          awal +
          bagian -
          biaya +
          masuk -
          keluar -
          hapus -
          keluarPinjaman +
          kembali,
    );
  }
  final biaya = jumlah(pengeluaran.values);
  final pinjamanBaru = jumlah(pinjaman.values);
  final kembali = jumlah(pengembalian.values);
  final piutangPinjaman = piutangPinjamanAwal + pinjamanBaru - kembali;
  final kas =
      kasAwal + diterima + diterimaLama - biaya - pinjamanBaru + kembali;
  final piutang =
      piutangAwal +
      tercatat -
      diterima -
      diterimaLama -
      jumlah(penghapusan.values) +
      pinjamanBaru -
      kembali;
  return (
    tercatat: tercatat,
    diterima: diterima,
    diterimaLama: diterimaLama,
    kas: kas,
    piutang: piutang,
    piutangPinjaman: piutangPinjaman,
    pinjaman: pinjamanBaru,
    pengembalian: kembali,
    pengeluaran: biaya,
    dana: Map.unmodifiable(dana),
    seimbang:
        jumlah(dana.values.map((d) => d.saldo)) + piutangPinjaman ==
        kas + piutang,
  );
}
