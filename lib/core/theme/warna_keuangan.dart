abstract final class WarnaKeuangan {
  static const kas = 0xFF1457AB;
  static const pemasukan = 0xFF007041;
  static const pengeluaran = 0xFFB72232;
  static const upah = 0xFFA74600;
  static const denda = 0xFF6932A8;
  static const piutang = 0xFF9C2465;
  static const pinjaman = 0xFF006D77;
  static const dana = [kas, pemasukan, denda, upah, pinjaman];

  static int untukDana(int id) => dana[(id - 1) % dana.length];
}
