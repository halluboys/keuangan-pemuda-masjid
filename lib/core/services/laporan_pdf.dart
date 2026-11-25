import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../database/app_database.dart';
import '../keuangan/hitung.dart';
import '../utils/currency.dart';
import '../utils/date.dart';
import 'data_laporan.dart';

const _warna = [PdfColors.red800, PdfColors.green700, PdfColors.indigo700];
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

String _persen(int n) => n % 100 == 0
    ? '${n ~/ 100}%'
    : '${n ~/ 100},${(n % 100).toString().padLeft(2, '0')}%';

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
      color: PdfColors.red900,
    ),
  ),
);

pw.Widget _tabel(List<String> kepala, List<List<String>> isi) => isi.isEmpty
    ? pw.Text('Tidak ada catatan.', style: const pw.TextStyle(fontSize: 9))
    : pw.TableHelper.fromTextArray(
        headers: kepala,
        data: isi,
        border: pw.TableBorder.all(color: PdfColors.grey300, width: .4),
        headerDecoration: const pw.BoxDecoration(color: PdfColors.red900),
        headerStyle: pw.TextStyle(
          fontSize: 8,
          color: PdfColors.white,
          fontWeight: pw.FontWeight.bold,
        ),
        cellStyle: const pw.TextStyle(fontSize: 8),
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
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

pw.MultiPage _halaman(
  DataLaporan data,
  String judul,
  List<pw.Widget> isi,
  DateTime dibuat,
) {
  final logo = data.logo == null ? null : pw.MemoryImage(data.logo!);
  return pw.MultiPage(
    maxPages: 500,
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(30),
    header: (_) => pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 9),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.red800)),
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
    footer: (context) => pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          'Dibuat ${formatTanggalPendek(dibuat)} pukul ${formatJam(dibuat)}',
          style: const pw.TextStyle(fontSize: 8),
        ),
        pw.Text(
          'Halaman ${context.pageNumber} / ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 8),
        ),
      ],
    ),
    build: (_) => [
      pw.SizedBox(height: 8),
      pw.Text(
        data.filter.label,
        style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
      ),
      if (data.resmi)
        pw.Text(
          'RESMI — hasil tutup buku',
          style: const pw.TextStyle(fontSize: 8),
        )
      else if (data.filter.buku != null)
        pw.Text(
          'SEMENTARA — periode belum ditutup',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.red800),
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
  DateTime? dibuat,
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
  final dibebankan = jumlah(denda.map((d) => d.n('nominal')));
  final dibayar = jumlah(denda.map((d) => d.n('dibayar')));
  final dihapus = jumlah(denda.map((d) => d.n('dihapus')));
  final riwayat = [
    for (final d in denda)
      [
        d.s('tanggal'),
        'Denda — ${d.s('nama')}',
        _uang(d.n('nominal')),
        _uang(d.n('dibayar')),
        _uang(d.n('nominal') - d.n('dibayar') - d.n('dihapus')),
      ],
  ]..sort((a, b) => a.first.compareTo(b.first));
  final dok = await _dokumen();
  dok.addPage(
    _halaman(data, 'Laporan Anggota', [
      _judul('Identitas anggota'),
      pw.Text('${a.s('nama')} • ${a.s('kode')}'),
      pw.Text(
        '${a.n('aktif') == 1 ? 'Aktif' : 'Nonaktif'} • Bergabung ${_tanggal(a.s('tanggal'))}',
      ),
      _judul('Ringkasan'),
      _tabel(
        ['Pekerjaan', 'Hadir', 'Tidak hadir', 'Izin/sakit'],
        [
          [
            '${kerja.length}',
            '${kerja.where((r) => r.s('hadir') == Kehadiran.hadir.name).length}',
            '${kerja.where((r) => r.s('hadir') == Kehadiran.tidakHadir.name).length}',
            '${kerja.where((r) => r.s('hadir') == Kehadiran.izin.name).length}',
          ],
        ],
      ),
      pw.SizedBox(height: 6),
      pw.Text(
        'Denda dibebankan: ${_uang(dibebankan)} • Dibayar: ${_uang(dibayar)}',
        style: const pw.TextStyle(fontSize: 10),
      ),
      if (dihapus > 0)
        pw.Text(
          'Dihapuskan: ${_uang(dihapus)}',
          style: const pw.TextStyle(fontSize: 10),
        ),
      pw.Text(
        'Denda belum dibayar: ${_uang(data.sisaDendaAnggota[id] ?? 0)}',
        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11),
      ),
      _judul('Riwayat pekerjaan dan kehadiran'),
      _tabel(
        ['Tanggal', 'Pekerjaan', 'Kehadiran', 'Denda'],
        [
          for (final r in kerja)
            [
              _tanggal(r.s('tanggal')),
              r.s('nama'),
              switch (r.s('hadir')) {
                'hadir' => 'Hadir',
                'tidakHadir' => 'Tidak Hadir',
                _ => 'Izin/Sakit',
              },
              _uang(r.n('denda')),
            ],
        ],
      ),
      _judul('Riwayat denda'),
      _tabel(
        ['Tanggal', 'Keterangan', 'Dibebankan', 'Dibayar', 'Sisa'],
        [
          for (final r in riwayat) [_tanggal(r.first), ...r.skip(1)],
        ],
      ),
      _judul('Pembayaran denda pada periode laporan'),
      _tabel(
        ['Tanggal', 'Keterangan', 'Nominal'],
        [
          for (final r in pembayaran)
            [_tanggal(r.s('tanggal')), r.s('nama'), _uang(r.n('nominal'))],
        ],
      ),
      pw.SizedBox(height: 10),
      pw.Text(
        'Seluruh upah borongan masuk ke kas organisasi. Denda dihitung dari total upah ÷ jumlah anggota hadir.',
        style: const pw.TextStyle(fontSize: 9),
      ),
    ], dibuat ?? DateTime.now()),
  );
  return (
    nama:
        'Laporan_${a.s('kode')}_${_aman(a.s('nama'))}_${_aman(data.filter.label)}.pdf',
    bytes: await dok.save(),
  );
}

Iterable<pw.Widget> _pekerjaan(DataLaporan d) => [
  _judul('Rekap pekerjaan'),
  _tabel(
    [
      'Tanggal',
      'Nama / jenis',
      'Pemberi kerja',
      'Upah',
      'Diterima',
      'Hadir',
      'Absen',
      'Denda',
    ],
    [
      for (final r in d.pekerjaan)
        [
          _tanggal(r.s('tanggal')),
          '${r.s('nama')} / ${r.s('jenis')}',
          r.s('pemberi'),
          _uang(r.n('nominal')),
          _uang(r.n('diterima')),
          '${r.n('hadir')}',
          '${r.n('absen')}',
          _uang(r.n('denda')),
        ],
    ],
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
    ),
    for (final (k, label) in [
      ('kategori', 'kategori'),
      ('kegiatan', 'kegiatan'),
      ('dana', 'dana'),
    ]) ...[
      _judul('Subtotal per $label'),
      _tabel(['Nama', 'Nominal'], subtotal(k)),
    ],
  ];
}

pw.Widget _grafikDana(DataLaporan data) => pw.SizedBox(
  height: 122,
  child: pw.Row(
    children: [
      pw.SizedBox(
        width: 122,
        child: pw.Chart(
          grid: pw.PieGrid(),
          datasets: [
            for (final d in data.dana)
              if (data.ringkas.dana[d.n('dana_id')]!.alokasi > 0)
                pw.PieDataSet(
                  value: data.ringkas.dana[d.n('dana_id')]!.alokasi,
                  color: _warna[d.n('dana_id') - 1],
                  legendPosition: pw.PieLegendPosition.none,
                  innerRadius: 24,
                ),
          ],
        ),
      ),
      pw.SizedBox(width: 16),
      pw.Expanded(
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (final d in data.dana)
              pw.Row(
                children: [
                  pw.Container(
                    width: 8,
                    height: 8,
                    color: _warna[d.n('dana_id') - 1],
                  ),
                  pw.SizedBox(width: 4),
                  pw.Expanded(
                    child: pw.Text(
                      '${d.s('nama')} • ${_uang(data.ringkas.dana[d.n('dana_id')]!.alokasi)}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    ],
  ),
);

Future<BerkasPdf> buatPdfGlobal(
  DataLaporan data,
  JenisLaporan jenis, {
  DateTime? dibuat,
}) async {
  final r = data.ringkas;
  final berkala = data.filter.buku != null;
  final isi = <pw.Widget>[];
  if (jenis == JenisLaporan.global) {
    isi.addAll([
      _judul('Ringkasan keuangan'),
      _tabel(
        ['Uraian', 'Nominal'],
        [
          ['Saldo kas awal', _uang(data.kasAwal)],
          ['Pemasukan tercatat (dasar alokasi)', _uang(data.tercatat)],
          ['Upah borongan', _uang(data.upah)],
          ['Denda dibebankan', _uang(data.totalDenda)],
          ['Pemasukan lain', _uang(data.lainnya)],
          [
            berkala
                ? 'Diterima dari pemasukan buku ini'
                : 'Diterima selama rentang',
            _uang(data.sudahDiterima),
          ],
          [
            berkala
                ? 'Penerimaan piutang buku sebelumnya'
                : 'Di antaranya penerimaan dari buku lain',
            _uang(data.penerimaanLama),
          ],
          ['Belum diterima (piutang)', _uang(r.piutang)],
          ['Pengeluaran aktual', _uang(data.biaya)],
          ['Uang kas nyata akhir', _uang(r.kas)],
        ],
      ),
      _judul(berkala ? 'Pembagian dana' : 'Saldo dana pada akhir rentang'),
      if (!berkala)
        pw.Text(
          'Persentase dan alokasi di bawah merujuk pada buku terakhir di akhir rentang, bukan pembagian ulang atas rentang ini.',
          style: const pw.TextStyle(fontSize: 8),
        ),
      _tabel(
        [
          'Dana',
          '%',
          'Awal',
          'Alokasi',
          'Keluar',
          'Pindah bersih',
          'Piutang dihapus',
          'Sisa',
        ],
        [
          for (final d in data.dana)
            [
              d.s('nama'),
              _persen(d.n('basis_poin')),
              _uang(r.dana[d.n('dana_id')]!.awal),
              _uang(r.dana[d.n('dana_id')]!.alokasi),
              _uang(r.dana[d.n('dana_id')]!.pengeluaran),
              _uang(
                r.dana[d.n('dana_id')]!.masuk - r.dana[d.n('dana_id')]!.keluar,
              ),
              _uang(r.dana[d.n('dana_id')]!.penghapusan),
              _uang(r.dana[d.n('dana_id')]!.saldo),
            ],
        ],
      ),
      if (r.tercatat > 0 && data.dana.isNotEmpty) _grafikDana(data),
      if (!r.seimbang)
        pw.Text('Perhatian: kas, piutang dan saldo dana tidak seimbang.'),
      _judul('Daftar piutang — belum masuk kas'),
      _tabel(
        ['Jenis', 'Pihak yang berutang', 'Pekerjaan', 'Sisa'],
        [
          for (final p in data.piutang)
            [
              p.s('jenis') == 'upah' ? 'Upah' : 'Denda',
              p.s('pihak'),
              p.s('nama'),
              _uang(p.n('sisa')),
            ],
        ],
      ),
      ..._pekerjaan(data),
      ..._pengeluaran(data),
      _judul('Rekap anggota'),
      pw.Text(
        '${data.anggota.where((a) => a.n('aktif') == 1).length} aktif • ${data.anggota.where((a) => a.n('aktif') == 0).length} nonaktif',
      ),
      _tabel(
        ['ID', 'Nama', 'Denda', 'Dibayar', 'Dihapus', 'Sisa', 'Status'],
        [for (final a in data.anggota) _rekapAnggota(data, a)],
      ),
    ]);
  } else if (jenis == JenisLaporan.pekerjaan) {
    isi.addAll([
      _judul('Ringkasan pekerjaan'),
      pw.Text(
        '${data.pekerjaan.length} pekerjaan • Upah ${_uang(data.upah)} • Denda ${_uang(data.totalDenda)}',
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
  dok.addPage(_halaman(data, jenis.label, isi, dibuat ?? DateTime.now()));
  return (
    nama: 'Laporan_${_aman(jenis.label)}_${_aman(data.filter.label)}.pdf',
    bytes: await dok.save(),
  );
}

List<String> _rekapAnggota(DataLaporan data, Baris a) {
  final rows = data.denda.where((d) => d.n('anggota_id') == a.n('id'));
  final nominal = jumlah(rows.map((d) => d.n('nominal')));
  final bayar = jumlah(rows.map((d) => d.n('dibayar')));
  final hapus = jumlah(rows.map((d) => d.n('dihapus')));
  final sisa = data.sisaDendaAnggota[a.n('id')] ?? 0;
  return [
    a.s('kode'),
    a.s('nama'),
    _uang(nominal),
    _uang(bayar),
    _uang(hapus),
    _uang(sisa),
    if (sisa > 0) 'Belum' else if (hapus > 0) 'Diselesaikan' else 'Lunas',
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

Future<void> bagikanPdf(List<BerkasPdf> pdf) async {
  final dir = await (await getTemporaryDirectory()).createTemp(
    'laporan-pemuda-',
  );
  final files = <XFile>[];
  for (final berkas in pdf) {
    final file = File(p.join(dir.path, berkas.nama));
    await file.writeAsBytes(berkas.bytes);
    files.add(XFile(file.path, mimeType: 'application/pdf'));
  }
  await Share.shareXFiles(files, text: 'Laporan Pemuda Masjid');
}
