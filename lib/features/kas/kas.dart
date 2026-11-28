import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/database/app_database.dart';
import '../../core/keuangan/hitung.dart';
import '../../core/utils/currency.dart';
import '../../core/utils/identitas_anggota.dart';
import '../../core/utils/rincian_denda.dart';
import '../../core/utils/whole_amount_input_formatter.dart';
import '../anggota/anggota.dart';
import '../komponen.dart';
import '../laporan/laporan.dart';
import '../pengaturan/pengaturan.dart';

part 'pinjaman.dart';

const _bagian = {
  'pengeluaran': 'Pengeluaran',
  'pinjaman': 'Pinjaman diberikan',
  'pemasukan_lain': 'Pemasukan lain',
  ..._menuLain,
};

const _menuLain = {
  'pemindahan_dana': 'Pindah dana',
  'kegiatan': 'Kegiatan',
  'denda': 'Riwayat denda',
};

final _kategoriBelumMasuk = {
  'denda': labelPiutang['denda']!,
  'upah': 'Upah belum dibayar pemberi kerja',
  'pinjaman': 'Pinjaman belum kembali',
};

const _jenisPemasukan = {
  'penerimaan_upah': (filter: 'Upah', label: 'Upah macul'),
  'pembayaran_denda': (filter: 'Denda', label: 'Pembayaran denda'),
  'pemasukan_lain': (filter: 'Lainnya', label: 'Pemasukan lain'),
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
    this.keyboardTerbuka = false,
  });
  final AppDatabase store;
  final List<Baris> buku;
  final String bagianAwal;
  final bool keyboardTerbuka;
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
    final bukuForm = bagian == 'pinjaman' ? widget.buku.first : buku;
    final grup = switch (bagian) {
      'pemasukan_lain' => 'masuk',
      'pengeluaran' || 'pinjaman' => 'keluar',
      'piutang' => 'belum',
      _ => 'lain',
    };
    Widget tombolGrup(String id, String label, String awal) => Expanded(
      child: Semantics(
        selected: grup == id,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            backgroundColor: grup == id
                ? Theme.of(context).colorScheme.secondaryContainer
                : null,
          ),
          onPressed: () => setState(() => bagian = awal),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, textAlign: TextAlign.center),
          ),
        ),
      ),
    );
    final bisaTambah =
        bukuForm.s('tanggal_tutup').isEmpty &&
        !widget.keyboardTerbuka &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        [
          'pengeluaran',
          'pemasukan_lain',
          'pemindahan_dana',
          'pinjaman',
        ].contains(bagian);
    return Scaffold(
      floatingActionButton: bisaTambah
          ? FloatingActionButton(
              tooltip: bagian == 'pinjaman'
                  ? 'Tambah pinjaman'
                  : 'Tambah ${_bagian[bagian]!.toLowerCase()}',
              child: const Icon(Icons.add_rounded),
              onPressed: () => bukaHalaman(
                context,
                bagian == 'pinjaman'
                    ? FormPinjaman(store: db, buku: bukuForm)
                    : FormKas(store: db, buku: bukuForm, tabel: bagian),
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              children: [
                Row(
                  children: [
                    tombolGrup('masuk', 'Uang masuk', 'pemasukan_lain'),
                    const SizedBox(width: 8),
                    tombolGrup('keluar', 'Uang keluar', 'pengeluaran'),
                  ],
                ),
                Row(
                  children: [
                    tombolGrup('belum', 'Uang belum masuk', 'piutang'),
                    PopupMenuButton<String>(
                      tooltip: 'Menu Kas lainnya',
                      onSelected: (v) => setState(() => bagian = v),
                      itemBuilder: (context) => [
                        for (final e in _menuLain.entries)
                          PopupMenuItem(value: e.key, child: Text(e.value)),
                      ],
                    ),
                  ],
                ),
                if (grup == 'keluar')
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final id in ['pengeluaran', 'pinjaman'])
                        ChoiceChip(
                          label: Text(_bagian[id]!),
                          showCheckmark: false,
                          selected: bagian == id,
                          onSelected: (_) => setState(() => bagian = id),
                        ),
                    ],
                  ),
                if (grup == 'lain') Text(_menuLain[bagian]!),
              ],
            ),
          ),
          Expanded(
            child: switch (bagian) {
              'denda' => DaftarDenda(store: db),
              'piutang' => _DaftarKategoriPiutang(store: db),
              'pinjaman' => DaftarPinjaman(store: db),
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
          if (bisaTambah) ruangTombolTambah,
        ],
      ),
    );
  }
}

class _DaftarKategoriPiutang extends StatelessWidget {
  const _DaftarKategoriPiutang({required this.store});

  final AppDatabase store;

  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: store.piutang,
    builder: (context, data) => ListView(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      children: [
        for (final e in _kategoriBelumMasuk.entries)
          KartuBaris(
            warnaPenuh: true,
            aksen: warnaPiutang(e.key),
            title: Text(e.value),
            trailing: nilaiDenganPanah(
              formatRupiah(
                jumlah(
                  data
                      .where((r) => r.s('jenis') == e.key)
                      .map((r) => r.n('sisa')),
                ),
              ),
            ),
            onTap: () => bukaHalaman(
              context,
              Scaffold(
                appBar: AppBar(title: Text(e.value)),
                body: DaftarPiutang(store: store, jenis: e.key),
              ),
            ),
          ),
      ],
    ),
  );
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
                warnaPenuh: true,
                aksen: WarnaKartu.piutang,
                title: const Text('Total belum masuk kas'),
                trailing: Text(
                  formatRupiah(jumlah(data.map((r) => r.n('sisa')))),
                ),
              ),
              for (final r in data)
                KartuBaris(
                  warnaPenuh: true,
                  aksen: warnaPiutang(r.s('jenis')),
                  title: Text(r.s('pihak')),
                  subtitle: KeteranganBaris([
                    if (r.s('jenis') == 'pinjaman')
                      'Pinjaman · ${tanggalTeks(r.s('tanggal'))}'
                    else
                      "${r.s('jenis') == 'upah' ? 'Upah' : 'Denda'}: ${r.s('nama')}",
                    if (r.s('jenis') == 'denda') ...[
                      pemberiDenda(r),
                      _hariDenda(r),
                      sebabDenda(r),
                      caraHitungDenda(r),
                    ],
                    ..._rincianSisa(
                      r,
                      r.s('jenis'),
                      dibayar: r.s('jenis') == 'pinjaman'
                          ? r.n('nominal') - r.n('sisa')
                          : r.n('dibayar'),
                    ),
                  ]),
                  onTap: () => bukaHalaman(
                    context,
                    r.s('jenis') == 'pinjaman'
                        ? DetailPinjaman(store: store, id: r.n('sumber_id'))
                        : DetailPiutang(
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

List<String> _rincianSisa(Baris r, String jenis, {required int dibayar}) {
  final label = switch (jenis) {
    'upah' => 'Total upah',
    'denda' => 'Total denda',
    _ => 'Total pinjaman',
  };
  final nominal = r.n('nominal');
  final dihapus = r.n('dihapus');
  final sisa = nominal - dibayar - dihapus;
  return [
    '$label: ${formatRupiah(nominal)}',
    'Sudah dibayar: ${formatRupiah(dibayar)}',
    if (dihapus > 0) 'Dihapus dari tagihan: ${formatRupiah(dihapus)}',
    'Sisa: ${formatRupiah(sisa)}',
  ];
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
        child: BagianForm('Filter denda', [
          pilih('Status denda', filter, const {
            '': 'Semua',
            'Belum dibayar': 'Belum dibayar',
            'Sebagian': 'Sebagian',
            'Lunas': 'Lunas',
            'Diselesaikan': 'Diselesaikan',
            'Dibatalkan': 'Dibatalkan',
          }, (v) => setState(() => filter = v ?? '')),
        ]),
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
                  warnaPenuh: true,
                  aksen: WarnaKartu.denda,
                  title: Text(r.s('anggota')),
                  subtitle: KeteranganBaris([
                    r.s('pekerjaan'),
                    pemberiDenda(r),
                    _hariDenda(r),
                    sebabDenda(r),
                    caraHitungDenda(r),
                    status(r),
                    if (r.s('status') != 'batal')
                      ..._rincianSisa(r, 'denda', dibayar: r.n('dibayar')),
                  ]),
                  trailing: r.s('status') == 'batal'
                      ? Text(formatRupiah(r.n('nominal')))
                      : null,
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
            warnaPenuh: true,
            aksen: upah ? WarnaKartu.upah : WarnaKartu.denda,
            title: Text(formatRupiah(r.n('nominal'))),
            subtitle: KeteranganBaris([
              tanggalTeks(r.s('tanggal')),
              if (r.s('alasan').isNotEmpty) r.s('alasan'),
              if (batal) 'Dibatalkan: ${r.s('alasan_batal')}',
            ]),
            onTap: t == tabel
                ? () => bukaHalaman(
                    context,
                    DetailArus(store: store, tabel: t, id: r.n('id')),
                  )
                : null,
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
              KartuBaris(
                warnaPenuh: true,
                aksen: upah ? WarnaKartu.upah : WarnaKartu.denda,
                title: const Text('Sisa piutang'),
                subtitle: Text(
                  p.s('status') == 'batal'
                      ? 'Dibatalkan'
                      : statusBayar(p.n('nominal'), diterima, dihapus),
                ),
                trailing: Text(formatRupiah(sisa)),
              ),
              BagianForm(p.s('nama'), [
                if (pihak.isNotEmpty)
                  _NilaiDetail(upah ? 'Pemberi kerja' : 'Anggota', pihak),
                if (!upah)
                  KeteranganBaris([
                    pemberiDenda(p),
                    _hariDenda(p),
                    sebabDenda(p),
                    caraHitungDenda(p),
                  ]),
                _NilaiDetail('Total', formatRupiah(p.n('nominal'))),
                _NilaiDetail('Diterima', formatRupiah(diterima)),
                if (dihapus > 0)
                  _NilaiDetail('Dihapuskan', formatRupiah(dihapus)),
                if (p.s('status') == 'batal')
                  _NilaiDetail('Alasan pembatalan', p.s('alasan_batal')),
              ]),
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
    isi: (context) => BagianForm('Rincian pembayaran', [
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
    ]),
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
  String _jenis = '';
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
    final pemasukan = t == 'pemasukan_lain';
    const periodePenerimaan = '''x.periode_id=? OR
      (x.periode_id IS NULL AND ?=(SELECT MAX(id) FROM periode_buku))''';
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
              : '''
          SELECT x.id,x.tanggal,x.created_at,x.status,x.nominal,x.nama,x.jenis keterangan,x.periode_id,
            'pemasukan_lain' tabel
          FROM pemasukan_lain x WHERE x.periode_id=?
          UNION ALL
          SELECT x.id,x.tanggal,x.created_at,x.status,x.nominal,p.nama,p.pemberi,x.periode_id,
            'penerimaan_upah'
          FROM penerimaan_upah x JOIN pekerjaan p ON p.id=x.sumber_id WHERE $periodePenerimaan
          UNION ALL
          SELECT x.id,x.tanggal,x.created_at,x.status,x.nominal,a.nama,$namaPekerjaanDenda,x.periode_id,
            'pembayaran_denda'
          FROM pembayaran_denda x JOIN denda d ON d.id=x.sumber_id
          JOIN anggota a ON a.id=d.anggota_id WHERE $periodePenerimaan
          ORDER BY tanggal DESC,created_at DESC,id DESC,tabel
          ''',
          [
            id,
            if (pemasukan) ...[id, id, id, id],
          ],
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
                  (_jenis.isEmpty || _jenis == r.s('tabel')) &&
                  (_dana == null || _dana == r.n('dana_id')) &&
                  (_kategori == null || _kategori == r.n('kategori_id')) &&
                  (_mulai == null || r.s('tanggal').compareTo(_mulai!) >= 0) &&
                  (_akhir == null || r.s('tanggal').compareTo(_akhir!) <= 0),
            )
            .toList();
        final pilihBuku = pilih(
          'Periode buku',
          id,
          {for (final b in widget.buku) b.n('id'): b.s('nama')},
          (v) {
            _mulai = null;
            _akhir = null;
            widget.pilihPeriode(v);
          },
        );
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          children: [
            if (pemasukan)
              Padding(padding: const EdgeInsets.only(top: 8), child: pilihBuku)
            else
              BagianForm('Buku transaksi', [pilihBuku]),
            if (pemasukan)
              Wrap(
                spacing: 4,
                children: [
                  for (final (nilai, label) in [
                    ('', 'Semua'),
                    for (final e in _jenisPemasukan.entries)
                      (e.key, e.value.filter),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      labelStyle: Theme.of(context).textTheme.labelMedium,
                      showCheckmark: false,
                      selected: _jenis == nilai,
                      onSelected: (_) => setState(() => _jenis = nilai),
                    ),
                ],
              ),
            if (pengeluaran)
              Card(
                child: ExpansionTile(
                  shape: const Border(),
                  childrenPadding: const EdgeInsets.symmetric(horizontal: 12),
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
              ),
            if (hasil.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Belum ada transaksi yang sesuai.'),
              ),
            for (final r in hasil)
              KartuBaris(
                warnaPenuh: true,
                aksen: warnaArus(pemasukan ? r.s('tabel') : t),
                title: Text(
                  pindah
                      ? '${r.s('dari_nama')} → ${r.s('ke_nama')}'
                      : r.s('nama'),
                ),
                subtitle: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (pemasukan)
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _ChipPemasukan(r.s('tabel')),
                          if (r['periode_id'] == null)
                            const TandaStatus('Di antara buku'),
                        ],
                      ),
                    KeteranganBaris([
                      if (r.s('keterangan').isNotEmpty) r.s('keterangan'),
                      tanggalTeks(r.s('tanggal')),
                      if (pengeluaran) r.s('kategori'),
                      if (r.s('status') == 'batal') 'Dibatalkan',
                    ]),
                  ],
                ),
                trailing: Text(formatRupiah(r.n('nominal'))),
                onTap: () => bukaHalaman(
                  context,
                  DetailArus(
                    store: widget.store,
                    tabel: pemasukan ? r.s('tabel') : t,
                    id: r.n('id'),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ChipPemasukan extends StatelessWidget {
  const _ChipPemasukan(this.tabel);
  final String tabel;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final warna = warnaArus(tabel).warna;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: warna,
        border: Border.all(color: Colors.white),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        _jenisPemasukan[tabel]!.label,
        style: tema.textTheme.labelSmall?.copyWith(color: Colors.white),
      ),
    );
  }
}

class DetailArus extends StatelessWidget {
  const DetailArus({
    super.key,
    required this.store,
    required this.tabel,
    required this.id,
  });
  final AppDatabase store;
  final String tabel;
  final int id;

  String get _judul => switch (tabel) {
    'penerimaan_upah' => 'Penerimaan upah',
    'pembayaran_denda' => 'Pembayaran denda',
    'saldo_awal' => 'Saldo lama',
    'pengembalian_pinjaman' => 'Pengembalian pinjaman',
    _ => _bagian[tabel]!,
  };

  Future<Baris> _muat() async => (await store.baca(
    switch (tabel) {
      'pengeluaran' =>
        '''
      SELECT x.*,k.nama kategori,d.nama dana,g.nama kegiatan
      FROM pengeluaran x JOIN kategori_pengeluaran k ON k.id=x.kategori_id
      JOIN persentase_periode d ON d.dana_id=x.dana_id AND d.periode_id=x.periode_id
      LEFT JOIN kegiatan g ON g.id=x.kegiatan_id WHERE x.id=?
    ''',
      'pemindahan_dana' =>
        '''
      SELECT x.*,f.nama dari_nama,k.nama ke_nama FROM pemindahan_dana x
      JOIN persentase_periode f ON f.dana_id=x.dari AND f.periode_id=x.periode_id
      JOIN persentase_periode k ON k.dana_id=x.ke AND k.periode_id=x.periode_id
      WHERE x.id=?
    ''',
      'penerimaan_upah' =>
        '''
      SELECT x.*,p.pemberi,p.nama pekerjaan FROM penerimaan_upah x
      JOIN pekerjaan p ON p.id=x.sumber_id WHERE x.id=?
    ''',
      'pembayaran_denda' =>
        '''
      SELECT x.*,a.nama anggota,$namaPekerjaanDenda pekerjaan
      FROM pembayaran_denda x JOIN denda d ON d.id=x.sumber_id
      JOIN anggota a ON a.id=d.anggota_id WHERE x.id=?
    ''',
      'pemasukan_lain' => 'SELECT * FROM pemasukan_lain WHERE id=?',
      'saldo_awal' => 'SELECT * FROM saldo_awal WHERE id=?',
      'pengembalian_pinjaman' =>
        '''
        SELECT x.*,p.nama,d.nama dana FROM pengembalian_pinjaman x
        JOIN pinjaman p ON p.id=x.pinjaman_id
        JOIN persentase_periode d ON d.periode_id=COALESCE(x.periode_id,(SELECT MAX(id) FROM periode_buku)) AND d.dana_id=p.dana_id
        WHERE x.id=?
        ''',
      _ => throw ArgumentError.value(tabel),
    },
    [id],
  )).single;

  Future<List<Baris>> _riwayatSaldo(int periode) => store.baca(
    '''
    SELECT s.id,s.status,s.nominal,s.alasan_batal,s.dibatalkan_at,
      p.nama dana,d.nominal bagian
    FROM saldo_awal s JOIN rincian_saldo_awal d ON d.saldo_awal_id=s.id
    JOIN persentase_periode p ON p.periode_id=d.periode_id AND p.dana_id=d.dana_id
    WHERE s.periode_id=? ORDER BY s.id DESC,p.dana_id
  ''',
    [periode],
  );

  @override
  Widget build(BuildContext context) => tabel == 'pinjaman'
      ? DetailPinjaman(store: store, id: id)
      : _bangunRincian(context);

  Widget _bangunRincian(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_judul)),
    body: DataView(
      store: store,
      muat: () async {
        final r = await _muat();
        return (
          r,
          await store.bukuAktif(),
          tabel == 'saldo_awal'
              ? await _riwayatSaldo(r.n('periode_id'))
              : const <Baris>[],
        );
      },
      builder: (context, data) {
        final (r, buku, saldo) = data;
        final batal = r.s('status') == 'batal';
        final bisaBatal =
            !batal &&
            tabel != 'saldo_awal' &&
            (r['periode_id'] == null || r.n('periode_id') == buku?.n('id'));
        final nama = switch (tabel) {
          'penerimaan_upah' || 'pembayaran_denda' => r.s('pekerjaan'),
          'pemindahan_dana' => '${r.s('dari_nama')} → ${r.s('ke_nama')}',
          'saldo_awal' => 'Kas dari luar aplikasi',
          _ => r.s('nama'),
        };
        final sebelumnya = <int, List<Baris>>{};
        for (final s in saldo.where(
          (s) => s.n('id') < id && s.s('status') == 'batal',
        )) {
          sebelumnya.putIfAbsent(s.n('id'), () => []).add(s);
        }
        final warna = Theme.of(context).colorScheme;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            KartuBaris(
              warnaPenuh: true,
              aksen: warnaArus(tabel),
              title: Text(nama),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  formatRupiah(r.n('nominal')),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
            ),
            BagianForm('Rincian transaksi', [
              _NilaiDetail('Tanggal', tanggalTeks(r.s('tanggal'))),
              for (final (label, nilai) in [
                ('Jenis', r.s('jenis')),
                ('Kategori', r.s('kategori')),
                ('Dana', r.s('dana')),
                ('Dari dana', r.s('dari_nama')),
                ('Ke dana', r.s('ke_nama')),
                ('Kegiatan', r.s('kegiatan')),
                ('Pekerjaan', r.s('pekerjaan')),
                ('Pemberi kerja', r.s('pemberi')),
                ('Anggota', r.s('anggota')),
                ('Catatan', r.s('catatan')),
                ('Alasan', r.s('alasan')),
              ])
                if (nilai.isNotEmpty) _NilaiDetail(label, nilai),
              _NilaiDetail(
                'Status',
                batal ? 'Dibatalkan' : 'Aktif',
                warna: batal ? warna.error : null,
              ),
              if (batal) _NilaiDetail('Alasan pembatalan', r.s('alasan_batal')),
              if (r['foto'] case final Uint8List foto) ...[
                const Divider(),
                const Text('Bukti'),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    foto,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        const Text('Foto bukti tidak dapat dibuka.'),
                  ),
                ),
              ],
            ]),
            if (tabel == 'saldo_awal')
              BagianForm('Saldo lama per dana', [
                for (final s in saldo.where((s) => s.n('id') == id))
                  _NilaiDetail(s.s('dana'), formatRupiah(s.n('bagian'))),
              ]),
            if (sebelumnya.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Riwayat koreksi saldo lama',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final bagian in sebelumnya.values)
                BagianForm(
                  'Sebelumnya · ${formatRupiah(bagian.first.n('nominal'))}',
                  [
                    _NilaiDetail(
                      'Waktu koreksi',
                      waktuTeks(bagian.first.s('dibatalkan_at')),
                    ),
                    _NilaiDetail('Alasan', bagian.first.s('alasan_batal')),
                    for (final s in bagian)
                      _NilaiDetail(s.s('dana'), formatRupiah(s.n('bagian'))),
                  ],
                ),
            ],
            if (tabel == 'penerimaan_upah' || tabel == 'pembayaran_denda')
              OutlinedButton(
                onPressed: () => bukaHalaman(
                  context,
                  DetailPiutang(
                    store: store,
                    jenis: tabel == 'penerimaan_upah' ? 'upah' : 'denda',
                    id: r.n('sumber_id'),
                  ),
                ),
                child: const Text('Lihat piutang terkait'),
              ),
            if (tabel == 'pengembalian_pinjaman')
              OutlinedButton(
                onPressed: () => bukaHalaman(
                  context,
                  DetailPinjaman(store: store, id: r.n('pinjaman_id')),
                ),
                child: const Text('Lihat pinjaman terkait'),
              ),
            if (bisaBatal) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: warna.error,
                  side: BorderSide(color: warna.error),
                ),
                onPressed: () => batalkan(context, store, tabel, id),
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Batalkan transaksi'),
              ),
            ],
          ],
        );
      },
    ),
  );
}

class _NilaiDetail extends StatelessWidget {
  const _NilaiDetail(this.label, this.nilai, {this.warna});
  final String label, nilai;
  final Color? warna;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: tema.textTheme.bodyMedium?.copyWith(
                color: tema.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Text(
              nilai,
              style: tema.textTheme.bodyMedium?.copyWith(
                color: warna,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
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
                  warnaPenuh: true,
                  aksen: WarnaKartu.pengeluaran,
                  ikon: Icons.event_note_rounded,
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
