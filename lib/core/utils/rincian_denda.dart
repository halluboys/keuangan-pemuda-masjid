import '../database/app_database.dart';
import '../keuangan/hitung.dart';
import 'currency.dart';

String pemberiDenda(Baris denda) => denda.s('pemberi').isEmpty
    ? 'Pemberi kerja belum dicatat'
    : 'Pemberi kerja: ${denda.s('pemberi')}';

String sebabDenda(Baris denda) {
  final status = labelKehadiran.entries
      .where((e) => e.key.name == denda.s('kehadiran'))
      .firstOrNull;
  return status == null
      ? 'Kehadiran tidak tercatat'
      : 'Kehadiran: ${status.value}';
}

String caraHitungDenda(Baris denda) {
  final upah = denda.n('upah');
  final hari = denda.n('jumlah_hari');
  final hadir = denda.n('jumlah_hadir');
  final nominal = denda.n('nominal');
  if (upah <= 0 ||
      hari <= 0 ||
      hadir <= 0 ||
      dendaPerAnggota(upah, hari, hadir) != nominal) {
    return 'Nominal sesuai catatan: ${formatRupiah(nominal)}.';
  }
  return '${formatRupiah(upah)} ÷ $hari hari ÷ $hadir hadir = ${formatRupiah(nominal)}';
}
