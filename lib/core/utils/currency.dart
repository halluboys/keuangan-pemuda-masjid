import 'package:intl/intl.dart';

final _rupiahFormat = NumberFormat.currency(
  locale: 'id_ID',
  symbol: 'Rp ',
  decimalDigits: 0,
);

String formatRupiah(num amount) => _rupiahFormat.format(amount);

String formatRupiahShort(num amount) {
  if (amount >= 1000000000) {
    return 'Rp ${(amount / 1000000000).toStringAsFixed(1)} M';
  }
  if (amount >= 1000000) {
    return 'Rp ${(amount / 1000000).toStringAsFixed(1)} Jt';
  }
  if (amount >= 1000) return 'Rp ${(amount / 1000).toStringAsFixed(0)} Rb';
  return formatRupiah(amount);
}

double parseRupiah(String text) {
  final cleaned = text.replaceAll(RegExp(r'[^0-9]'), '');
  return double.tryParse(cleaned) ?? 0;
}

/// Format int to string with dot separator for input fields (e.g. 1.500.000)
String formatRupiahInput(int value) {
  final str = value.toString();
  final result = StringBuffer();
  int count = 0;
  for (int i = str.length - 1; i >= 0; i--) {
    result.write(str[i]);
    count++;
    if (count % 3 == 0 && i > 0) result.write('.');
  }
  return result.toString().split('').reversed.join();
}
