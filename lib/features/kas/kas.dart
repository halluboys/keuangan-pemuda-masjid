import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/database/app_database.dart';
import '../../core/keuangan/hitung.dart';
import '../../core/utils/currency.dart';
import '../../core/utils/rincian_denda.dart';
import '../../core/utils/whole_amount_input_formatter.dart';
import '../anggota/anggota.dart';
import '../komponen.dart';
import '../laporan/laporan.dart';
import '../pengaturan/pengaturan.dart';

const _bagian = {
  'pengeluaran': 'Pengeluaran',
  'denda': 'Denda',
  'piutang': 'Piutang',
  'pemasukan_lain': 'Pemasukan lain',
  'pemindahan_dana': 'Pindah dana',
  'kegiatan': 'Kegiatan',
};

String statusBayar(int nominal, int dibayar, int dihapus) {
  if (nominal <= dibayar + dihapus) {
    return dihapus > 0 ? 'Diselesaikan' : 'Lunas';
  }
  return dibayar > 0 || dihapus > 0 ? 'Sebagian' : 'Belum dibayar';
}

String _hariDenda(Baris d) {
  final tanggal = tanggalTeks(d.s('tanggal'));
  return d.n('hari_ke') == 0 ? tanggal : 'Hari ke-${d.n('hari_ke')}, $tanggal';
}

class Kas extends StatefulWidget {
  const Kas({
    super.key,
    required this.store,
    required this.buku,
    this.bagianAwal = 'pengeluaran',
  });
  final AppDatabase store;
  final List<Baris> buku;
  final String bagianAwal;
  @override
  State<Kas> createState() => _KasState();
}

class _KasState extends State<Kas> {
  late String bagian = widget.bagianAwal;
  int? _periode;
  AppDatabase get db => widget.store;

  @override
  Widget build(BuildContext context) {
    final buku = widget.buku.firstWhere(
      (b) => b.n('id') == _periode,
      orElse: () => widget.buku.first,
    );
    final bisaTambah =
        buku.s('tanggal_tutup').isEmpty &&
        ['pengeluaran', 'pemasukan_lain', 'pemindahan_dana'].contains(bagian);
    return Scaffold(
      floatingActionButton: bisaTambah
          ? FloatingActionButton(
              tooltip: 'Tambah ${_bagian[bagian]!.toLowerCase()}',
              child: const Icon(Icons.add_rounded),
              onPressed: () => bukaHalaman(
                context,
                FormKas(store: db, buku: buku, tabel: bagian),
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: LayoutBuilder(
              builder: (context, ukuran) => Wrap(
                spacing: 6,
                children: [
                  for (final e in _bagian.entries)
                    SizedBox(
                      width: (ukuran.maxWidth - 13) / 3,
                      child: Semantics(
                        selected: bagian == e.key,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 44),
                            textStyle: Theme.of(context).textTheme.labelMedium,
                            backgroundColor: bagian == e.key
                                ? Theme.of(context).colorScheme.primaryContainer
                                : null,
                            foregroundColor: bagian == e.key
                                ? Theme.of(
                                    context,
                                  ).colorScheme.onPrimaryContainer
                                : Theme.of(context).colorScheme.onSurface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () => setState(() => bagian = e.key),
                          child: Text(
                            e.key == 'pemasukan_lain' ? 'Pemasukan' : e.value,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: switch (bagian) {
              'denda' => DaftarDenda(store: db),
              'piutang' => DaftarPiutang(store: db),
              'kegiatan' => DaftarKegiatan(store: db, buku: widget.buku),
              _ => DaftarArus(
                key: ValueKey(bagian),
                store: db,
                tabel: bagian,
                buku: widget.buku,
                periode: buku,
                pilihPeriode: (v) => setState(() => _periode = v),
              ),
            },
          ),
        ],
      ),
    );
  }
}

class DaftarPiutang extends StatelessWidget {
  const DaftarPiutang({
    super.key,
    required this.store,
    this.periode,
    this.jenis,
  });
  final AppDatabase store;
  final int? periode;
  final String? jenis;
  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: () async => [
      for (final r in await store.piutang(periode: periode))
        if (jenis == null || r.s('jenis') == jenis) r,
    ],
    builder: (context, data) => data.isEmpty
        ? daftarKosong('Tidak ada piutang yang belum diselesaikan.')
        : ListView(
            children: [
              KartuBaris(
                title: const Text('Total belum masuk kas'),
                trailing: Text(
                  formatRupiah(jumlah(data.map((r) => r.n('sisa')))),
                ),
              ),
              for (final r in data)
                KartuBaris(
                  aksen: r.s('jenis') == 'upah'
                      ? WarnaKartu.upah
                      : WarnaKartu.denda,
                  title: Text(r.s('pihak')),
                  subtitle: KeteranganBaris([
                    "${r.s('jenis') == 'upah' ? 'Upah' : 'Denda'}: ${r.s('nama')}",
                    if (r.s('jenis') == 'denda') ...[
                      pemberiDenda(r),
                      _hariDenda(r),
                      sebabDenda(r),
                      caraHitungDenda(r),
                    ],
                  ]),
                  trailing: Text(formatRupiah(r.n('sisa'))),
                  onTap: () => bukaHalaman(
                    context,
                    DetailPiutang(
                      store: store,
                      jenis: r.s('jenis'),
                      id: r.n('sumber_id'),
                    ),
                  ),
                ),
            ],
          ),
  );
}

class DaftarDenda extends StatefulWidget {
  const DaftarDenda({super.key, required this.store});
  final AppDatabase store;
  @override
  State<DaftarDenda> createState() => _DaftarDendaState();
}

class _DaftarDendaState extends State<DaftarDenda> {
  String filter = '';
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: pilih('Status denda', filter, const {
          '': 'Semua',
          'Belum dibayar': 'Belum dibayar',
          'Sebagian': 'Sebagian',
          'Lunas': 'Lunas',
          'Diselesaikan': 'Diselesaikan',
          'Dibatalkan': 'Dibatalkan',
        }, (v) => setState(() => filter = v ?? '')),
      ),
      Expanded(
        child: DataView(
          store: widget.store,
          muat: () => widget.store.baca(
            """SELECT d.*,a.nama anggota,$namaPekerjaanDenda pekerjaan,
      COALESCE((SELECT SUM(nominal) FROM pembayaran_denda WHERE sumber_id=d.id AND status='aktif'),0) dibayar,
      COALESCE((SELECT SUM(nominal) FROM penghapusan_piutang WHERE sumber_id=d.id AND jenis='denda' AND status='aktif'),0) dihapus
      FROM denda d JOIN anggota a ON a.id=d.anggota_id
      ORDER BY d.tanggal DESC,d.id DESC""",
          ),
          builder: (context, data) {
            String status(Baris r) => r.s('status') == 'batal'
                ? 'Dibatalkan'
                : statusBayar(r.n('nominal'), r.n('dibayar'), r.n('dihapus'));
            final rows = data
                .where((r) => filter.isEmpty || status(r) == filter)
                .toList();
            if (rows.isEmpty) {
              return daftarKosong('Tidak ada denda yang sesuai.');
            }
            return ListView.builder(
              itemCount: rows.length,
              itemBuilder: (context, i) {
                final r = rows[i];
                return KartuBaris(
                  aksen: WarnaKartu.denda,
                  title: Text(r.s('anggota')),
                  subtitle: KeteranganBaris([
                    r.s('pekerjaan'),
                    pemberiDenda(r),
                    _hariDenda(r),
                    sebabDenda(r),
                    caraHitungDenda(r),
                    status(r),
                  ]),
                  trailing: Text(
                    formatRupiah(
                      r.s('status') == 'batal'
                          ? r.n('nominal')
                          : r.n('nominal') - r.n('dibayar') - r.n('dihapus'),
                    ),
                  ),
                  onTap: () => bukaHalaman(
                    context,
                    DetailPiutang(
                      store: widget.store,
                      jenis: 'denda',
                      id: r.n('id'),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    ],
  );
}

class DetailPiutang extends StatelessWidget {
  const DetailPiutang({
    super.key,
    required this.store,
    required this.jenis,
    required this.id,
  });
  final AppDatabase store;
  final String jenis;
  final int id;

  @override
  Widget build(BuildContext context) {
    final upah = jenis == 'upah';
    final tabel = upah ? 'penerimaan_upah' : 'pembayaran_denda';
    return DataView(
      store: store,
      muat: () async => (
        (await store.baca(
          upah
              ? 'SELECT * FROM pekerjaan WHERE id=?'
              : """SELECT d.*,a.nama pihak,$namaPekerjaanDenda nama FROM denda d
          JOIN anggota a ON a.id=d.anggota_id WHERE d.id=?""",
          [id],
        )).single,
        await store.baca(
          'SELECT * FROM $tabel WHERE sumber_id=? ORDER BY tanggal DESC,id DESC',
          [id],
        ),
        await store.baca(
          'SELECT * FROM penghapusan_piutang WHERE jenis=? AND sumber_id=? ORDER BY tanggal DESC,id DESC',
          [jenis, id],
        ),
        await store.bukuAktif(),
      ),
      builder: (context, data) {
        final (p, bayar, hapus, buku) = data;
        final diterima = jumlah(
          bayar
              .where((r) => r.s('status') == 'aktif')
              .map((r) => r.n('nominal')),
        );
        final dihapus = jumlah(
          hapus
              .where((r) => r.s('status') == 'aktif')
              .map((r) => r.n('nominal')),
        );
        final sisa = p.s('status') == 'batal'
            ? 0
            : p.n('nominal') - diterima - dihapus;
        final judul = upah ? 'Penerimaan upah' : 'Pembayaran denda';
        final pihak = p.s(upah ? 'pemberi' : 'pihak');
        Widget rincian(String t, Baris r) {
          final batal = r.s('status') == 'batal';
          final bisaBatal =
              !batal &&
              (r['periode_id'] == null || r.n('periode_id') == buku?.n('id'));
          return KartuBaris(
            title: Text(formatRupiah(r.n('nominal'))),
            subtitle: KeteranganBaris([
              tanggalTeks(r.s('tanggal')),
              if (r.s('alasan').isNotEmpty) r.s('alasan'),
              if (batal) 'Dibatalkan: ${r.s('alasan_batal')}',
            ]),
            trailing: bisaBatal
                ? IconButton(
                    tooltip: 'Batalkan transaksi',
                    icon: const Icon(Icons.cancel_rounded),
                    onPressed: () => batalkan(context, store, t, r.n('id')),
                  )
                : null,
          );
        }

        return Scaffold(
          appBar: AppBar(title: Text(judul)),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                p.s('nama'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (pihak.isNotEmpty) Text(pihak),
              if (!upah)
                KeteranganBaris([
                  pemberiDenda(p),
                  _hariDenda(p),
                  sebabDenda(p),
                  caraHitungDenda(p),
                ]),
              Text('Total: ${formatRupiah(p.n('nominal'))}'),
              Text('Diterima: ${formatRupiah(diterima)}'),
              if (dihapus > 0) Text('Dihapuskan: ${formatRupiah(dihapus)}'),
              KartuBaris(
                aksen: upah ? WarnaKartu.upah : WarnaKartu.denda,
                title: const Text('Sisa piutang'),
                subtitle: Text(
                  p.s('status') == 'batal'
                      ? 'Dibatalkan'
                      : statusBayar(p.n('nominal'), diterima, dihapus),
                ),
                trailing: Text(formatRupiah(sisa)),
              ),
              if (sisa > 0) ...[
                if (!upah)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.person_rounded),
                    label: const Text('Lihat denda anggota'),
                    onPressed: () => bukaHalaman(
                      context,
                      ProfilAnggota(store: store, id: p.n('anggota_id')),
                    ),
                  ),
                FilledButton.icon(
                  icon: const Icon(Icons.add_rounded),
                  label: Text(
                    upah ? 'Catat uang diterima' : 'Catat pembayaran',
                  ),
                  onPressed: () => bukaHalaman(
                    context,
                    FormPenerimaan(
                      store: store,
                      jenis: jenis,
                      id: id,
                      sisa: sisa,
                    ),
                  ),
                ),
                if (buku != null)
                  TextButton(
                    onPressed: () => bukaHalaman(
                      context,
                      FormPenerimaan(
                        store: store,
                        jenis: jenis,
                        id: id,
                        sisa: sisa,
                        penghapusan: true,
                      ),
                    ),
                    child: const Text('Hapuskan piutang dengan alasan'),
                  ),
              ],
              const Divider(),
              Text(
                'Riwayat penerimaan',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (bayar.isEmpty) const Text('Belum ada penerimaan.'),
              for (final r in bayar) rincian(tabel, r),
              if (hapus.isNotEmpty)
                Text(
                  'Riwayat penghapusan',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              for (final r in hapus) rincian('penghapusan_piutang', r),
              if (p.s('status') == 'batal')
                Text('Alasan pembatalan: ${p.s('alasan_batal')}'),
            ],
          ),
        );
      },
    );
  }
}

class FormPenerimaan extends StatefulWidget {
  const FormPenerimaan({
    super.key,
    required this.store,
    required this.jenis,
    required this.id,
    required this.sisa,
    this.penghapusan = false,
  });
  final AppDatabase store;
  final String jenis;
  final int id;
  final int sisa;
  final bool penghapusan;
  @override
  State<FormPenerimaan> createState() => _FormPenerimaanState();
}

class _FormPenerimaanState extends State<FormPenerimaan> {
  late int nominal = widget.sisa;
  late String tanggal = widget.store.hariIni;
  String alasan = '';
  @override
  Widget build(BuildContext context) => HalamanForm(
    judul: widget.penghapusan
        ? 'Hapuskan piutang'
        : (widget.jenis == 'upah'
              ? 'Catat penerimaan upah'
              : 'Catat pembayaran denda'),
    isi: (context) => Column(
      children: [
        Text('Sisa piutang: ${formatRupiah(widget.sisa)}'),
        const SizedBox(height: 12),
        kolom(
          'Nominal',
          formatRupiahInput(widget.sisa),
          (v) => nominal = parseWholeAmountInput(v) ?? 0,
          nominal: true,
        ),
        pilihTanggal(
          context,
          'Tanggal',
          tanggal,
          (v) => setState(() => tanggal = v),
          max: widget.store.hariIni,
        ),
        if (widget.penghapusan)
          kolom(
            'Alasan penghapusan',
            '',
            (v) => alasan = v,
            wajib: true,
            baris: 2,
          ),
      ],
    ),
    simpan: (context) async {
      if (nominal > widget.sisa) {
        throw StateError('Nominal melebihi sisa piutang.');
      }
      if (!await cekNominal(context, nominal)) return false;
      await widget.store.terima(
        widget.jenis,
        widget.id,
        tanggal,
        nominal,
        hapus: widget.penghapusan ? alasan : null,
      );
      return true;
    },
  );
}

class DaftarArus extends StatefulWidget {
  const DaftarArus({
    super.key,
    required this.store,
    required this.tabel,
    required this.buku,
    required this.periode,
    required this.pilihPeriode,
  });
  final AppDatabase store;
  final String tabel;
  final List<Baris> buku;
  final Baris periode;
  final ValueChanged<int?> pilihPeriode;
  @override
  State<DaftarArus> createState() => _DaftarArusState();
}

class _DaftarArusState extends State<DaftarArus> {
  int? _dana;
  int? _kategori;
  String? _mulai;
  String? _akhir;

  @override
  Widget build(BuildContext context) {
    final id = widget.periode.n('id');
    final t = widget.tabel;
    final pengeluaran = t == 'pengeluaran';
    final pindah = t == 'pemindahan_dana';
    final terbuka = widget.periode.s('tanggal_tutup').isEmpty;
    return DataView(
      store: widget.store,
      muat: () async => (
        await widget.store.baca(
          pengeluaran
              ? """SELECT x.id,x.nama,x.nominal,x.tanggal,x.status,x.kode,x.catatan,x.alasan_batal,x.kategori_id,x.dana_id,
           x.foto IS NOT NULL punya_foto,k.nama kategori,d.nama dana,COALESCE(g.nama,'') kegiatan
           FROM pengeluaran x JOIN kategori_pengeluaran k ON k.id=x.kategori_id
           JOIN persentase_periode d ON d.dana_id=x.dana_id AND d.periode_id=x.periode_id
           LEFT JOIN kegiatan g ON g.id=x.kegiatan_id WHERE x.periode_id=? ORDER BY x.tanggal DESC,x.id DESC"""
              : pindah
              ? """SELECT x.*,f.nama dari_nama,k.nama ke_nama FROM pemindahan_dana x
              JOIN persentase_periode f ON f.dana_id=x.dari AND f.periode_id=x.periode_id
              JOIN persentase_periode k ON k.dana_id=x.ke AND k.periode_id=x.periode_id
              WHERE x.periode_id=? ORDER BY x.tanggal DESC,x.id DESC"""
              : 'SELECT * FROM pemasukan_lain WHERE periode_id=? ORDER BY tanggal DESC,id DESC',
          [id],
        ),
        await widget.store.baca(
          'SELECT * FROM persentase_periode WHERE periode_id=? ORDER BY dana_id',
          [id],
        ),
        await widget.store.baca(
          'SELECT * FROM kategori_pengeluaran ORDER BY nama',
        ),
      ),
      builder: (context, data) {
        final (rows, dana, kategori) = data;
        final hasil = rows
            .where(
              (r) =>
                  (_dana == null || _dana == r.n('dana_id')) &&
                  (_kategori == null || _kategori == r.n('kategori_id')) &&
                  (_mulai == null || r.s('tanggal').compareTo(_mulai!) >= 0) &&
                  (_akhir == null || r.s('tanggal').compareTo(_akhir!) <= 0),
            )
            .toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 80),
          children: [
            pilih(
              'Periode buku',
              id,
              {for (final b in widget.buku) b.n('id'): b.s('nama')},
              (v) {
                _mulai = null;
                _akhir = null;
                widget.pilihPeriode(v);
              },
            ),
            if (pengeluaran)
              ExpansionTile(
                title: const Text('Filter pengeluaran'),
                children: [
                  pilih('Dana', _dana ?? 0, {
                    0: 'Semua dana',
                    for (final d in dana) d.n('dana_id'): d.s('nama'),
                  }, (v) => setState(() => _dana = v == 0 ? null : v)),
                  pilih(
                    'Kategori',
                    _kategori ?? 0,
                    {
                      0: 'Semua kategori',
                      for (final k in kategori) k.n('id'): k.s('nama'),
                    },
                    (v) => setState(() => _kategori = v == 0 ? null : v),
                  ),
                  pilihTanggal(
                    context,
                    'Dari tanggal',
                    _mulai ?? '',
                    (v) => setState(() => _mulai = v),
                    max: widget.store.hariIni,
                  ),
                  pilihTanggal(
                    context,
                    'Sampai tanggal',
                    _akhir ?? '',
                    (v) => setState(() => _akhir = v),
                    min: _mulai,
                    max: widget.store.hariIni,
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _mulai = null;
                      _akhir = null;
                      _dana = null;
                      _kategori = null;
                    }),
                    child: const Text('Bersihkan filter'),
                  ),
                ],
              ),
            if (hasil.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Belum ada transaksi yang sesuai.'),
              ),
            for (final r in hasil)
              KartuBaris(
                aksen: warnaArus(t),
                title: Text(
                  pindah
                      ? '${r.s('dari_nama')} → ${r.s('ke_nama')}'
                      : r.s('nama'),
                ),
                subtitle: KeteranganBaris([
                  tanggalTeks(r.s('tanggal')),
                  if (pengeluaran) r.s('kategori'),
                  if (r.s('status') == 'batal') 'Dibatalkan',
                ]),
                trailing: Text(formatRupiah(r.n('nominal'))),
                onTap: () => bukaHalaman(
                  context,
                  DetailArus(
                    store: widget.store,
                    tabel: t,
                    id: r.n('id'),
                    ringkas: r,
                    terbuka: terbuka,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class DetailArus extends StatelessWidget {
  const DetailArus({
    super.key,
    required this.store,
    required this.tabel,
    required this.id,
    required this.ringkas,
    required this.terbuka,
  });
  final AppDatabase store;
  final String tabel;
  final int id;
  final Baris ringkas;
  final bool terbuka;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_bagian[tabel]!)),
    body: DataView(
      store: store,
      muat: () async =>
          (await store.baca('SELECT * FROM $tabel WHERE id=?', [id])).single,
      builder: (context, r) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            r.s('nama').isEmpty
                ? '${ringkas.s('dari_nama')} → ${ringkas.s('ke_nama')}'
                : r.s('nama'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          KeteranganBaris([r.s('kode'), tanggalTeks(r.s('tanggal'))]),
          Text(
            formatRupiah(r.n('nominal')),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final (label, teks) in [
            ('Kategori', ringkas.s('kategori')),
            ('Dana', ringkas.s('dana')),
            ('Kegiatan', ringkas.s('kegiatan')),
            ('Jenis', r.s('jenis')),
            ('Keterangan', r.s('catatan')),
            ('Alasan', r.s('alasan')),
          ])
            if (teks.isNotEmpty) Text('$label: $teks'),
          if (r['foto'] case final Uint8List foto)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Image.memory(
                foto,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Text('Foto bukti tidak dapat dibuka.'),
              ),
            ),
          if (r.s('status') == 'batal')
            Text('Dibatalkan: ${r.s('alasan_batal')}')
          else if (terbuka)
            TextButton(
              onPressed: () => batalkan(context, store, tabel, id),
              child: const Text('Batalkan transaksi'),
            ),
        ],
      ),
    ),
  );
}

class FormKas extends StatelessWidget {
  const FormKas({
    super.key,
    required this.store,
    required this.buku,
    required this.tabel,
  });
  final AppDatabase store;
  final Baris buku;
  final String tabel;
  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: () async => (
      await store.danaPeriode(buku.n('id')),
      await store.baca('SELECT * FROM kategori_pengeluaran ORDER BY id'),
      await store.baca(
        'SELECT DISTINCT nama FROM kegiatan WHERE periode_id=? ORDER BY nama COLLATE NOCASE',
        [buku.n('id')],
      ),
    ),
    builder: (context, data) => _IsiKas(
      store: store,
      buku: buku,
      tabel: tabel,
      dana: data.$1,
      kategori: data.$2,
      kegiatan: data.$3,
    ),
  );
}

class _IsiKas extends StatefulWidget {
  const _IsiKas({
    required this.store,
    required this.buku,
    required this.tabel,
    required this.dana,
    required this.kategori,
    required this.kegiatan,
  });
  final AppDatabase store;
  final Baris buku;
  final String tabel;
  final List<Baris> dana, kategori, kegiatan;
  @override
  State<_IsiKas> createState() => _IsiKasState();
}

class _IsiKasState extends State<_IsiKas> {
  int get _danaAwal => widget.dana.first.n('id');

  int _danaKategori(Baris kategori) {
    final id = kategori.n('dana_id');
    return widget.dana.any((d) => d.n('id') == id) ? id : _danaAwal;
  }

  late final nilai = <String, Object?>{
    'tanggal': widget.store.hariIni,
    'nominal': 0,
    'kategori_id': widget.kategori.first.n('id'),
    'dana_id': _danaKategori(widget.kategori.first),
    'dari': _danaAwal,
    'ke':
        widget.dana
            .where((d) => d.n('alokasi_aktif') == 1 && d.n('id') != _danaAwal)
            .firstOrNull
            ?.n('id') ??
        _danaAwal,
    'jenis': 'Donasi/Infak',
  };
  int _versiKegiatan = 0;

  Future<bool> _simpan(BuildContext context) async {
    final nominal = nilai.n('nominal');
    final peringatan = <String>[];
    if (widget.tabel != 'pemasukan_lain') {
      final r = await widget.store.ringkasan(widget.buku.n('id'));
      final danaId = nilai.n(
        widget.tabel == 'pengeluaran' ? 'dana_id' : 'dari',
      );
      final liburan =
          widget.tabel == 'pengeluaran' &&
          widget.kategori.any(
            (k) =>
                k.n('id') == nilai.n('kategori_id') &&
                k.s('nama') == 'Liburan Anggota',
          );
      await widget.store.cekPenggunaanDana(
        widget.buku.n('id'),
        danaId,
        nominal,
        liburan: liburan,
      );
      final dana = r.dana[danaId]!;
      if (nominal > dana.saldo) {
        peringatan.add(
          'Nominal melebihi saldo dana (${formatRupiah(dana.saldo)}).',
        );
      }
      if (widget.tabel == 'pengeluaran' && nominal > r.kas) {
        peringatan.add(
          'Uang kas nyata tidak cukup (${formatRupiah(r.kas)} tersedia).',
        );
      }
    }
    if (!context.mounted || !await cekNominal(context, nominal, peringatan)) {
      return false;
    }
    await widget.store.catatKas(widget.tabel, nilai);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final dana = {
      for (final r in widget.dana)
        r.n('id'): r.n('alokasi_aktif') == 1
            ? r.s('nama')
            : "${r.s('nama')} (saldo bawaan)",
    };
    final tujuan = {
      for (final r in widget.dana)
        if (r.n('alokasi_aktif') == 1) r.n('id'): r.s('nama'),
    };
    final pengeluaran = widget.tabel == 'pengeluaran';
    final pindah = widget.tabel == 'pemindahan_dana';
    return HalamanForm(
      judul: 'Tambah ${_bagian[widget.tabel]!.toLowerCase()}',
      simpan: _simpan,
      bolehSimpan: pindah ? () => nilai.n('dari') != nilai.n('ke') : null,
      isi: (context) => BagianForm('Rincian transaksi', [
        if (!pindah)
          kolom(
            pengeluaran ? 'Nama pengeluaran' : 'Nama pemasukan',
            nilai.s('nama'),
            (v) => nilai['nama'] = v,
            wajib: true,
          ),
        if (pengeluaran) ...[
          Row(
            children: [
              Expanded(
                child: pilih(
                  'Kategori',
                  nilai.n('kategori_id'),
                  {for (final k in widget.kategori) k.n('id'): k.s('nama')},
                  (v) {
                    if (v != null) {
                      setState(() {
                        nilai['kategori_id'] = v;
                        nilai['dana_id'] = _danaKategori(
                          widget.kategori.firstWhere((k) => k.n('id') == v),
                        );
                      });
                    }
                  },
                ),
              ),
              IconButton(
                tooltip: 'Tambah kategori',
                icon: const Icon(Icons.add_rounded),
                onPressed: () =>
                    tambahKategori(context, widget.store, widget.dana),
              ),
            ],
          ),
          pilih(
            'Sumber dana',
            nilai.n('dana_id'),
            dana,
            (v) => setState(() => nilai['dana_id'] = v ?? _danaAwal),
          ),
          kolom(
            'Kegiatan (opsional)',
            nilai.s('kegiatan'),
            (v) => nilai['kegiatan'] = v,
            key: ValueKey(_versiKegiatan),
            hint: 'Contoh: Maulid 2026',
          ),
          if (widget.kegiatan.isNotEmpty)
            Wrap(
              spacing: 6,
              children: [
                for (final k in widget.kegiatan.take(8))
                  ActionChip(
                    label: Text(k.s('nama')),
                    onPressed: () => setState(() {
                      nilai['kegiatan'] = k.s('nama');
                      _versiKegiatan++;
                    }),
                  ),
              ],
            ),
        ] else if (pindah) ...[
          pilih(
            'Dari dana',
            nilai.n('dari'),
            dana,
            (v) => setState(() => nilai['dari'] = v ?? _danaAwal),
          ),
          pilih(
            'Ke dana',
            nilai.n('ke'),
            tujuan,
            (v) => setState(() => nilai['ke'] = v ?? _danaAwal),
          ),
          kolom(
            'Alasan pemindahan',
            nilai.s('alasan'),
            (v) => nilai['alasan'] = v,
            wajib: true,
            baris: 2,
          ),
        ] else
          pilih(
            'Jenis pemasukan',
            nilai.s('jenis'),
            const {
              'Donasi/Infak': 'Donasi/Infak',
              'Iuran': 'Iuran',
              'Lainnya': 'Lainnya',
            },
            (v) => setState(() => nilai['jenis'] = v ?? 'Lainnya'),
          ),
        pilihTanggal(
          context,
          'Tanggal',
          nilai.s('tanggal'),
          (v) => setState(() => nilai['tanggal'] = v),
          min: widget.buku.s('tanggal_buka'),
          max: widget.store.hariIni,
        ),
        kolom(
          'Nominal',
          '',
          (v) => nilai['nominal'] = parseWholeAmountInput(v) ?? 0,
          nominal: true,
        ),
        if (!pindah)
          kolom('Keterangan', '', (v) => nilai['catatan'] = v, baris: 2),
        if (pengeluaran) ...[
          OutlinedButton.icon(
            onPressed: () async {
              try {
                final foto = await ambilFoto();
                if (foto != null && mounted) {
                  setState(() => nilai['foto'] = foto);
                }
              } catch (e) {
                if (context.mounted) kabar(context, pesanError(e));
              }
            },
            icon: const Icon(Icons.image_rounded),
            label: const Text('Pilih foto bukti (opsional)'),
          ),
          if (nilai['foto'] case final Uint8List foto) ...[
            Image.memory(foto, height: 110, fit: BoxFit.contain),
            TextButton(
              onPressed: () => setState(() => nilai.remove('foto')),
              child: const Text('Lepas foto'),
            ),
          ],
        ],
      ]),
    );
  }
}

class DaftarKegiatan extends StatelessWidget {
  const DaftarKegiatan({super.key, required this.store, required this.buku});
  final AppDatabase store;
  final List<Baris> buku;
  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: () =>
        store.baca("""SELECT k.*,p.nama buku,COALESCE(SUM(x.nominal),0) total
      FROM kegiatan k JOIN periode_buku p ON p.id=k.periode_id
      LEFT JOIN pengeluaran x ON x.kegiatan_id=k.id AND x.status='aktif'
      GROUP BY k.id ORDER BY k.periode_id DESC,k.nama"""),
    builder: (context, rows) => rows.isEmpty
        ? daftarKosong(
            'Belum ada kegiatan. Isi kolom Kegiatan saat mencatat pengeluaran.',
          )
        : ListView(
            children: [
              for (final k in rows)
                KartuBaris(
                  title: Text(k.s('nama')),
                  subtitle: Text(k.s('buku')),
                  trailing: Text(formatRupiah(k.n('total'))),
                  onTap: () => bukaHalaman(
                    context,
                    Scaffold(
                      appBar: AppBar(title: Text(k.s('nama'))),
                      body: Laporan(
                        store: store,
                        buku: buku
                            .where((b) => b.n('id') == k.n('periode_id'))
                            .toList(),
                        jenisAwal: JenisLaporan.pengeluaran,
                        kegiatan: k.n('id'),
                      ),
                    ),
                  ),
                ),
            ],
          ),
  );
}
