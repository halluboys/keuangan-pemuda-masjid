import 'package:flutter/services.dart';
import 'currency.dart';

int? parseWholeAmountInput(String text) =>
    int.tryParse(text.replaceAll('.', ''));

class WholeAmountInputFormatter extends TextInputFormatter {
  const WholeAmountInputFormatter();

  static final _pecahanKoma = RegExp(r',\s*[0-9]+\s*$');
  static final _pecahanTitik = RegExp(r'\.[0-9]{1,2}\s*$');
  static final _bukanAngka = RegExp(r'[^0-9]');
  static final _angka = RegExp(r'[0-9]');
  static final _tandaNegatif = RegExp(r'[-−(]');
  static const _batasDigit = 13;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed) return newValue;
    final text = newValue.text;
    final koma = _pecahanKoma.firstMatch(text);
    final titik = _pecahanTitik.firstMatch(text);
    final pemisah = titik?.start;
    final seleksi = oldValue.selection;
    final titikRibuanLama =
        pemisah != null &&
        oldValue.text.startsWith(text.substring(0, pemisah + 1)) &&
        (seleksi.isCollapsed ||
            seleksi.start > pemisah ||
            seleksi.end <= pemisah);
    final akhir = koma?.start ?? (titikRibuanLama ? null : pemisah);
    final bulat = akhir == null ? text : text.substring(0, akhir);
    final negatif = _tandaNegatif.hasMatch(bulat);
    final digit = bulat.replaceAll(_bukanAngka, '');
    final digitTerbatas = digit.substring(
      0,
      digit.length.clamp(0, _batasDigit),
    );
    final jumlah = int.tryParse(digitTerbatas);
    final hasil =
        '${negatif ? '-' : ''}${jumlah == null ? '' : formatRupiahInput(jumlah)}';
    final nolDiDepan = digitTerbatas.length - (jumlah?.toString().length ?? 0);

    int posisi(int offset) {
      if (offset < 0) return hasil.length;
      final sebelum = bulat.substring(0, offset.clamp(0, bulat.length));
      final digitSebelum = _angka.allMatches(sebelum).length - nolDiDepan;
      if (digitSebelum <= 0) {
        return negatif && _tandaNegatif.hasMatch(sebelum) ? 1 : 0;
      }
      final digitHasil = _angka.allMatches(hasil).toList();
      if (digitSebelum > digitHasil.length) return hasil.length;
      return digitHasil[digitSebelum - 1].end;
    }

    return TextEditingValue(
      text: hasil,
      selection: TextSelection(
        baseOffset: posisi(newValue.selection.baseOffset),
        extentOffset: posisi(newValue.selection.extentOffset),
        affinity: newValue.selection.affinity,
        isDirectional: newValue.selection.isDirectional,
      ),
    );
  }
}
