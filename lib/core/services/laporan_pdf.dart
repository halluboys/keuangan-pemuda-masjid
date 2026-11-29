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
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
      );

pw.Widget _warnaHadir(String label, Kehadiran status) => pw.Text(
  label,
  style: pw.TextStyle(
    fontSize: 8,
    color: switch (status) {
      Kehadiran.hadir => PdfColors.green800,
      Kehadiran.tidakHadir => PdfColors.red800,
      Kehadiran.izin => PdfColors.deepOrange800,
      Kehadiran.sakit => PdfColors.brown700,
    },
  ),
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
      if (rekap.sisa > 0)
        pw.Container(
          margin: const pw.EdgeInsets.only(top: 10),
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: PdfColors.red50,
            border: pw.Border.all(color: PdfColors.red800),
          ),
          child: pw.Text(
            'Denda yang masih harus dibayar per ${_tanggal(data.filter.sampai)}: ${_uang(rekap.sisa)}',
            style: pw.TextStyle(
              color: PdfColors.red800,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
      _judul('Ringkasan'),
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
      pw.SizedBox(height: 6),
      _tabel(
        ['Ringkasan denda', 'Nominal'],
        [
          for (final e in rekap.rincian.entries) [e.key, _uang(e.value)],
        ],
        kategori: WarnaKeuangan.denda,
      ),
      _judul('Riwayat pekerjaan dan kehadiran'),
      _tabel(
        ['Tanggal', 'Pekerjaan', 'Kehadiran', 'Denda'],
        [
          for (final r in kerja)
            [
              _tanggal(r.s('tanggal')),
              r.s('nama'),
              _warnaHadir(
                teksKehadiran(r.s('hadir')),
                Kehadiran.values.byName(r.s('hadir')),
              ),
              _uang(r.n('denda')),
            ],
        ],
      ),
      _judul('Riwayat denda'),
      _tabel(
        [
          'Hari kerja',
          'Pekerjaan dan perhitungan',
          'Dibebankan',
          'Dibayar',
          'Sisa',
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
              _uang(d.n('nominal') - d.n('dibayar') - d.n('dihapus')),
            ],
        ],
        kategori: WarnaKeuangan.denda,
      ),
      _judul('Pembayaran denda pada periode laporan'),
      _tabel(
        ['Tanggal', 'Keterangan', 'Nominal'],
        [
          for (final r in pembayaran)
            [_tanggal(r.s('tanggal')), r.s('nama'), _uang(r.n('nominal'))],
        ],
        kategori: WarnaKeuangan.denda,
      ),
      pw.SizedBox(height: 10),
      pw.Text(
        'Seluruh upah borongan menjadi pemasukan organisasi. Untuk pekerjaan baru, Alpa dan Izin dikenai denda; Sakit tidak. Denda per hari = (total upah ÷ jumlah hari kerja) ÷ jumlah anggota yang Hadir hari itu. Nominal pekerjaan yang sudah selesai mengikuti catatan saat dibukukan.',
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

Iterable<pw.Widget> _pekerjaan(DataLaporan d, {bool paletRingkas = false}) => [
  if (paletRingkas) pw.NewPage(freeSpace: 76),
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
    kategori: paletRingkas ? WarnaKeuangan.pemasukan : WarnaKeuangan.upah,
  ),
  if (paletRingkas) pw.NewPage(freeSpace: 76),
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
          for (final (kolom, status) in [
            ('hadir', Kehadiran.hadir),
            ('absen', Kehadiran.tidakHadir),
            ('izin', Kehadiran.izin),
            ('sakit', Kehadiran.sakit),
          ])
            paletRingkas
                ? '${hari.n(kolom)}'
                : _warnaHadir('${hari.n(kolom)}', status),
          _uang(hari.n('denda')),
        ],
    ],
    kategori: paletRingkas ? null : WarnaKeuangan.denda,
  ),
];

Iterable<pw.Widget> _pengeluaran(DataLaporan d) {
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
    ),
    for (final (k, label) in [
      ('kategori', 'kategori'),
      ('kegiatan', 'kegiatan'),
      ('dana', 'dana'),
    ]) ...[
      pw.NewPage(freeSpace: 76),
      _judul('Subtotal per $label'),
      _tabel(
        ['Nama', 'Nominal'],
        subtotal(k),
        kategori: WarnaKeuangan.pengeluaran,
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
});

@visibleForTesting
List<RekapDanaPdf> rekapPerDanaPdf(DataLaporan data) {
  RekapDanaPdf baris(String nama, int? dana, int poin, SaldoDana saldo) => (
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
  );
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

pw.Widget _tabelPerDanaPdf(DataLaporan data) => _tabel(
  ['Dana', 'Persen', 'Dapat', 'Dipakai', 'Sisa'],
  [
    for (final r in rekapPerDanaPdf(data))
      [
        r.nama,
        '${(r.poin / 100).toStringAsFixed(r.poin % 100 == 0 ? 0 : 2).replaceAll('.', ',')}%',
        _uang(r.tersedia),
        _uang(r.terpakai),
        _uang(r.sisa),
      ],
  ],
  tebalAkhir: true,
  kolomAngka: 1,
);

final _jenisPiutang = {
  'denda': labelPiutang['denda']!,
  'upah': 'Upah belum dibayar',
  'pinjaman': 'Pinjaman belum kembali',
};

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

typedef BarisUangMasukPdf = ({
  String jenis,
  int seharusnya,
  int diterima,
  int belum,
});

@visibleForTesting
List<BarisUangMasukPdf> uangMasukPdf(DataLaporan data) {
  final sisa = {
    for (final p in data.piutang) (p.s('jenis'), p.n('sumber_id')): p.n('sisa'),
  };
  BarisUangMasukPdf hitung(
    String jenis,
    String label,
    Iterable<Baris> sumber,
    String kolomBayar,
  ) => (
    jenis: label,
    seharusnya: jumlah(sumber.map((r) => r.n('nominal'))),
    diterima: jumlah(sumber.map((r) => r.n(kolomBayar))),
    belum: jumlah(sumber.map((r) => sisa[(jenis, r.n('id'))] ?? 0)),
  );
  final baris = [
    hitung(
      'upah',
      'Upah borongan',
      data.pekerjaan.where(
        (r) =>
            data.filter.buku != null ||
            r.s('tanggal').compareTo(data.filter.dari) >= 0,
      ),
      'diterima',
    ),
    hitung('denda', 'Denda', data.denda, 'dibayar'),
    (
      jenis: 'Pemasukan lain',
      seharusnya: data.lainnya,
      diterima: data.lainnya,
      belum: 0,
    ),
    (
      jenis: 'Pengembalian pinjaman',
      seharusnya: data.pengembalianPinjaman,
      diterima: data.pengembalianPinjaman,
      belum: 0,
    ),
  ];
  final pelunasanSebelumnya =
      data.sudahDiterima +
      data.penerimaanLama +
      data.pengembalianPinjaman -
      jumlah(baris.map((r) => r.diterima));
  if (pelunasanSebelumnya > 0) {
    baris.add((
      jenis: 'Pelunasan piutang sebelumnya',
      seharusnya: pelunasanSebelumnya,
      diterima: pelunasanSebelumnya,
      belum: 0,
    ));
  }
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

pw.Widget _tigaAngka(({int kas, int belum, int total}) saldo) => pw.Row(
  children: [
    for (final (label, nilai) in [
      ('Uang di kas', saldo.kas),
      ('Belum masuk', saldo.belum),
      ('Total', saldo.total),
    ])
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
            ],
          ),
        ),
      ),
  ],
);

pw.Widget _catatan(String teks) => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 4),
  child: pw.Text(teks, style: const pw.TextStyle(fontSize: 8)),
);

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
    isi.addAll([
      _judul('Ringkasan'),
      _tigaAngka((kas: r.kas, belum: saldo.piutang, total: saldo.saldoAkhir)),
      if (saldo.selisih != 0)
        _catatan(
          'Selisih saldo akhir dengan kas dan piutang: ${_uang(saldo.selisih)}.',
        ),
      _judul('Uang masuk'),
      _tabel(
        ['Jenis', 'Seharusnya', 'Sudah diterima', 'Belum'],
        [
          for (final r in pemasukan)
            [r.jenis, _uang(r.seharusnya), _uang(r.diterima), _uang(r.belum)],
        ],
        kategori: WarnaKeuangan.pemasukan,
        tebalAkhir: true,
        kolomAngka: 1,
      ),
      if (dihapus > 0)
        _catatan('Piutang yang sudah dihapus: ${_uang(dihapus)}.'),
      _judul('Uang keluar'),
      _tabel(
        ['Jenis', 'Jumlah'],
        [
          ['Pengeluaran', _uang(data.biaya)],
          ['Pinjaman diberikan', _uang(data.pinjamanDiberikan)],
          ['Total', _uang(data.biaya + data.pinjamanDiberikan)],
        ],
        kategori: WarnaKeuangan.pengeluaran,
        tebalAkhir: true,
        kolomAngka: 1,
      ),
      if (kasAwal != 0) _catatan('Saldo kas awal: ${_uang(kasAwal)}.'),
      _judul('Pembagian dana'),
      if (!berkala) _catatan('Mengikuti buku terakhir di akhir rentang.'),
      _tabelPerDanaPdf(data),
      if (data.dana.isNotEmpty) ...[
        _catatan(
          'Dapat termasuk saldo awal, pindah dana masuk, dan pengembalian pinjaman. Dipakai termasuk pindah dana keluar, pinjaman diberikan, dan piutang yang dihapus.',
        ),
        _catatan(
          pinjaman == 0
              ? 'Total Sisa dana = Total Ringkasan, termasuk upah dan denda yang belum masuk.'
              : 'Total Sisa dana ${_uang(dana)} + pinjaman belum kembali ${_uang(pinjaman)} = Total Ringkasan ${_uang(saldo.saldoAkhir)}. Sisa dana sudah mencakup upah dan denda yang belum masuk.',
        ),
      ],
      pw.NewPage(freeSpace: 92),
      _judul('Belum masuk'),
      _tabel(
        ['Nama', 'Jenis', 'Sisa'],
        [
          for (final p in data.piutang)
            [
              p.s('pihak'),
              _jenisPiutang[p.s('jenis')] ?? 'Piutang lain',
              _uang(p.n('sisa')),
            ],
          ['Total', '', _uang(saldo.piutang)],
        ],
        tebalAkhir: true,
        kolomAngka: 2,
      ),
      pw.NewPage(freeSpace: 120),
      _judul('Rincian transaksi'),
      if (data.penerimaanLama != 0) ...[
        _judul('Uang lain yang sudah masuk kas'),
        _tabel(
          ['Jenis', 'Jumlah'],
          [
            ['Pelunasan piutang buku lama', _uang(data.penerimaanLama)],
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
      ..._pekerjaan(data, paletRingkas: true),
      ..._pengeluaran(data),
      pw.NewPage(freeSpace: 92),
      _judul('Rekap anggota'),
      pw.Text(
        '${data.anggota.where((a) => a.n('aktif') == 1).length} aktif • ${data.anggota.where((a) => a.n('aktif') == 0).length} nonaktif',
      ),
      _tabel(
        [
          'ID',
          'Nama',
          'Sisa sebelumnya',
          'Denda baru',
          'Dibayar',
          'Dihapus',
          'Sisa akhir',
          'Status',
        ],
        [for (final a in data.anggota) _rekapAnggota(data, a)],
      ),
    ]);
  } else if (jenis == JenisLaporan.pekerjaan) {
    isi.addAll([
      _judul('Ringkasan pekerjaan'),
      pw.Text(
        '${data.pekerjaan.length} pekerjaan • Upah borongan ${_uang(data.upahPekerjaan)} • Denda ${_uang(data.totalDenda)}',
      ),
      ..._pekerjaan(data),
    ]);
  } else {
    isi.addAll([
      _judul('Ringkasan pengeluaran'),
      pw.Text(
        '${data.pengeluaran.length} pengeluaran • Total ${_uang(data.biaya)}',
      ),
      ..._pengeluaran(data),
    ]);
  }
  final dok = await _dokumen();
  dok.addPage(_halaman(data, jenis.label, isi, hariIni ?? getHariIni()));
  return (
    nama: 'Laporan_${_aman(jenis.label)}_${_aman(data.filter.label)}.pdf',
    bytes: await dok.save(),
  );
}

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
    if (rekap.sisa > 0)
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
