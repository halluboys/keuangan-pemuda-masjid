import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../database/app_database.dart';
import '../keuangan/hitung.dart';
import '../theme/warna_keuangan.dart';
import '../utils/currency.dart';
import '../utils/date.dart';
import '../utils/identitas_anggota.dart';
import '../utils/rincian_denda.dart';
import 'data_laporan.dart';

typedef BerkasPdf = ({String nama, Uint8List bytes});

String _uang(int nominal) => formatRupiah(nominal);

pw.Text _dendaBelum(int nominal, {bool tebal = false}) => pw.Text(
  _uang(nominal),
  textAlign: pw.TextAlign.right,
  style: pw.TextStyle(
    fontSize: 8,
    fontWeight: tebal ? pw.FontWeight.bold : pw.FontWeight.normal,
    color: nominal > 0 ? PdfColor.fromInt(WarnaKeuangan.pengeluaran) : null,
  ),
);

String _tanggal(String teks) {
  final waktu = DateTime.tryParse(teks);
  return waktu == null ? '—' : formatTanggalPendek(waktu);
}

String _aman(String nama) => nama
    .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '')
    .charactersTerbatas(45);

extension on String {
  String charactersTerbatas(int batas) =>
      length > batas ? substring(0, batas) : this;
}

Future<pw.Document> _dokumen() async {
  final biasa = await rootBundle.load(
    'assets/fonts/poppins/Poppins-Regular.ttf',
  );
  final tebal = await rootBundle.load('assets/fonts/poppins/Poppins-Bold.ttf');
  return pw.Document(
    theme: pw.ThemeData.withFont(
      base: pw.Font.ttf(biasa),
      bold: pw.Font.ttf(tebal),
    ),
  );
}

pw.Widget _judul(String judul) => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 14, bottom: 5),
  child: pw.Text(
    judul,
    style: pw.TextStyle(
      fontSize: 12,
      fontWeight: pw.FontWeight.bold,
      color: PdfColors.blue900,
    ),
  ),
);

pw.Widget _tabel(
  List<String> kepala,
  List<List<Object>> isi, {
  int? kategori,
  bool tebalAkhir = false,
  int? kolomAngka,
  double jarakBaris = 4,
}) => isi.isEmpty
    ? pw.Text('Tidak ada catatan.', style: const pw.TextStyle(fontSize: 9))
    : pw.TableHelper.fromTextArray(
        headers: kepala,
        data: isi,
        border: pw.TableBorder.all(color: PdfColors.grey300, width: .4),
        headerDecoration: pw.BoxDecoration(
          color: kategori == null
              ? PdfColors.blue900
              : PdfColor.fromInt(kategori),
        ),
        headerStyle: pw.TextStyle(
          fontSize: 8,
          color: PdfColors.white,
          fontWeight: pw.FontWeight.bold,
        ),
        cellStyle: const pw.TextStyle(fontSize: 8),
        cellAlignments: {
          if (kolomAngka != null)
            for (var i = kolomAngka; i < kepala.length; i++)
              i: pw.Alignment.centerRight,
        },
        textStyleBuilder: tebalAkhir
            ? (_, __, baris) => pw.TextStyle(
                fontSize: 8,
                fontWeight: baris == isi.length
                    ? pw.FontWeight.bold
                    : pw.FontWeight.normal,
              )
            : null,
        cellPadding: pw.EdgeInsets.symmetric(
          horizontal: 4,
          vertical: jarakBaris,
        ),
        oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
      );

pw.Widget _tandaTangan() => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 20),
  child: pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
    children: [
      for (final jabatan in ['Ketua', 'Bendahara'])
        pw.Column(
          children: [
            pw.Text(jabatan),
            pw.SizedBox(height: 42),
            pw.Text('(____________________)'),
          ],
        ),
    ],
  ),
);

@visibleForTesting
String rentangPdf(FilterLaporan filter, DateTime hariIni) {
  final buku = filter.buku;
  final awal = DateTime.parse(buku?.s('tanggal_buka') ?? filter.dari);
  final akhir = buku == null
      ? DateTime.parse(filter.sampai)
      : DateTime.tryParse(buku.s('tanggal_tutup')) ?? hariIni;
  return '${formatTanggal(awal)} – ${formatTanggal(akhir)}';
}

pw.MultiPage _halaman(
  DataLaporan data,
  String judul,
  List<pw.Widget> isi,
  DateTime hariIni,
) {
  final logo = data.logo == null ? null : pw.MemoryImage(data.logo!);
  return pw.MultiPage(
    maxPages: 500,
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(30),
    header: (_) => pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 9),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.blue800)),
      ),
      child: pw.Row(
        children: [
          if (logo != null) ...[
            pw.Image(logo, width: 36, height: 36, fit: pw.BoxFit.contain),
            pw.SizedBox(width: 9),
          ],
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  data.nama,
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                if (data.alamat.isNotEmpty)
                  pw.Text(data.alamat, style: const pw.TextStyle(fontSize: 8)),
                pw.Text(judul, style: const pw.TextStyle(fontSize: 10)),
              ],
            ),
          ),
        ],
      ),
    ),
    footer: (context) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text(
        'Halaman ${context.pageNumber} / ${context.pagesCount}',
        style: const pw.TextStyle(fontSize: 8),
      ),
    ),
    build: (_) => [
      pw.SizedBox(height: 8),
      if (data.filter.buku case final buku?)
        pw.Text(
          buku.s('nama'),
          style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
        ),
      pw.Text(
        rentangPdf(data.filter, hariIni),
        style: const pw.TextStyle(fontSize: 10),
      ),
      if (data.resmi)
        pw.Text(
          'RESMI — hasil tutup buku',
          style: const pw.TextStyle(fontSize: 8),
        )
      else if (data.filter.buku != null)
        pw.Text(
          'SEMENTARA — periode belum ditutup',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.blue800),
        )
      else
        pw.Text(
          'Laporan rentang tanggal; bukan pengganti hasil resmi tutup buku.',
          style: const pw.TextStyle(fontSize: 8),
        ),
      ...isi,
      _tandaTangan(),
    ],
  );
}

Future<BerkasPdf> buatPdfAnggota(
  AppDatabase store,
  DataLaporan data,
  Baris anggota, {
  List<Baris>? identitasAnggota,
}) async {
  final a =
      data.anggota.where((r) => r.n('id') == anggota.n('id')).firstOrNull ??
      anggota;
  final id = a.n('id');
  final kerja = await riwayatAnggota(store, id, data.filter);
  final denda = data.denda.where((d) => d.n('anggota_id') == id).toList();
  final pembayaran = data.pembayaran
      .where((r) => r.n('anggota_id') == id)
      .toList();
  final rekap = data.rekapDendaAnggota(id);
  final adaPenghapusan = denda.any((d) => d.n('dihapus') != 0);
  final namaBuku = data.filter.buku?.s('nama') ?? data.filter.label;
  final identitas = namaAnggotaLaporan(
    a,
    identitasAnggota ?? await muatIdentitasAnggota(store),
  );
  final judul = 'Laporan $identitas';
  final namaBerkas = 'Laporan ${a.s('nama')} $namaBuku';
  final dok = await _dokumen();
  dok.addPage(
    _halaman(data, judul, [
      _judul('Identitas anggota'),
      pw.Text(identitas),
      if (a.s('no_hp').isNotEmpty) pw.Text(a.s('no_hp')),
      pw.Text(a.n('aktif') == 1 ? 'Aktif' : 'Nonaktif'),
      _judul('Denda anggota'),
      if (rekap.adaDenda) ...[
        _tabel(
          ['Ringkasan', 'Jumlah'],
          [
            for (final e in rekap.rincian.entries)
              [
                e.key,
                e.key == 'Belum masuk'
                    ? _dendaBelum(e.value, tebal: true)
                    : _uang(e.value),
              ],
          ],
          kategori: WarnaKeuangan.denda,
          tebalAkhir: true,
          kolomAngka: 1,
        ),
        _catatan(
          [
            '${_uang(rekap.awal)} sisa sebelumnya',
            '+ ${_uang(rekap.dibebankan)} denda baru',
            '− ${_uang(rekap.dibayar)} sudah dibayar',
            if (rekap.dihapus != 0) '− ${_uang(rekap.dihapus)} dihapus',
            '= ${_uang(rekap.sisa)} belum masuk.',
          ].join(' '),
          warna: rekap.sisa > 0 ? WarnaKeuangan.pengeluaran : null,
        ),
      ] else
        _catatan('Tidak ada denda sampai akhir periode.'),
      _judul('Ringkasan kehadiran'),
      _tabel(
        ['Hari kerja', 'Hadir', 'Alpa', 'Izin', 'Sakit'],
        [
          [
            '${kerja.length}',
            '${kerja.where((r) => r.s('hadir') == Kehadiran.hadir.name).length}',
            '${kerja.where((r) => r.s('hadir') == Kehadiran.tidakHadir.name).length}',
            '${kerja.where((r) => r.s('hadir') == Kehadiran.izin.name).length}',
            '${kerja.where((r) => r.s('hadir') == Kehadiran.sakit.name).length}',
          ],
        ],
      ),
      pw.NewPage(freeSpace: 76),
      _judul('Riwayat pekerjaan dan kehadiran'),
      _tabel(
        ['Tanggal', 'Pekerjaan', 'Kehadiran', 'Denda'],
        [
          for (final r in kerja)
            [
              _tanggal(r.s('tanggal')),
              r.s('nama'),
              teksKehadiran(r.s('hadir')),
              _uang(r.n('denda')),
            ],
        ],
      ),
      if (rekap.adaDenda) ...[
        pw.NewPage(freeSpace: 180),
        _judul('Denda baru pada periode laporan'),
        _tabel(
          [
            'Hari kerja',
            'Pekerjaan dan perhitungan',
            'Seharusnya',
            'Sudah dibayar',
            if (adaPenghapusan) 'Dihapus',
            'Belum',
          ],
          [
            for (final d in denda)
              [
                [
                  if (d.n('hari_ke') > 0) 'Hari ke-${d.n('hari_ke')}',
                  _tanggal(d.s('tanggal')),
                ].join('\n'),
                [
                  d.s('nama'),
                  pemberiDenda(d),
                  sebabDenda(d),
                  caraHitungDenda(d),
                ].join('\n'),
                _uang(d.n('nominal')),
                _uang(d.n('dibayar')),
                if (adaPenghapusan) _uang(d.n('dihapus')),
                _dendaBelum(d.n('nominal') - d.n('dibayar') - d.n('dihapus')),
              ],
          ],
          kategori: WarnaKeuangan.denda,
          kolomAngka: 2,
        ),
        pw.NewPage(freeSpace: 76),
        _judul('Uang masuk — pembayaran denda'),
        _tabel(
          ['Tanggal', 'Keterangan', 'Jumlah'],
          [
            for (final r in pembayaran)
              [_tanggal(r.s('tanggal')), r.s('nama'), _uang(r.n('nominal'))],
          ],
          kategori: WarnaKeuangan.pemasukan,
          kolomAngka: 2,
        ),
      ],
      pw.SizedBox(height: 10),
      pw.Text(
        'Upah borongan masuk ke kas organisasi saat dibayar. Untuk pekerjaan baru, Alpa dan Izin dikenai denda; Sakit tidak. Denda per hari = total upah ÷ jumlah hari kerja ÷ jumlah anggota yang hadir hari itu. Nominal lama mengikuti catatan saat dibukukan.',
        style: const pw.TextStyle(fontSize: 9),
      ),
    ], DateTime.parse(store.hariIni)),
  );
  return (
    nama:
        '${namaBerkas.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()}.pdf',
    bytes: await dok.save(),
  );
}

Iterable<pw.Widget> _pekerjaan(DataLaporan d) => [
  pw.NewPage(freeSpace: 76),
  _judul('Rekap pekerjaan'),
  _tabel(
    [
      'Mulai',
      'Nama pekerjaan',
      'Pemberi kerja',
      'Upah',
      'Diterima',
      'Hari kerja',
    ],
    [
      for (final r in d.pekerjaan)
        [
          _tanggal(r.s('tanggal')),
          r.s('nama'),
          r.s('pemberi'),
          _uang(r.n('nominal')),
          _uang(r.n('diterima')),
          '${r.n('hari')}',
        ],
    ],
    kategori: WarnaKeuangan.pemasukan,
  ),
  pw.NewPage(freeSpace: 76),
  _judul('Kehadiran dan denda per hari kerja'),
  _tabel(
    [
      'Tanggal kerja',
      'Pekerjaan',
      'Hadir',
      'Alpa',
      'Izin',
      'Sakit',
      'Total denda',
    ],
    [
      for (final hari in d.hariKerja)
        [
          _tanggal(hari.s('tanggal')),
          hari.s('nama'),
          for (final kolom in ['hadir', 'absen', 'izin', 'sakit'])
            '${hari.n(kolom)}',
          _uang(hari.n('denda')),
        ],
    ],
  ),
];

Iterable<pw.Widget> _pengeluaran(DataLaporan d, {bool ringkas = false}) {
  final jarakBaris = ringkas ? 2.5 : 4.0;
  List<List<String>> subtotal(String k) {
    final jumlah = <String, int>{};
    for (final r in d.pengeluaran) {
      final nama = r.s(k).isEmpty ? 'Tanpa kegiatan' : r.s(k);
      jumlah.update(
        nama,
        (v) => v + r.n('nominal'),
        ifAbsent: () => r.n('nominal'),
      );
    }
    return [
      for (final e in jumlah.entries) [e.key, _uang(e.value)],
    ];
  }

  return [
    pw.NewPage(freeSpace: 76),
    _judul('Rekap pengeluaran'),
    _tabel(
      ['Tanggal', 'Nama', 'Kategori', 'Kegiatan', 'Dana', 'Nominal'],
      [
        for (final r in d.pengeluaran)
          [
            _tanggal(r.s('tanggal')),
            r.s('nama'),
            r.s('kategori'),
            r.s('kegiatan'),
            r.s('dana'),
            _uang(r.n('nominal')),
          ],
      ],
      kategori: WarnaKeuangan.pengeluaran,
      jarakBaris: jarakBaris,
    ),
    for (final (k, label) in [
      ('kategori', 'kategori'),
      ('kegiatan', 'kegiatan'),
      ('dana', 'dana'),
    ]) ...[
      pw.NewPage(
        freeSpace: subtotal(k).length <= 4
            ? ringkas && k == 'dana'
                  ? 180
                  : 130
            : 76,
      ),
      _judul('Subtotal per $label'),
      _tabel(
        ['Nama', 'Nominal'],
        subtotal(k),
        kategori: WarnaKeuangan.pengeluaran,
        jarakBaris: jarakBaris,
      ),
    ],
  ];
}

@visibleForTesting
({int diterima, int selisih}) ringkasanKasPdf(DataLaporan data) {
  final diterima = data.sudahDiterima;
  final subtotal =
      data.kasAwal +
      data.saldoAwal +
      diterima +
      data.penerimaanLama -
      data.biaya -
      data.pinjamanDiberikan +
      data.pengembalianPinjaman;
  return (diterima: diterima, selisih: data.ringkas.kas - subtotal);
}

typedef RekapDanaPdf = ({
  String nama,
  int? dana,
  int poin,
  int lama,
  int dapat,
  int dipakai,
  int lainnya,
  int sisa,
  int tersedia,
  int terpakai,
  int pindah,
  int pinjaman,
  int dihapus,
  int belum,
  int kas,
});

@visibleForTesting
List<RekapDanaPdf> rekapPerDanaPdf(DataLaporan data) {
  final totalBelum = data.ringkas.piutang - data.ringkas.piutangPinjaman;
  RekapDanaPdf baris(String nama, int? dana, int poin, SaldoDana saldo) {
    final belum = dana == null ? totalBelum : data.piutangPerDana[dana] ?? 0;
    return (
      nama: nama,
      dana: dana,
      poin: poin,
      lama: saldo.awal,
      dapat: saldo.alokasi,
      dipakai: saldo.pengeluaran,
      lainnya:
          saldo.masuk +
          saldo.pengembalian -
          saldo.keluar -
          saldo.pinjaman -
          saldo.penghapusan,
      sisa: saldo.saldo,
      tersedia: saldo.awal + saldo.alokasi + saldo.masuk + saldo.pengembalian,
      terpakai:
          saldo.pengeluaran + saldo.keluar + saldo.pinjaman + saldo.penghapusan,
      pindah: saldo.masuk - saldo.keluar,
      pinjaman: saldo.pinjaman - saldo.pengembalian,
      dihapus: saldo.penghapusan,
      belum: belum,
      kas: saldo.saldo - belum,
    );
  }

  return [
    for (final d in data.dana)
      baris(
        d.s('nama'),
        d.n('dana_id'),
        d.n('basis_poin'),
        data.ringkas.dana[d.n('dana_id')]!,
      ),
    if (data.dana.isNotEmpty)
      baris(
        'Total',
        null,
        jumlah(data.dana.map((d) => d.n('basis_poin'))),
        data.totalDana,
      ),
  ];
}

String _mutasiDana(int nominal) => switch (nominal) {
  > 0 => '+ ${_uang(nominal)}',
  < 0 => '− ${_uang(-nominal)}',
  _ => '—',
};

Iterable<pw.Widget> _pembagianDanaPdf(DataLaporan data) sync* {
  final rekap = rekapPerDanaPdf(data);
  final adaAwal = rekap.any((r) => r.lama != 0);
  final adaPindah = rekap.any((r) => r.pindah != 0);
  final adaPinjaman = rekap.any((r) => r.pinjaman != 0);
  final adaHapus = rekap.any((r) => r.dihapus != 0);
  yield _tabel(
    [
      'Dana',
      'Persen',
      if (adaAwal) 'Saldo awal',
      'Dapat',
      'Dipakai',
      if (adaPindah) 'Pindah dana',
      if (adaPinjaman) 'Pinjaman',
      if (adaHapus) 'Dihapus',
      'Sisa',
    ],
    [
      for (final r in rekap)
        [
          r.nama,
          '${(r.poin / 100).toStringAsFixed(r.poin % 100 == 0 ? 0 : 2).replaceAll('.', ',')}%',
          if (adaAwal) _uang(r.lama),
          _uang(r.dapat),
          _mutasiDana(-r.dipakai),
          if (adaPindah) _mutasiDana(r.pindah),
          if (adaPinjaman) _mutasiDana(-r.pinjaman),
          if (adaHapus) _mutasiDana(-r.dihapus),
          _uang(r.sisa),
        ],
    ],
    tebalAkhir: true,
    kolomAngka: 1,
  );
  if (rekap.isEmpty) return;
  if (adaPinjaman) {
    yield _catatan(
      'Pinjaman di sini adalah yang diberikan dikurangi yang sudah kembali.',
    );
  }
  yield pw.NewPage(freeSpace: 92);
  yield _judul('Uang kas per dana');
  yield _tabel(
    ['Dana', 'Sisa', 'Belum masuk', 'Sudah ada di kas'],
    [
      for (final r in rekap)
        [r.nama, _uang(r.sisa), _uang(r.belum), _uang(r.kas)],
    ],
    tebalAkhir: true,
    kolomAngka: 1,
  );
  yield _catatan(
    'Sisa dikurangi bagian upah dan denda yang belum dibayar, sesuai persentase dana pada buku asalnya.',
  );
}

Iterable<pw.Widget> _belumMasukPdf(DataLaporan data, int total) sync* {
  final jenis = {
    'upah': 'Upah belum dibayar',
    'denda': labelPiutang['denda']!,
    'pinjaman': 'Pinjaman belum kembali',
  };
  final kelompok = <String, List<Baris>>{};
  for (final p in data.piutang) {
    (kelompok[p.s('jenis')] ??= []).add(p);
  }
  if (kelompok.isEmpty) {
    yield pw.NewPage(freeSpace: 78);
    yield _judul('Belum masuk');
  }
  var pertama = true;
  for (final k in {...jenis.keys, ...kelompok.keys}) {
    final baris = kelompok[k];
    if (baris == null) continue;
    final subtotal = jumlah(baris.map((p) => p.n('sisa')));
    final isi = <pw.Widget>[
      if (pertama) _judul('Belum masuk'),
      _judul(jenis[k] ?? 'Piutang lain'),
      _tabel(
        ['Nama', 'Sisa'],
        [
          for (final p in baris) [p.s('pihak'), _uang(p.n('sisa'))],
          ['Subtotal', _uang(subtotal)],
        ],
        tebalAkhir: true,
        kolomAngka: 1,
      ),
    ];
    final barisPerkiraan = jumlah(
      baris.map((p) => 1 + p.s('pihak').length ~/ 40),
    );
    if (barisPerkiraan <= 24) {
      yield pw.Inseparable(
        child: pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: isi,
        ),
      );
    } else {
      yield pw.NewPage(freeSpace: pertama ? 104 : 76);
      yield* isi;
    }
    pertama = false;
  }
  yield pw.NewPage(freeSpace: 28);
  yield pw.Align(
    alignment: pw.Alignment.centerRight,
    child: _judul('Total belum masuk: ${_uang(total)}'),
  );
}

@visibleForTesting
({int saldoAkhir, int piutang, int selisih}) ringkasanSaldoPdf(
  DataLaporan data,
) {
  final saldo = data.totalDana.saldo + data.ringkas.piutangPinjaman;
  final piutang = jumlah(data.sisaMenurutJenis.values);
  return (
    saldoAkhir: saldo,
    piutang: piutang,
    selisih: saldo - data.ringkas.kas - piutang,
  );
}

@visibleForTesting
List<RekapPenerimaan> uangMasukPdf(DataLaporan data) {
  final baris = [
    data.rekapPenerimaan(
      'upah',
      'Upah borongan',
      data.pekerjaan.where(
        (r) =>
            data.filter.buku != null ||
            r.s('tanggal').compareTo(data.filter.dari) >= 0,
      ),
      'diterima',
    ),
    data.rekapPenerimaan('denda', 'Denda', data.denda, 'dibayar'),
    (
      jenis: 'Pemasukan lain',
      seharusnya: data.lainnya,
      diterima: data.lainnya,
      belum: 0,
    ),
  ];
  return [
    ...baris,
    (
      jenis: 'Total',
      seharusnya: jumlah(baris.map((r) => r.seharusnya)),
      diterima: jumlah(baris.map((r) => r.diterima)),
      belum: jumlah(baris.map((r) => r.belum)),
    ),
  ];
}

pw.Widget _tabelUangMasuk(List<RekapPenerimaan> baris, {bool total = false}) =>
    _tabel(
      ['Jenis', 'Seharusnya', 'Sudah diterima', 'Belum'],
      [
        for (final r in baris)
          [r.jenis, _uang(r.seharusnya), _uang(r.diterima), _uang(r.belum)],
      ],
      kategori: WarnaKeuangan.pemasukan,
      tebalAkhir: total,
      kolomAngka: 1,
    );

@visibleForTesting
int pelunasanSebelumnyaPdf(DataLaporan data, int diterimaDalamTabel) =>
    data.sudahDiterima + data.penerimaanLama - diterimaDalamTabel;

pw.Widget _tigaAngka({
  required DataLaporan data,
  required int belum,
  required int total,
  required int pemasukan,
  required int diterima,
  required int keluar,
  required int pelunasanSebelumnya,
}) {
  final kasAwal = data.kasAwal + data.saldoAwal;
  final terhitung =
      data.uangOrganisasiAwal + pemasukan - data.biaya - data.piutangDihapus;
  final sisa = data.sisaMenurutJenis;
  final ringkasan = [
    (
      'Uang di kas',
      data.ringkas.kas,
      [
        '${_uang(diterima)} sudah diterima',
        if (kasAwal != 0) '+ ${_uang(kasAwal)} kas awal',
        if (pelunasanSebelumnya != 0)
          '${_mutasiDana(pelunasanSebelumnya)} pelunasan sebelumnya',
        '+ ${_uang(data.pengembalianPinjaman)} pinjaman kembali',
        '− ${_uang(keluar)} uang keluar',
      ].join('\n'),
    ),
    (
      'Belum masuk',
      belum,
      [
        '${_uang(sisa['upah'] ?? 0)} upah',
        '+ ${_uang(sisa['denda'] ?? 0)} denda',
        '+ ${_uang(sisa['pinjaman'] ?? 0)} pinjaman belum kembali',
      ].join('\n'),
    ),
    (
      'Total uang organisasi',
      total,
      terhitung == total
          ? [
              'kas + belum masuk',
              if (data.uangOrganisasiAwal != 0)
                '${_uang(data.uangOrganisasiAwal)} saldo awal +',
              '${_uang(pemasukan)} total pemasukan',
              '− ${_uang(data.biaya)} pengeluaran',
              if (data.piutangDihapus != 0)
                '− ${_uang(data.piutangDihapus)} piutang dihapus',
            ].join('\n')
          : 'kas + belum masuk\n${_uang(data.ringkas.kas)} di kas\n+ ${_uang(belum)} belum masuk',
    ),
  ];
  final baris = ringkasan
      .map((r) => r.$3.split('\n').length)
      .reduce((a, b) => a > b ? a : b);
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      for (final (label, nilai, hitungan) in ringkasan)
        pw.Expanded(
          child: pw.Container(
            margin: const pw.EdgeInsets.only(right: 6),
            padding: const pw.EdgeInsets.all(10),
            color: PdfColors.blue50,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  label,
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.blue900,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.FittedBox(
                  fit: pw.BoxFit.scaleDown,
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text(
                    _uang(nilai),
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.SizedBox(
                  height: 12.0 * baris,
                  child: pw.Text(
                    hitungan,
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

pw.Widget _catatan(String teks, {int? warna}) => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 4),
  child: pw.Text(
    teks,
    style: pw.TextStyle(
      fontSize: 8,
      color: warna == null ? null : PdfColor.fromInt(warna),
    ),
  ),
);

Iterable<pw.Widget> _pinjamanPerOrangPdf(DataLaporan data) sync* {
  final pinjaman = data.pinjamanPerOrang;
  final adaAwal = pinjaman.any((p) => p.awal != 0);
  yield pw.NewPage(freeSpace: 76);
  yield _judul('Pinjaman per orang');
  yield _tabel(
    ['Nama', if (adaAwal) 'Sisa awal', 'Dipinjam', 'Sudah kembali', 'Sisa'],
    [
      for (final p in pinjaman)
        [
          p.nama,
          if (adaAwal) _uang(p.awal),
          _uang(p.dipinjam),
          _uang(p.kembali),
          _uang(p.sisa),
        ],
      [
        'Total',
        if (adaAwal) _uang(jumlah(pinjaman.map((p) => p.awal))),
        _uang(data.pinjamanDiberikan),
        _uang(data.pengembalianPinjaman),
        _uang(jumlah(pinjaman.map((p) => p.sisa))),
      ],
    ],
    kategori: WarnaKeuangan.pengeluaran,
    tebalAkhir: true,
    kolomAngka: 1,
  );
}

Future<BerkasPdf> buatPdfGlobal(
  DataLaporan data,
  JenisLaporan jenis, {
  DateTime? hariIni,
}) async {
  final r = data.ringkas;
  final berkala = data.filter.buku != null;
  final isi = <pw.Widget>[];
  if (jenis == JenisLaporan.global) {
    final saldo = ringkasanSaldoPdf(data);
    final pemasukan = uangMasukPdf(data);
    final totalMasuk = pemasukan.last;
    final dihapus =
        totalMasuk.seharusnya - totalMasuk.diterima - totalMasuk.belum;
    final dana = data.totalDana.saldo;
    final pinjaman = data.ringkas.piutangPinjaman;
    final kasAwal = data.kasAwal + data.saldoAwal;
    final pelunasanSebelumnya = pelunasanSebelumnyaPdf(
      data,
      totalMasuk.diterima,
    );
    final keluar = data.biaya + data.pinjamanDiberikan;
    final kasTerhitung =
        kasAwal +
        totalMasuk.diterima +
        pelunasanSebelumnya +
        data.pengembalianPinjaman -
        keluar;
    isi.addAll([
      _judul('Ringkasan'),
      _tigaAngka(
        data: data,
        belum: saldo.piutang,
        total: saldo.saldoAkhir,
        pemasukan: totalMasuk.seharusnya,
        diterima: totalMasuk.diterima,
        keluar: keluar,
        pelunasanSebelumnya: pelunasanSebelumnya,
      ),
      if (saldo.selisih != 0)
        _catatan(
          'Selisih saldo akhir dengan kas dan piutang: ${_uang(saldo.selisih)}.',
        ),
      _judul('Uang masuk'),
      _tabelUangMasuk(pemasukan, total: true),
      if (dihapus > 0)
        _catatan('Piutang yang sudah dihapus: ${_uang(dihapus)}.'),
      _judul('Uang keluar'),
      _tabel(
        ['Jenis', 'Jumlah'],
        [
          ['Pengeluaran', _uang(data.biaya)],
          ['Pinjaman diberikan', _uang(data.pinjamanDiberikan)],
          ['Total', _uang(keluar)],
        ],
        kategori: WarnaKeuangan.pengeluaran,
        tebalAkhir: true,
        kolomAngka: 1,
      ),
      if (kasTerhitung != r.kas)
        _catatan('Selisih dengan uang di kas: ${_uang(r.kas - kasTerhitung)}.'),
      if (data.pinjamanPerOrang.isNotEmpty) ..._pinjamanPerOrangPdf(data),
      pw.NewPage(freeSpace: 100),
      _judul('Pembagian dana'),
      if (!berkala) _catatan('Mengikuti buku terakhir di akhir rentang.'),
      ..._pembagianDanaPdf(data),
      if (data.dana.isNotEmpty && pinjaman != 0)
        _catatan(
          '${_uang(dana)} sisa dana + ${_uang(pinjaman)} pinjaman belum kembali = ${_uang(saldo.saldoAkhir)} total uang organisasi.',
        ),
      ..._belumMasukPdf(data, saldo.piutang),
      pw.NewPage(freeSpace: 120),
      _judul('Rincian transaksi'),
      if (pelunasanSebelumnya > 0) ...[
        _judul('Uang lain yang sudah masuk kas'),
        _tabel(
          ['Jenis', 'Jumlah'],
          [
            [
              berkala
                  ? 'Pelunasan piutang buku lama'
                  : 'Pelunasan piutang sebelum rentang',
              _uang(pelunasanSebelumnya),
            ],
          ],
          kategori: WarnaKeuangan.pemasukan,
          kolomAngka: 1,
        ),
      ],
      if (data.pemasukan.isNotEmpty) ...[
        pw.NewPage(freeSpace: 76),
        _judul('Pemasukan lain'),
        _tabel(
          ['Tanggal', 'Nama', 'Jenis', 'Jumlah'],
          [
            for (final r in data.pemasukan)
              [
                _tanggal(r.s('tanggal')),
                r.s('nama'),
                r.s('jenis'),
                _uang(r.n('nominal')),
              ],
          ],
          kategori: WarnaKeuangan.pemasukan,
          kolomAngka: 3,
        ),
      ],
      ..._pekerjaan(data),
      ..._pengeluaran(data),
      pw.NewPage(freeSpace: 92),
      _judul('Rekap anggota'),
      pw.Text(
        '${data.anggota.where((a) => a.n('aktif') == 1).length} aktif • ${data.anggota.where((a) => a.n('aktif') == 0).length} nonaktif',
      ),
      _tabel([
        'ID',
        'Nama',
        'Sisa sebelumnya',
        'Denda baru',
        'Dibayar',
        'Dihapus',
        'Sisa akhir',
        'Status',
      ], rekapAnggotaPdf(data)),
    ]);
  } else if (jenis == JenisLaporan.pekerjaan) {
    final penerimaan = data.penerimaanPekerjaan;
    isi.addAll([
      _judul('Ringkasan pekerjaan'),
      pw.Text(
        '${data.pekerjaan.length} pekerjaan • ${data.hariKerja.length} hari kerja tercatat',
      ),
      _judul('Uang masuk'),
      _tabelUangMasuk(penerimaan),
      _catatan(
        'Upah dihitung untuk seluruh pekerjaan yang tercantum; denda hanya yang dibebankan dalam periode. Penerimaan dihitung sampai akhir periode.',
      ),
      for (final r in penerimaan)
        _catatan(
          [
            '${r.jenis}: ${_uang(r.seharusnya)} seharusnya',
            '− ${_uang(r.diterima)} sudah diterima',
            if (r.seharusnya - r.diterima - r.belum != 0)
              '− ${_uang(r.seharusnya - r.diterima - r.belum)} dihapus',
            '= ${_uang(r.belum)} belum.',
          ].join(' '),
        ),
      ..._pekerjaan(data),
    ]);
  } else {
    isi.addAll([
      _judul('Uang keluar'),
      _tabel(
        ['Jenis', 'Jumlah'],
        [
          ['Total pengeluaran', _uang(data.biaya)],
        ],
        kategori: WarnaKeuangan.pengeluaran,
        tebalAkhir: true,
        kolomAngka: 1,
        jarakBaris: 3,
      ),
      _catatan(
        'Total uang keluar = jumlah ${data.pengeluaran.length} pengeluaran dalam laporan ini. Pinjaman dan pindah dana tidak termasuk.',
      ),
      ..._pengeluaran(data, ringkas: true),
    ]);
  }
  final dok = await _dokumen();
  dok.addPage(_halaman(data, jenis.label, isi, hariIni ?? getHariIni()));
  return (
    nama: 'Laporan_${_aman(jenis.label)}_${_aman(data.filter.label)}.pdf',
    bytes: await dok.save(),
  );
}

@visibleForTesting
List<List<String>> rekapAnggotaPdf(DataLaporan data) => [
  for (final a in data.anggota) _rekapAnggota(data, a),
];

List<String> _rekapAnggota(DataLaporan data, Baris a) {
  final rekap = data.rekapDendaAnggota(a.n('id'));
  return [
    a.s('kode'),
    a.s('nama'),
    _uang(rekap.awal),
    _uang(rekap.dibebankan),
    _uang(rekap.dibayar),
    _uang(rekap.dihapus),
    _uang(rekap.sisa),
    if (!rekap.adaDenda)
      'Tidak ada denda'
    else if (rekap.sisa > 0)
      'Belum'
    else if (rekap.dihapus > 0)
      'Diselesaikan'
    else
      'Lunas',
  ];
}

const _downloads = MethodChannel('org.haluboy.pemudamasjid/laporan');

Future<Map<String, String>> unduhPdf(BerkasPdf pdf) async =>
    (await _downloads.invokeMapMethod<String, String>('simpan', {
      'nama': pdf.nama,
      'bytes': pdf.bytes,
    }))!;

Future<void> bukaPdf(String uri) =>
    _downloads.invokeMethod<void>('buka', {'uri': uri});

List<BerkasPdf> berkasPdfUntukDibagikan(List<BerkasPdf> pdf) {
  final namaAsli = {for (final berkas in pdf) berkas.nama};
  final dipakai = <String>{};
  return [
    for (final berkas in pdf)
      if (dipakai.add(berkas.nama))
        berkas
      else
        (
          nama: _namaPdfBerikutnya(berkas.nama, namaAsli, dipakai),
          bytes: berkas.bytes,
        ),
  ];
}

String _namaPdfBerikutnya(
  String asli,
  Set<String> namaAsli,
  Set<String> dipakai,
) {
  final dasar = p.basenameWithoutExtension(asli);
  final ekstensi = p.extension(asli);
  for (var nomor = 2; ; nomor++) {
    final nama = '$dasar ($nomor)$ekstensi';
    if (!namaAsli.contains(nama) && dipakai.add(nama)) return nama;
  }
}

Future<void> bagikanPdf(List<BerkasPdf> pdf) async {
  final dir = await (await getTemporaryDirectory()).createTemp(
    'laporan-pemuda-',
  );
  final files = <XFile>[];
  for (final berkas in berkasPdfUntukDibagikan(pdf)) {
    final file = File(p.join(dir.path, berkas.nama));
    await file.writeAsBytes(berkas.bytes);
    files.add(XFile(file.path, mimeType: 'application/pdf'));
  }
  await Share.shareXFiles(files, text: 'Laporan KasKita');
}
