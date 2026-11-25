import 'dart:io';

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
      color: PdfColors.blue900,
    ),
  ),
);

pw.Widget _tabel(
  List<String> kepala,
  List<List<Object>> isi, {
  int? kategori,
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
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
      );

pw.Widget _teksKategori(String teks, int kategori) => pw.Text(
  teks,
  style: pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(kategori)),
);

List<Object> _barisKategori(String label, int nilai, int kategori) => [
  _teksKategori(label, kategori),
  _teksKategori(_uang(nilai), kategori),
];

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
  final rekap = data.rekapDendaAnggota(id);
  final namaBuku = data.filter.buku?.s('nama') ?? data.filter.label;
  final judul = 'Laporan ${a.s('nama')} $namaBuku';
  final dok = await _dokumen();
  dok.addPage(
    _halaman(data, judul, [
      _judul('Identitas anggota'),
      pw.Text('${a.s('nama')} • ${a.s('kode')}'),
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
    ], dibuat ?? DateTime.now()),
  );
  return (
    nama:
        '${judul.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()}.pdf',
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
          _barisKategori('Saldo kas awal', data.kasAwal, WarnaKeuangan.kas),
          if (data.saldoAwal > 0)
            _barisKategori('Saldo awal', data.saldoAwal, WarnaKeuangan.kas),
          _barisKategori(
            'Pemasukan tercatat (dasar alokasi)',
            data.tercatat,
            WarnaKeuangan.pemasukan,
          ),
          _barisKategori('Upah borongan', data.upah, WarnaKeuangan.upah),
          _barisKategori(
            'Denda dibebankan',
            data.totalDenda,
            WarnaKeuangan.denda,
          ),
          _barisKategori(
            'Pemasukan lain',
            data.lainnya,
            WarnaKeuangan.pemasukan,
          ),
          _barisKategori(
            berkala
                ? 'Diterima dari pemasukan buku ini'
                : 'Diterima selama rentang',
            data.sudahDiterima,
            WarnaKeuangan.pemasukan,
          ),
          _barisKategori(
            berkala
                ? 'Penerimaan piutang buku sebelumnya'
                : 'Di antaranya penerimaan dari buku lain',
            data.penerimaanLama,
            WarnaKeuangan.pemasukan,
          ),
          for (final e in data.sisaMenurutJenis.entries)
            _barisKategori(labelPiutang[e.key]!, e.value, _warnaPiutang(e.key)),
          _barisKategori(
            'Pengeluaran aktual',
            data.biaya,
            WarnaKeuangan.pengeluaran,
          ),
          _barisKategori('Uang kas nyata akhir', r.kas, WarnaKeuangan.kas),
        ],
      ),
      _judul('Rekap saldo dana'),
      pw.Text(
        'Awal gabungan = saldo bawaan buku sebelumnya + saldo awal dari luar aplikasi.',
        style: const pw.TextStyle(fontSize: 8),
      ),
      if (!berkala)
        pw.Text(
          'Persentase dan alokasi di bawah merujuk pada buku terakhir di akhir rentang, bukan pembagian ulang atas rentang ini.',
          style: const pw.TextStyle(fontSize: 8),
        ),
      _tabel(
        [
          'Dana',
          '%',
          'Awal gabungan',
          'Alokasi pemasukan',
          'Keluar',
          'Pindah bersih',
          'Piutang dihapus',
          'Saldo akhir',
        ],
        [
          for (final d in data.dana)
            [
              _teksKategori(
                d.s('nama'),
                WarnaKeuangan.untukDana(d.n('dana_id')),
              ),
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
          [
            'Total',
            '',
            _uang(data.totalDana.awal),
            _uang(data.totalDana.alokasi),
            _uang(data.totalDana.pengeluaran),
            _uang(data.totalDana.masuk - data.totalDana.keluar),
            _uang(data.totalDana.penghapusan),
            _uang(data.totalDana.saldo),
          ],
        ],
      ),
      if (r.tercatat > 0 && data.dana.isNotEmpty) _grafikDana(data),
      if (r.tercatat > 0)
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
      _judul('Daftar piutang — belum masuk kas'),
      _tabel(
        ['Jenis', 'Pihak yang berutang', 'Pekerjaan', 'Sisa'],
        [
          for (final p in data.piutang)
            [
              _teksKategori(
                p.s('jenis') == 'upah' ? 'Upah' : 'Denda',
                _warnaPiutang(p.s('jenis')),
              ),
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
  dok.addPage(_halaman(data, jenis.label, isi, dibuat ?? DateTime.now()));
  return (
    nama: 'Laporan_${_aman(jenis.label)}_${_aman(data.filter.label)}.pdf',
    bytes: await dok.save(),
  );
}

int _warnaPiutang(String jenis) =>
    jenis == 'upah' ? WarnaKeuangan.upah : WarnaKeuangan.denda;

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
