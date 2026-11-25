import 'package:flutter_test/flutter_test.dart';
import 'package:pemudamasjid/core/keuangan/hitung.dart';

void main() {
  test('denda menggunakan jumlah hadir dan dibulatkan ke rupiah', () {
    expect(dasarDenda(2000000, 19), 105263);
    expect(dasarDenda(2000000, 18), 111111);
    expect(dasarDenda(5, 2), 3);
    expect(() => dasarDenda(100, 0), throwsStateError);
  });

  test('sisa pembulatan dialokasikan ke kas', () {
    expect(alokasiDana(2105263, danaBawaan), {
      danaKegiatan: 842105,
      danaSosial: 631578,
      danaKas: 631580,
    });
  });

  test('alokasi atas 10 juta tercatat, bukan 8 juta diterima', () {
    final buku = hitungBuku(
      tercatat: 10000000,
      diterima: 8000000,
      persentase: danaBawaan,
    );
    expect(buku.piutang, 2000000);
    expect(buku.kas, 8000000);
    expect(buku.dana.values.map((d) => d.alokasi), [4000000, 3000000, 3000000]);
    expect(buku.seimbang, isTrue);
  });

  test('pelunasan lama hanya mengubah kas dan piutang', () {
    final buku = hitungBuku(
      tercatat: 0,
      diterima: 0,
      kasAwal: 8000000,
      piutangAwal: 2000000,
      diterimaLama: 2000000,
      persentase: danaBawaan,
      saldoAwal: {danaKegiatan: 4000000, danaSosial: 3000000, danaKas: 3000000},
      pengeluaran: {danaSosial: 500000},
    );
    expect(buku.tercatat, 0);
    expect(buku.dana[danaSosial]!.saldo, 2500000);
    expect(buku.kas, 9500000);
    expect(buku.piutang, 0);
    expect(buku.seimbang, isTrue);
  });
}
