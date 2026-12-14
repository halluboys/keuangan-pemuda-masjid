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

  test(
    'denda harian membagi total upah merata lalu membagi dengan jumlah hadir',
    () {
      expect(hitungDendaHarian(2000000, [15, 19]), [66667, 52632]);
      expect(hitungDendaHarian(3000000, [19, 18, 16]), [52632, 55556, 62500]);
      expect(hitungDendaHarian(2000000, [19]), [105263]);
      expect(hitungDendaHarian(2000000, [1]), [2000000]);
      expect(hitungDendaHarian(2000000, [2]), [1000000]);
      expect(hitungDendaHarian(2000000, [1, 2]), [1000000, 500000]);
      expect(hitungDendaHarian(1, [1, 1]), [1, 1]);
      expect(hitungDendaHarian(5, [3, 1]), [1, 3]);
      expect(() => hitungDendaHarian(2000000, [15, 0]), throwsStateError);
      expect(
        hitungDendaPesertaHarian(1, [
          {
            1: Kehadiran.hadir,
            2: Kehadiran.hadir,
            3: Kehadiran.hadir,
            4: Kehadiran.izin,
          },
        ]),
        [<int, int>{}],
      );
      expect(
        hitungDendaPesertaHarian(1200000, [
          {
            1: Kehadiran.hadir,
            2: Kehadiran.izin,
            3: Kehadiran.sakit,
            4: Kehadiran.tidakHadir,
          },
          {
            1: Kehadiran.hadir,
            2: Kehadiran.hadir,
            3: Kehadiran.izin,
            4: Kehadiran.sakit,
          },
        ]),
        [
          {2: 600000, 4: 600000},
          {3: 300000},
        ],
      );
    },
  );

  test('lima dana termasuk tanpa Kas tetap membagi seluruh rupiah', () {
    expect(alokasiDana(101, {1: 4000, 2: 2000, 4: 1500, 5: 1500, 6: 1000}), {
      1: 41,
      2: 20,
      4: 15,
      5: 15,
      6: 10,
    });
    expect(() => alokasiDana(101, {1: 4000, 2: 6001}), throwsStateError);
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
