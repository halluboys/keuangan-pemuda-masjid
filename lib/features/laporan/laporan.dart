import 'package:flutter/material.dart';

import '../../core/database/app_database.dart';
import '../../core/services/data_laporan.dart';
import '../../core/services/laporan_pdf.dart';
import '../../core/utils/currency.dart';
import '../../core/utils/identitas_anggota.dart';
import '../komponen.dart';

export '../../core/services/data_laporan.dart' show JenisLaporan;

enum AksiPdf { unduh, bagikan }

enum _Rentang {
  buku('Periode buku'),
  hari('Harian'),
  minggu('Mingguan'),
  bulan('Bulanan'),
  tahun('Tahunan'),
  bebas('Rentang tanggal');

  const _Rentang(this.label);
  final String label;
}

class Laporan extends StatefulWidget {
  const Laporan({
    super.key,
    required this.store,
    required this.buku,
    this.anggota,
    this.jenisAwal = JenisLaporan.global,
    this.aksiAwal,
    this.pekerjaan,
    this.kegiatan,
  });
  final AppDatabase store;
  final List<Baris> buku;
  final Baris? anggota;
  final JenisLaporan jenisAwal;
  final AksiPdf? aksiAwal;
  final int? pekerjaan, kegiatan;
  @override
  State<Laporan> createState() => _LaporanState();
}

class _LaporanState extends State<Laporan> {
  late JenisLaporan _jenis = widget.jenisAwal;
  late _Rentang _rentang = widget.buku.isEmpty ? _Rentang.bebas : _Rentang.buku;
  int? _periode, _orang, _pekerjaan, _kategori, _dana, _kegiatan;
  late String _dari =
      widget.buku.firstOrNull?.s('tanggal_buka') ?? widget.store.hariIni;
  late String _sampai = widget.store.hariIni;

  FilterLaporan _filter() {
    if (_rentang == _Rentang.buku) {
      final b = widget.buku.firstWhere(
        (b) => b.n('id') == _periode,
        orElse: () => widget.buku.first,
      );
      final dari = b.s('tanggal_buka');
      final sampai = b.s('tanggal_tutup').isEmpty
          ? widget.store.hariIni
          : b.s('tanggal_tutup');
      return (
        buku: b,
        dari: dari,
        sampai: sampai,
        label: '${b.s('nama')} (${tanggalTeks(dari)} – ${tanggalTeks(sampai)})',
        pekerjaan: _jenis == JenisLaporan.pekerjaan
            ? widget.pekerjaan ?? _pekerjaan
            : null,
        kategori: _jenis == JenisLaporan.pengeluaran ? _kategori : null,
        dana: _jenis == JenisLaporan.pengeluaran ? _dana : null,
        kegiatan: _jenis == JenisLaporan.pengeluaran
            ? widget.kegiatan ?? _kegiatan
            : null,
      );
    }
    final patokan = DateTime.parse(_sampai);
    final sekarang = DateTime.parse(widget.store.hariIni);
    final (awal, akhir) = switch (_rentang) {
      _Rentang.hari => (patokan, patokan),
      _Rentang.minggu => (
        DateTime(
          patokan.year,
          patokan.month,
          patokan.day - patokan.weekday + 1,
        ),
        DateTime(
          patokan.year,
          patokan.month,
          patokan.day + 7 - patokan.weekday,
        ),
      ),
      _Rentang.bulan => (
        DateTime(patokan.year, patokan.month),
        DateTime(patokan.year, patokan.month + 1, 0),
      ),
      _Rentang.tahun => (
        DateTime(patokan.year),
        DateTime(patokan.year, 12, 31),
      ),
      _ => (DateTime.parse(_dari), patokan),
    };
    final dari = tanggalIso(awal);
    final sampai = tanggalIso(akhir.isAfter(sekarang) ? sekarang : akhir);
    return (
      buku: null,
      dari: dari,
      sampai: sampai,
      label: '${tanggalTeks(dari)} – ${tanggalTeks(sampai)}',
      pekerjaan: _jenis == JenisLaporan.pekerjaan
          ? widget.pekerjaan ?? _pekerjaan
          : null,
      kategori: _jenis == JenisLaporan.pengeluaran ? _kategori : null,
      dana: _jenis == JenisLaporan.pengeluaran ? _dana : null,
      kegiatan: _jenis == JenisLaporan.pengeluaran
          ? widget.kegiatan ?? _kegiatan
          : null,
    );
  }

  @override
  Widget build(BuildContext context) => DataView(
    store: widget.store,
    muat: () async => (
      await widget.store.baca(
        'SELECT * FROM anggota ORDER BY nama COLLATE NOCASE',
      ),
      await widget.store.baca(
        "SELECT * FROM pekerjaan WHERE status='final' ORDER BY tanggal DESC,nama",
      ),
      await widget.store.baca(
        'SELECT * FROM kategori_pengeluaran ORDER BY nama',
      ),
      await widget.store.baca('SELECT * FROM dana ORDER BY id'),
      await widget.store.baca(
        'SELECT * FROM persentase_periode ORDER BY dana_id',
      ),
      await widget.store.baca(
        'SELECT k.*,p.nama buku FROM kegiatan k JOIN periode_buku p ON p.id=k.periode_id ORDER BY k.nama',
      ),
    ),
    builder: (context, data) {
      final (anggota, kerja, kategori, dana, danaPeriode, kegiatan) = data;
      final f = _filter();
      final orang =
          widget.anggota ??
          anggota.where((r) => r.n('id') == _orang).firstOrNull;
      final terkunci =
          widget.anggota != null ||
          widget.pekerjaan != null ||
          widget.kegiatan != null;
      final periode = f.buku?.n('id');
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          BagianForm('Jenis dan periode laporan', [
            if (!terkunci)
              pilih(
                'Jenis laporan',
                _jenis,
                {for (final j in JenisLaporan.values) j: j.label},
                (v) => setState(() => _jenis = v ?? JenisLaporan.global),
              ),
            if (terkunci)
              Text(_jenis.label, style: Theme.of(context).textTheme.titleLarge),
            pilih(
              'Pilihan periode',
              _rentang,
              {
                for (final r in _Rentang.values)
                  if (widget.buku.isNotEmpty || r != _Rentang.buku) r: r.label,
              },
              (v) => setState(() {
                _rentang = v ?? _Rentang.buku;
                if (_rentang == _Rentang.bebas &&
                    _sampai.compareTo(_dari) < 0) {
                  _sampai = _dari;
                }
                _pekerjaan = null;
                _kegiatan = null;
                _dana = null;
              }),
            ),
            if (_rentang == _Rentang.buku)
              pilih(
                'Periode buku',
                periode,
                {for (final b in widget.buku) b.n('id'): b.s('nama')},
                (v) => setState(() {
                  _periode = v;
                  _pekerjaan = null;
                  _kegiatan = null;
                  _dana = null;
                }),
              )
            else ...[
              if (_rentang == _Rentang.bebas)
                pilihTanggal(
                  context,
                  'Mulai',
                  _dari,
                  (v) => setState(() {
                    _dari = v;
                    if (_dari.compareTo(_sampai) > 0) _sampai = _dari;
                  }),
                  max: widget.store.hariIni,
                ),
              pilihTanggal(
                context,
                _rentang == _Rentang.bebas ? 'Sampai' : 'Tanggal acuan',
                _sampai,
                (v) => setState(() => _sampai = v),
                min: _rentang == _Rentang.bebas ? _dari : null,
                max: widget.store.hariIni,
              ),
            ],
          ]),
          if (_jenis == JenisLaporan.anggota ||
              _jenis == JenisLaporan.pengeluaran ||
              (_jenis == JenisLaporan.pekerjaan && widget.pekerjaan == null))
            BagianForm('Rincian laporan', [
              if (_jenis == JenisLaporan.anggota && widget.anggota == null)
                pilih(
                  'Anggota',
                  _orang,
                  {for (final a in anggota) a.n('id'): a.s('nama')},
                  (v) => setState(() => _orang = v),
                  rincian: rincianPemilihAnggota(anggota),
                ),
              if (orang != null && _jenis == JenisLaporan.anggota)
                KeteranganBaris([
                  orang.s('nama'),
                  orang.n('aktif') == 1 ? 'Aktif' : 'Nonaktif',
                ]),
              if (_jenis == JenisLaporan.pekerjaan && widget.pekerjaan == null)
                pilih(
                  'Pekerjaan',
                  _pekerjaan ?? 0,
                  {
                    0: 'Semua pekerjaan',
                    for (final p in kerja)
                      if (periode == null || p.n('periode_id') == periode)
                        p.n('id'): p.s('nama'),
                  },
                  (v) => setState(() => _pekerjaan = v == 0 ? null : v),
                ),
              if (_jenis == JenisLaporan.pengeluaran) ...[
                if (widget.kegiatan == null)
                  pilih(
                    'Kegiatan',
                    _kegiatan ?? 0,
                    {
                      0: 'Semua kegiatan',
                      for (final k in kegiatan)
                        if (periode == null || k.n('periode_id') == periode)
                          k.n('id'): '${k.s('nama')} (${k.s('buku')})',
                    },
                    (v) => setState(() => _kegiatan = v == 0 ? null : v),
                  ),
                pilih(
                  'Kategori',
                  _kategori ?? 0,
                  {
                    0: 'Semua kategori',
                    for (final k in kategori) k.n('id'): k.s('nama'),
                  },
                  (v) => setState(() => _kategori = v == 0 ? null : v),
                ),
                pilih('Dana', _dana ?? 0, {
                  0: 'Semua dana',
                  if (periode == null)
                    for (final d in dana) d.n('id'): d.s('nama')
                  else
                    for (final d in danaPeriode)
                      if (d.n('periode_id') == periode)
                        d.n('dana_id'): d.s('nama'),
                }, (v) => setState(() => _dana = v == 0 ? null : v)),
              ],
            ]),
          KartuBaris(
            leading: const Icon(Icons.date_range_rounded),
            title: const Text('Periode yang ditampilkan'),
            subtitle: Text(f.label),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.preview_rounded),
            label: const Text('Pratinjau laporan'),
            onPressed: _jenis == JenisLaporan.anggota && orang == null
                ? null
                : () => bukaHalaman(
                    context,
                    PratinjauLaporan(
                      store: widget.store,
                      filter: f,
                      jenis: _jenis,
                      anggota: orang,
                      aksiAwal: widget.aksiAwal,
                    ),
                  ),
          ),
        ],
      );
    },
  );
}

class PratinjauLaporan extends StatefulWidget {
  const PratinjauLaporan({
    super.key,
    required this.store,
    required this.filter,
    required this.jenis,
    this.anggota,
    this.aksiAwal,
  });
  final AppDatabase store;
  final FilterLaporan filter;
  final JenisLaporan jenis;
  final Baris? anggota;
  final AksiPdf? aksiAwal;
  @override
  State<PratinjauLaporan> createState() => _PratinjauLaporanState();
}

class _PratinjauLaporanState extends State<PratinjauLaporan> {
  bool _sibuk = false;
  late final _identitas = muatIdentitasAnggota(widget.store);
  late final _data = _muat();

  Future<(DataLaporan, List<Baris>)> _muat() async => (
    await muatLaporan(widget.store, widget.filter),
    widget.jenis == JenisLaporan.anggota ||
            widget.jenis == JenisLaporan.semuaAnggota
        ? await _identitas
        : const <Baris>[],
  );

  Future<void> _buat(DataLaporan data, AksiPdf aksi) async {
    if (_sibuk) return;
    setState(() => _sibuk = true);
    try {
      final daftar = <BerkasPdf>[];
      switch (widget.jenis) {
        case JenisLaporan.anggota:
          daftar.add(
            await buatPdfAnggota(
              widget.store,
              data,
              widget.anggota!,
              identitasAnggota: await _identitas,
            ),
          );
        case JenisLaporan.semuaAnggota:
          if (data.anggota.isEmpty) {
            throw StateError('Tidak ada anggota untuk dilaporkan.');
          }
          final identitas = await _identitas;
          for (final a in data.anggota) {
            daftar.add(
              await buatPdfAnggota(
                widget.store,
                data,
                a,
                identitasAnggota: identitas,
              ),
            );
          }
        default:
          daftar.add(
            await buatPdfGlobal(
              data,
              widget.jenis,
              hariIni: DateTime.parse(widget.store.hariIni),
            ),
          );
      }
      if (aksi == AksiPdf.bagikan) {
        if (mounted) await bagikanPdf(daftar);
        return;
      }
      var tersimpan = 0;
      String? uri;
      try {
        for (final pdf in daftar) {
          final hasil = await unduhPdf(pdf);
          tersimpan++;
          uri = hasil['uri'];
        }
      } catch (e) {
        if (tersimpan == 0) rethrow;
        if (mounted) {
          kabar(
            context,
            '$tersimpan dari ${daftar.length} PDF tersimpan. Sisanya gagal.',
          );
        }
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$tersimpan PDF tersimpan di Download/Pemuda Masjid.'),
          action: tersimpan == 1 && uri != null
              ? SnackBarAction(
                  label: 'Buka',
                  onPressed: () async {
                    try {
                      await bukaPdf(uri!);
                    } catch (e) {
                      if (mounted) kabar(context, pesanError(e));
                    }
                  },
                )
              : null,
        ),
      );
    } catch (e) {
      if (mounted) kabar(context, pesanError(e));
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sibuk,
    child: Scaffold(
      appBar: AppBar(title: const Text('Pratinjau laporan')),
      body: FutureBuilder(
        future: _data,
        builder: (context, s) {
          if (s.hasError) return daftarKosong(pesanError(s.error!));
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final (data, identitas) = s.requireData;
          final jenis = widget.jenis;
          final global = jenis == JenisLaporan.global;
          final anggota = jenis == JenisLaporan.anggota;
          final orang = anggota
              ? data.anggota
                        .where((a) => a.n('id') == widget.anggota!.n('id'))
                        .firstOrNull ??
                    widget.anggota!
              : null;
          final semua = jenis == JenisLaporan.semuaAnggota;
          final kerja = jenis == JenisLaporan.pekerjaan;
          final rekapDenda = orang == null
              ? null
              : data.rekapDendaAnggota(orang.n('id'));
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                jenis.label,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(data.filter.label),
              Text(
                data.resmi
                    ? 'Resmi — hasil tutup buku'
                    : data.filter.buku == null
                    ? 'Laporan rentang tanggal'
                    : 'Sementara — periode belum ditutup',
              ),
              if (global) ...[
                if (data.saldoAwal > 0)
                  KartuBaris(
                    title: const Text('Saldo lama'),
                    subtitle: const Text('Kas dari luar aplikasi'),
                    trailing: TeksNominal(formatRupiah(data.saldoAwal)),
                  ),
                KartuBaris(
                  title: const Text('Pemasukan tercatat'),
                  trailing: TeksNominal(formatRupiah(data.tercatat)),
                ),
                KartuBaris(
                  aksen: WarnaKartu.kas,
                  ringkasan: true,
                  title: const Text('Uang kas nyata'),
                  trailing: TeksNominal(formatRupiah(data.ringkas.kas)),
                ),
                if (data.pinjamanDiberikan > 0)
                  KartuBaris(
                    aksen: WarnaKartu.pinjaman,
                    title: const Text('Pinjaman diberikan'),
                    trailing: TeksNominal(
                      '− ${formatRupiah(data.pinjamanDiberikan)}',
                    ),
                  ),
                if (data.pengembalianPinjaman > 0)
                  KartuBaris(
                    aksen: WarnaKartu.pinjaman,
                    title: const Text('Pengembalian pinjaman'),
                    trailing: TeksNominal(
                      '+ ${formatRupiah(data.pengembalianPinjaman)}',
                    ),
                  ),
                for (final e in data.sisaMenurutJenis.entries)
                  KartuBaris(
                    title: Text(labelPiutang[e.key]!),
                    trailing: TeksNominal(formatRupiah(e.value)),
                  ),
                BagianForm('Rekap saldo dana', [
                  const Text(
                    'Masuk dan Keluar termasuk pindah dana serta pinjaman dan pengembaliannya. Keluar juga termasuk penghapusan piutang.',
                  ),
                  if (data.filter.buku == null)
                    const Text(
                      'Rekap merujuk pada buku terakhir di akhir rentang.',
                    ),
                  _tabelSaldoDana(context, data),
                ]),
                for (final r in data.piutang)
                  KartuBaris(
                    title: Text(r.s('pihak')),
                    subtitle: Text(r.s('nama')),
                    trailing: TeksNominal(formatRupiah(r.n('sisa'))),
                  ),
              ],
              if (global)
                KartuBaris(
                  title: Text('${data.pekerjaan.length} pekerjaan'),
                  trailing: TeksNominal(formatRupiah(data.upah)),
                ),
              if (global)
                KartuBaris(
                  title: Text('${data.pengeluaran.length} pengeluaran'),
                  trailing: TeksNominal(formatRupiah(data.biaya)),
                ),
              if (kerja)
                BagianForm('Uang masuk', [
                  for (final r in data.penerimaanPekerjaan)
                    KartuBaris(
                      aksen: WarnaKartu.pemasukan,
                      title: Text(r.jenis),
                      subtitle: KeteranganBaris([
                        'Seharusnya: ${formatRupiah(r.seharusnya)}',
                        'Sudah diterima: ${formatRupiah(r.diterima)}',
                        'Belum: ${formatRupiah(r.belum)}',
                      ]),
                    ),
                ]),
              if (kerja)
                for (final p in data.hariKerja)
                  KartuBaris(
                    title: Text(p.s('nama')),
                    subtitle: KeteranganBaris([
                      tanggalTeks(p.s('tanggal')),
                      'Hadir: ${p.n('hadir')}, Alpa: ${p.n('absen')}',
                      'Izin: ${p.n('izin')}, Sakit: ${p.n('sakit')}',
                    ]),
                    trailing: TeksNominal(formatRupiah(p.n('denda'))),
                  ),
              if (jenis == JenisLaporan.pengeluaran) ...[
                KartuBaris(
                  aksen: WarnaKartu.pengeluaran,
                  title: const Text('Uang keluar'),
                  subtitle: Text('${data.pengeluaran.length} pengeluaran'),
                  trailing: TeksNominal(formatRupiah(data.biaya)),
                ),
                for (final e in data.pengeluaran)
                  KartuBaris(
                    title: Text(e.s('nama')),
                    subtitle: Text(e.s('kegiatan')),
                    trailing: TeksNominal(formatRupiah(e.n('nominal'))),
                  ),
              ],
              if (orang != null && rekapDenda != null) ...[
                KartuBaris(
                  title: Text(namaAnggotaLaporan(orang, identitas)),
                  subtitle: orang.s('no_hp').isEmpty
                      ? null
                      : Text(orang.s('no_hp')),
                ),
                BagianForm('Denda anggota', [
                  if (rekapDenda.adaDenda)
                    for (final e in rekapDenda.rincian.entries)
                      KartuBaris(
                        title: Text(e.key),
                        trailing: TeksNominal(formatRupiah(e.value)),
                      )
                  else
                    const Text('Tidak ada denda sampai akhir periode.'),
                ]),
                for (final d in data.denda.where(
                  (d) => d.n('anggota_id') == widget.anggota!.n('id'),
                ))
                  KartuBaris(
                    title: Text(d.s('nama')),
                    subtitle: Text(tanggalTeks(d.s('tanggal'))),
                    trailing: TeksNominal(formatRupiah(d.n('nominal'))),
                  ),
              ],
              if (semua)
                Text(
                  'Satu PDF untuk masing-masing dari ${data.anggota.length} anggota.',
                ),
              const SizedBox(height: 12),
              if (_sibuk) const LinearProgressIndicator(),
              if (widget.aksiAwal == AksiPdf.bagikan) ...[
                _tombolBagikan(data),
                _tombolUnduh(data),
              ] else ...[
                _tombolUnduh(data),
                _tombolBagikan(data),
              ],
            ],
          );
        },
      ),
    ),
  );

  Widget _tabelSaldoDana(BuildContext context, DataLaporan data) {
    final tema = Theme.of(context);
    TableRow baris(
      List<String> sel, {
      bool tebal = false,
      bool judul = false,
    }) => TableRow(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: tema.colorScheme.outlineVariant),
        ),
      ),
      children: [
        for (final (i, teks) in sel.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Builder(
              builder: (context) {
                final isi = Text(
                  teks,
                  textAlign: i == 0 ? TextAlign.start : TextAlign.end,
                  style:
                      (i == 0 || judul
                              ? tema.textTheme.bodySmall!
                              : gayaNominal(
                                  context,
                                  dasar: tema.textTheme.bodySmall,
                                ))
                          .copyWith(fontWeight: tebal ? FontWeight.w700 : null),
                );
                return i == 0 || judul
                    ? isi
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: isi,
                      );
              },
            ),
          ),
      ],
    );
    return Semantics(
      label: 'Rekap saldo dana dalam rupiah',
      child: Table(
        columnWidths: const {0: FlexColumnWidth(1.5)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          baris(
            ['Dana', 'Saldo lama', 'Masuk', 'Keluar', 'Sisa'],
            tebal: true,
            judul: true,
          ),
          for (final (i, r) in data.rekapSaldoDana.indexed)
            baris([
              r.nama,
              for (final n in [r.lama, r.masuk, r.keluar, r.sisa])
                formatRupiah(n).replaceFirst('Rp ', ''),
            ], tebal: i == data.dana.length),
        ],
      ),
    );
  }

  Widget _tombolUnduh(DataLaporan data) => FilledButton.icon(
    onPressed: _sibuk ? null : () => _buat(data, AksiPdf.unduh),
    icon: const Icon(Icons.download_rounded),
    label: const Text('Unduh PDF'),
  );
  Widget _tombolBagikan(DataLaporan data) => OutlinedButton.icon(
    onPressed: _sibuk ? null : () => _buat(data, AksiPdf.bagikan),
    icon: const Icon(Icons.share_rounded),
    label: const Text('Bagikan ke WhatsApp'),
  );
}
