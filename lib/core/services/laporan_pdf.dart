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

PdfColor _warnaDana(int id) => PdfColor.fromInt(WarnaKeuangan.untukDana(id));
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

pw.Widget _teksKategori(String teks, int kategori) => pw.Text(
  teks,
  style: pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(kategori)),
);

pw.Widget _kotakRingkasan(
  String judul,
  List<(String, String, int)> baris,
  (String, String, int) total, {
  int? aksen,
}) => pw.Container(
  margin: const pw.EdgeInsets.only(bottom: 8),
  decoration: pw.BoxDecoration(
    border: pw.Border.all(color: PdfColors.grey300, width: .5),
    borderRadius: aksen == null
        ? const pw.BorderRadius.all(pw.Radius.circular(4))
        : null,
  ),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Container(
        color: aksen == null ? null : PdfColor.fromInt(aksen),
        padding: const pw.EdgeInsets.fromLTRB(9, 6, 9, 5),
        child: pw.Text(
          judul,
          style: pw.TextStyle(
            fontSize: 10,
            fontWeight: pw.FontWeight.bold,
            color: aksen == null ? PdfColors.blue900 : PdfColors.white,
          ),
        ),
      ),
      pw.Table(
        columnWidths: const {
          0: pw.FlexColumnWidth(3),
          1: pw.FlexColumnWidth(1),
        },
        children: [
          for (final (label, nilai, aksen) in baris)
            _barisRingkasan(label, nilai, aksen),
          _barisRingkasan(total.$1, total.$2, aksen ?? total.$3, tebal: true),
        ],
      ),
    ],
  ),
);

pw.TableRow _barisRingkasan(
  String label,
  String nilai,
  int aksen, {
  bool tebal = false,
}) {
  final gaya = pw.TextStyle(
    fontSize: 9,
    color: PdfColor.fromInt(aksen),
    fontWeight: tebal ? pw.FontWeight.bold : pw.FontWeight.normal,
  );
  return pw.TableRow(
    decoration: tebal ? const pw.BoxDecoration(color: PdfColors.grey100) : null,
    children: [
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        child: pw.Text(label, style: gaya),
      ),
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        child: pw.Text(nilai, style: gaya, textAlign: pw.TextAlign.right),
      ),
    ],
  );
}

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
      pw.Text(
        '${a.n('aktif') == 1 ? 'Aktif' : 'Nonaktif'} • Bergabung ${_tanggal(a.s('tanggal'))}',
      ),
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

Iterable<pw.Widget> _pekerjaan(DataLaporan d) => [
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
    kategori: WarnaKeuangan.upah,
  ),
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
          _warnaHadir('${hari.n('hadir')}', Kehadiran.hadir),
          _warnaHadir('${hari.n('absen')}', Kehadiran.tidakHadir),
          _warnaHadir('${hari.n('izin')}', Kehadiran.izin),
          _warnaHadir('${hari.n('sakit')}', Kehadiran.sakit),
          _uang(hari.n('denda')),
        ],
    ],
    kategori: WarnaKeuangan.denda,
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
      _judul('Subtotal per $label'),
      _tabel(
        ['Nama', 'Nominal'],
        subtotal(k),
        kategori: WarnaKeuangan.pengeluaran,
      ),
    ],
  ];
}

pw.Widget _grafikDana(DataLaporan data) => pw.SizedBox(
  height: 122,
  child: pw.Center(
    child: pw.SizedBox(
      width: 122,
      child: pw.Chart(
        grid: pw.PieGrid(),
        datasets: [
          for (final d in data.dana)
            if (data.ringkas.dana[d.n('dana_id')]!.alokasi > 0)
              pw.PieDataSet(
                value: data.ringkas.dana[d.n('dana_id')]!.alokasi,
                color: _warnaDana(d.n('dana_id')),
                legendPosition: pw.PieLegendPosition.none,
                innerRadius: 24,
              ),
        ],
      ),
    ),
  ),
);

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

@visibleForTesting
String persamaanDanaPdf(DataLaporan data) {
  final r = data.ringkas;
  final total = data.totalDana.saldo;
  if (total != r.kas + r.piutang - r.piutangPinjaman) {
    return 'Total sisa ${_uang(total)} · uang kas ${_uang(r.kas)} · belum diterima ${_uang(r.piutang)}'
        '${r.piutangPinjaman == 0 ? '' : ' (termasuk pinjaman ${_uang(r.piutangPinjaman)})'}';
  }
  return 'Total sisa ${_uang(total)} = uang kas ${_uang(r.kas)} + belum diterima ${_uang(r.piutang)}'
      '${r.piutangPinjaman == 0 ? '' : ' − pinjaman belum kembali ${_uang(r.piutangPinjaman)}'}';
}

pw.Widget _tabelPerDanaPdf(DataLaporan data, {required bool mutasiBuku}) {
  final baris = rekapPerDanaPdf(data);
  if (baris.isEmpty) {
    return pw.Text(
      'Belum ada dana dalam rentang ini.',
      style: const pw.TextStyle(fontSize: 8),
    );
  }
  return pw.TableHelper.fromTextArray(
    headers: [
      'Dana',
      'Persen',
      if (!mutasiBuku) 'Saldo lama',
      'Dapat',
      'Dipakai',
      'Lainnya',
      'Sisa',
    ],
    data: [
      for (final r in baris)
        [
          for (final (i, teks) in [
            r.nama,
            '${(r.poin / 100).toStringAsFixed(r.poin % 100 == 0 ? 0 : 2).replaceAll('.', ',')}%',
            if (!mutasiBuku) _uang(r.lama),
            _uang(r.dapat),
            _uang(r.dipakai),
            if (r.lainnya == 0)
              '—'
            else
              '${r.lainnya > 0 ? '+' : '−'} ${_uang(r.lainnya.abs())}',
            _uang(mutasiBuku ? r.sisa - r.lama : r.sisa),
          ].indexed)
            pw.Text(
              teks,
              textAlign: i == 0 ? pw.TextAlign.left : pw.TextAlign.right,
              style: pw.TextStyle(
                fontSize: 8,
                color: r.dana != null && i == 0
                    ? _warnaDana(r.dana!)
                    : PdfColors.black,
                fontWeight: r.dana == null
                    ? pw.FontWeight.bold
                    : pw.FontWeight.normal,
              ),
            ),
        ],
    ],
    columnWidths: const {
      0: pw.FlexColumnWidth(1.45),
      1: pw.FixedColumnWidth(38),
    },
    defaultColumnWidth: const pw.FlexColumnWidth(),
    headerAlignments: const {0: pw.Alignment.centerLeft},
    cellAlignments: {
      for (var i = 1; i <= (mutasiBuku ? 5 : 6); i++) i: pw.Alignment.topRight,
    },
    headerDecoration: const pw.BoxDecoration(color: PdfColors.blue900),
    headerStyle: pw.TextStyle(
      fontSize: 8,
      color: PdfColors.white,
      fontWeight: pw.FontWeight.bold,
    ),
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    border: pw.TableBorder.all(color: PdfColors.grey300, width: .4),
    oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
    cellDecoration: (_, __, indeks) => indeks == baris.length
        ? const pw.BoxDecoration(color: PdfColors.blue50)
        : const pw.BoxDecoration(),
  );
}

String _judulSaldoBawaan(String? buku) =>
    buku == null ? 'Saldo lama' : 'Sisa buku $buku';

const _jenisPiutang = {
  'denda': 'Denda anggota',
  'upah': 'Upah belum dibayar',
  'pinjaman': 'Pinjaman belum kembali',
};

@visibleForTesting
({int saldoAkhir, int piutang, int selisih}) ringkasanBukuPdf(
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

pw.Widget _saldoBawaanPdf(SaldoBawaanLaporan saldo) => pw.Column(
  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
  children: [
    _judul(_judulSaldoBawaan(saldo.bukuSebelumnya)),
    _kotakRingkasan(
      'Saldo per dana yang dibawa',
      [
        for (final d in saldo.dana)
          (d.nama, _uang(d.nominal), WarnaKeuangan.untukDana(d.id)),
      ],
      (
        'Total saldo dana bawaan',
        _uang(jumlah(saldo.dana.map((d) => d.nominal))),
        WarnaKeuangan.kas,
      ),
    ),
    if (saldo.bukuSebelumnya != null)
      _kotakRingkasan(
        'Piutang bawaan saat buku sebelumnya ditutup',
        [
          for (final e in _jenisPiutang.entries)
            (e.value, _uang(saldo.piutang[e.key] ?? 0), _warnaPiutang(e.key)),
        ],
        (
          'Total piutang bawaan',
          _uang(jumlah(saldo.piutang.values)),
          WarnaKeuangan.kas,
        ),
      ),
  ],
);

pw.Widget _saldoAkhirDanaPdf(DataLaporan data, String namaBuku) {
  final baris = rekapPerDanaPdf(data);
  return _tabel(
    [
      'Dana',
      _judulSaldoBawaan(data.saldoBawaan?.bukuSebelumnya),
      'Sisa $namaBuku',
      'Saldo akhir',
    ],
    [
      for (final r in baris)
        [
          r.dana == null
              ? 'Total'
              : _teksKategori(r.nama, WarnaKeuangan.untukDana(r.dana!)),
          _uang(r.lama),
          _uang(r.sisa - r.lama),
          _uang(r.sisa),
        ],
    ],
    tebalAkhir: true,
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
    final piutang = data.sisaMenurutJenis;
    final saldoBawaan = data.saldoBawaan;
    final bukuSebelumnya = saldoBawaan?.bukuSebelumnya;
    final kasSebelumnya = bukuSebelumnya == null
        ? data.kasAwal
        : saldoBawaan!.kas;
    final kasJeda = data.kasAwal - kasSebelumnya;
    final namaBuku = data.filter.buku?.s('nama') ?? '';
    final rekapBuku = ringkasanBukuPdf(data);
    final (diterima: uangDiterima, selisih: selisihKas) = ringkasanKasPdf(data);
    final pemasukan = _kotakRingkasan(
      berkala ? 'Pemasukan $namaBuku' : 'Pemasukan dalam rentang ini',
      [
        ('Upah borongan', _uang(data.upah), WarnaKeuangan.upah),
        ('Denda', _uang(data.totalDenda), WarnaKeuangan.denda),
        ('Pemasukan lain', _uang(data.lainnya), WarnaKeuangan.pemasukan),
      ],
      ('Total pemasukan', _uang(data.tercatat), WarnaKeuangan.pemasukan),
      aksen: WarnaKeuangan.pemasukan,
    );
    final kas = _kotakRingkasan(
      'Hitungan uang kas',
      [
        (
          bukuSebelumnya == null
              ? 'Saldo kas awal'
              : 'Uang kas sisa buku $bukuSebelumnya',
          _uang(kasSebelumnya),
          WarnaKeuangan.kas,
        ),
        if (kasJeda != 0)
          (
            'Pelunasan sebelum buku ini dibuka',
            '${kasJeda > 0 ? '+' : '−'} ${_uang(kasJeda.abs())}',
            WarnaKeuangan.pemasukan,
          ),
        if (data.saldoAwal > 0)
          ('Saldo lama', '+ ${_uang(data.saldoAwal)}', WarnaKeuangan.kas),
        (
          berkala
              ? 'Uang diterima dari pemasukan buku ini'
              : 'Uang diterima selain pelunasan buku lama',
          '+ ${_uang(uangDiterima)}',
          WarnaKeuangan.pemasukan,
        ),
        (
          berkala
              ? 'Pelunasan piutang buku sebelumnya'
              : 'Pelunasan piutang buku lama',
          '+ ${_uang(data.penerimaanLama)}',
          WarnaKeuangan.pemasukan,
        ),
        ('Pengeluaran', '− ${_uang(data.biaya)}', WarnaKeuangan.pengeluaran),
        if (data.pinjamanDiberikan > 0)
          (
            'Pinjaman diberikan',
            '− ${_uang(data.pinjamanDiberikan)}',
            WarnaKeuangan.pinjaman,
          ),
        if (data.pengembalianPinjaman > 0)
          (
            'Pengembalian pinjaman',
            '+ ${_uang(data.pengembalianPinjaman)}',
            WarnaKeuangan.pinjaman,
          ),
        if (selisihKas != 0)
          (
            'Selisih dengan catatan kas',
            '${selisihKas > 0 ? '+' : '−'} ${_uang(selisihKas.abs())}',
            WarnaKeuangan.kas,
          ),
      ],
      ('Uang kas akhir', '= ${_uang(r.kas)}', WarnaKeuangan.kas),
      aksen: WarnaKeuangan.kas,
    );
    final belumDiterima = _kotakRingkasan(
      'Belum diterima (piutang)',
      [
        for (final e in piutang.entries)
          (
            _jenisPiutang[e.key] ?? 'Piutang lain',
            _uang(e.value),
            _warnaPiutang(e.key),
          ),
      ],
      (
        'Total belum diterima',
        _uang(jumlah(piutang.values)),
        WarnaKeuangan.kas,
      ),
      aksen: WarnaKeuangan.upah,
    );
    isi.addAll([
      _judul('Ringkasan keuangan'),
      if (berkala) ...[
        _kotakRingkasan(
          'Posisi akhir $namaBuku',
          [
            (
              'Total saldo akhir',
              _uang(rekapBuku.saldoAkhir),
              WarnaKeuangan.kas,
            ),
            ('Uang kas di tangan', _uang(r.kas), WarnaKeuangan.kas),
            ('Total piutang', _uang(rekapBuku.piutang), WarnaKeuangan.upah),
          ],
          (
            rekapBuku.selisih == 0
                ? 'Uang kas di tangan + total piutang'
                : 'Selisih saldo akhir dengan kas dan piutang',
            _uang(
              rekapBuku.selisih == 0
                  ? r.kas + rekapBuku.piutang
                  : rekapBuku.selisih,
            ),
            WarnaKeuangan.kas,
          ),
          aksen: WarnaKeuangan.kas,
        ),
        kas,
        if (saldoBawaan != null) _saldoBawaanPdf(saldoBawaan),
        pemasukan,
      ] else ...[
        pemasukan,
        kas,
        belumDiterima,
      ],
      if (berkala) pw.NewPage(freeSpace: 120),
      _judul(berkala ? 'Pembagian dana $namaBuku' : 'Rekap per dana'),
      if (!berkala)
        pw.Text(
          'Rekap merujuk pada buku terakhir di akhir rentang.',
          style: const pw.TextStyle(fontSize: 8),
        ),
      _tabelPerDanaPdf(data, mutasiBuku: berkala),
      if (!berkala)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 5, bottom: 3),
          child: pw.Text(
            persamaanDanaPdf(data),
            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
          ),
        ),
      pw.Text(
        'Dapat: bagian pemasukan sesuai persen. Dipakai: pengeluaran. Lainnya: pindah dana, pinjaman, pengembalian, dan penghapusan piutang.',
        style: const pw.TextStyle(fontSize: 8),
      ),
      if (berkala) ...[
        pw.NewPage(freeSpace: 105),
        _judul('Saldo akhir per dana'),
        _saldoAkhirDanaPdf(data, namaBuku),
        if (r.piutangPinjaman > 0)
          pw.Text(
            'Total saldo akhir mencakup saldo dana dan pinjaman yang belum kembali (${_uang(r.piutangPinjaman)}).',
            style: const pw.TextStyle(fontSize: 8),
          ),
      ],
      if (!berkala && r.tercatat > 0 && data.dana.isNotEmpty) _grafikDana(data),
      if (!berkala && r.tercatat > 0)
        pw.Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final d in data.dana)
              if (r.dana[d.n('dana_id')]!.alokasi > 0)
                pw.Text(
                  d.s('nama'),
                  style: pw.TextStyle(
                    fontSize: 9,
                    color: _warnaDana(d.n('dana_id')),
                  ),
                ),
          ],
        ),
      if (!r.seimbang)
        pw.Text('Perhatian: kas, piutang dan saldo dana tidak seimbang.'),
      if (berkala) ...[
        pw.NewPage(freeSpace: 100),
        _judul('Piutang'),
        for (final e in _jenisPiutang.entries) ...[
          pw.NewPage(freeSpace: 75),
          _judul(e.key == 'pinjaman' ? 'Pinjaman' : e.value),
          _tabel(
            ['Pihak yang berutang', 'Keterangan', 'Sisa'],
            [
              for (final p in data.piutang.where((p) => p.s('jenis') == e.key))
                [p.s('pihak'), p.s('nama'), _uang(p.n('sisa'))],
              ['Total', '', _uang(piutang[e.key] ?? 0)],
            ],
            kategori: WarnaKeuangan.upah,
            tebalAkhir: true,
          ),
        ],
        pw.Text(
          'Total piutang: ${_uang(rekapBuku.piutang)}',
          style: pw.TextStyle(
            fontWeight: pw.FontWeight.bold,
            fontSize: 9,
            color: PdfColor.fromInt(WarnaKeuangan.upah),
          ),
        ),
        _judul('Rincian transaksi'),
      ] else ...[
        _judul('Daftar piutang — belum masuk kas'),
        _tabel(
          ['Jenis', 'Pihak yang berutang', 'Keterangan', 'Sisa'],
          [
            for (final p in data.piutang)
              [
                _teksKategori(switch (p.s('jenis')) {
                  'upah' => 'Upah',
                  'denda' => 'Denda',
                  _ => 'Pinjaman',
                }, _warnaPiutang(p.s('jenis'))),
                p.s('pihak'),
                p.s('nama'),
                _uang(p.n('sisa')),
              ],
          ],
        ),
      ],
      ..._pekerjaan(data),
      ..._pengeluaran(data),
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
        kategori: WarnaKeuangan.denda,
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

int _warnaPiutang(String jenis) => switch (jenis) {
  'upah' => WarnaKeuangan.upah,
  'denda' => WarnaKeuangan.denda,
  _ => WarnaKeuangan.pinjaman,
};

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
