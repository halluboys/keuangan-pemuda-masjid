abstract final class WarnaKeuangan {
  static const kas = 0xFF215F9A;
  static const pemasukan = 0xFF23704A;
  static const pengeluaran = 0xFFA23945;
  static const upah = 0xFF975015;
  static const denda = 0xFF7047A1;
  static const pinjaman = 0xFF356B75;
  static const dana = [
    0xFF215F9A,
    0xFF23704A,
    0xFF7047A1,
    0xFF975015,
    0xFF356B75,
  ];

  static int untukDana(int id) => dana[(id - 1) % dana.length];
}
