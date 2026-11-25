import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pemudamasjid/core/utils/whole_amount_input_formatter.dart';

void main() {
  test('nominal negatif yang ditempel tidak menjadi nominal positif', () {
    const formatter = WholeAmountInputFormatter();
    for (final text in ['-150.000', 'Rp -150.000', '−150.000', '(150.000)']) {
      final hasil = formatter.formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(text: text),
      );
      expect(parseWholeAmountInput(hasil.text) ?? 0, lessThanOrEqualTo(0));
    }
  });
}
