import 'package:flutter/material.dart';

import '../../core/database/app_database.dart';
import '../../core/keuangan/hitung.dart';
import '../../core/utils/currency.dart';
import '../../core/utils/whole_amount_input_formatter.dart';
import '../kas/kas.dart';
import '../komponen.dart';
import '../laporan/laporan.dart';

class DaftarPekerjaan extends StatefulWidget {
  const DaftarPekerjaan({super.key, required this.store, required this.buku});
  final AppDatabase store;
  final List<Baris> buku;
  @override
  State<DaftarPekerjaan> createState() => _DaftarPekerjaanState();
}

class _DaftarPekerjaanState extends State<DaftarPekerjaan> {
  int? periode;
  @override
  Widget build(BuildContext context) {
    final id = periode ?? widget.buku.first.n('id');
    final b = widget.buku.firstWhere(
      (b) => b.n('id') == id,
      orElse: () => widget.buku.first,
    );
    return Scaffold(
      floatingActionButton: b.s('tanggal_tutup').isEmpty
          ? FloatingActionButton(
              tooltip: 'Tambah pekerjaan',
              child: const Icon(Icons.add_rounded),
              onPressed: () => bukaHalaman(
                context,
                FormPekerjaan(store: widget.store, buku: b),
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: pilih('Periode buku', id, {
              for (final b in widget.buku) b.n('id'): b.s('nama'),
            }, (v) => setState(() => periode = v)),
          ),
          Expanded(
            child: DataView(
              store: widget.store,
              muat: () => widget.store.baca(
                """SELECT p.*,
            COALESCE((SELECT SUM(nominal) FROM penerimaan_upah WHERE sumber_id=p.id AND status='aktif'),0) diterima,
            COALESCE((SELECT SUM(nominal) FROM penghapusan_piutang WHERE sumber_id=p.id AND jenis='upah' AND status='aktif'),0) dihapus
            FROM pekerjaan p WHERE periode_id=? ORDER BY tanggal DESC,id DESC""",
                [b.n('id')],
              ),
              builder: (context, hasil) {
                if (hasil.isEmpty) {
                  return daftarKosong('Belum ada pekerjaan dalam periode ini.');
                }
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 80),
                  itemCount: hasil.length,
                  itemBuilder: (context, i) {
                    final p = hasil[i];
                    return ListTile(
                      title: Text(p.s('nama')),
                      leading: const Icon(Icons.engineering_rounded),
                      subtitle: Text(
                        '${tanggalTeks(p.s('tanggal'))} • ${statusPekerjaan(p.s('status'))}${p.s('status') == 'final' ? ' • ${statusBayar(p.n('nominal'), p.n('diterima'), p.n('dihapus'))}' : ''}',
                      ),
                      trailing: Text(formatRupiah(p.n('nominal'))),
                      onTap: () => bukaHalaman(
                        context,
                        DetailPekerjaan(
                          store: widget.store,
                          buku: b,
                          id: p.n('id'),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String statusPekerjaan(String s) => switch (s) {
  'draf' => 'Draf',
  'batal' => 'Dibatalkan',
  _ => 'Final',
};

class FormPekerjaan extends StatelessWidget {
  const FormPekerjaan({
    super.key,
    required this.store,
    required this.buku,
    this.awal,
  });
  final AppDatabase store;
  final Baris buku;
  final Baris? awal;
  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: () async => (
      await store.baca(
        'SELECT * FROM anggota WHERE aktif=1 OR id IN (SELECT anggota_id FROM peserta_pekerjaan WHERE pekerjaan_id=?) ORDER BY nama COLLATE NOCASE',
        [awal?.n('id') ?? 0],
      ),
      await store.baca('SELECT * FROM peserta_pekerjaan WHERE pekerjaan_id=?', [
        awal?.n('id') ?? 0,
      ]),
      await store.baca(
        'SELECT tanggal FROM hari_pekerjaan WHERE pekerjaan_id=? ORDER BY tanggal',
        [awal?.n('id') ?? 0],
      ),
    ),
    builder: (context, data) => _IsiPekerjaan(
      store: store,
      buku: buku,
      awal: awal,
      anggota: data.$1,
      pesertaAwal: data.$2,
      tanggalAwal: data.$3,
    ),
  );
}

class _IsiPekerjaan extends StatefulWidget {
  const _IsiPekerjaan({
    required this.store,
    required this.buku,
    this.awal,
    required this.anggota,
    required this.pesertaAwal,
    required this.tanggalAwal,
  });
  final AppDatabase store;
  final Baris buku;
  final Baris? awal;
  final List<Baris> anggota;
  final List<Baris> pesertaAwal;
  final List<Baris> tanggalAwal;
  @override
  State<_IsiPekerjaan> createState() => _IsiPekerjaanState();
}

class _HariKerja {
  _HariKerja(this.tanggal, this.peserta);
  String tanggal;
  final Map<int, Kehadiran> peserta;
}

class _IsiPekerjaanState extends State<_IsiPekerjaan> {
  late final nilai = <String, Object?>{
    'nama': '',
    'pemberi': '',
    'nominal': 0,
    'catatan': '',
    ...?widget.awal,
  };
  late final hariKerja = [
    if (widget.tanggalAwal.isEmpty) _HariKerja(widget.store.hariIni, {}),
    for (final d in widget.tanggalAwal)
      _HariKerja(d.s('tanggal'), {
        for (final p in widget.pesertaAwal)
          if (p.s('tanggal') == d.s('tanggal'))
            p.n('anggota_id'): Kehadiran.values.byName(p.s('hadir')),
      }),
  ];
  int hariAktif = 0;
  Map<int, Kehadiran> get peserta => hariKerja[hariAktif].peserta;
  List<int> get jumlahHadir => [
    for (final h in hariKerja)
      h.peserta.values.where((s) => s == Kehadiran.hadir).length,
  ];
  String cari = '';
  String alasan = '';

  void _ubahTanggal(_HariKerja hari, String tanggal) {
    if (hariKerja.any((h) => h != hari && h.tanggal == tanggal)) {
      kabar(context, 'Tanggal sudah digunakan oleh hari kerja lain.');
      return;
    }
    setState(() => hari.tanggal = tanggal);
  }

  DateTime? get _tanggalKosong {
    final awal = DateTime.parse(widget.buku.s('tanggal_buka'));
    var hari = DateTime.parse(widget.store.hariIni);
    while (!hari.isBefore(awal)) {
      if (!hariKerja.any((h) => h.tanggal == tanggalIso(hari))) return hari;
      hari = DateTime(hari.year, hari.month, hari.day - 1);
    }
    return null;
  }

  Future<void> _tambahHari() async {
    final kosong = _tanggalKosong;
    if (kosong == null) return;
    final baru = await showDatePicker(
      context: context,
      initialDate: kosong,
      firstDate: DateTime.parse(widget.buku.s('tanggal_buka')),
      lastDate: DateTime.parse(widget.store.hariIni),
      selectableDayPredicate: (d) =>
          !hariKerja.any((h) => h.tanggal == tanggalIso(d)),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (baru == null || !mounted) return;
    setState(() {
      hariKerja.add(_HariKerja(tanggalIso(baru), {}));
      hariAktif = hariKerja.length - 1;
    });
  }

  Future<bool> _simpan(BuildContext context, bool finalkan) async {
    if (finalkan && jumlahHadir.contains(0)) {
      throw StateError(
        'Setiap hari kerja harus memiliki anggota yang hadir. Periksa kehadiran atau simpan sebagai draf.',
      );
    }
    if (!await cekNominal(context, nilai.n('nominal')) || !context.mounted) {
      return false;
    }
    if (finalkan &&
        !await konfirmasi(
          context,
          'Finalkan pekerjaan',
          'Seluruh upah dicatat sebagai pemasukan organisasi. Denda dibuat otomatis untuk anggota yang tidak hadir.',
          tombol: 'Finalkan',
        )) {
      return false;
    }
    await widget.store.simpanPekerjaan(
      nilai,
      {for (final h in hariKerja) h.tanggal: h.peserta},
      id: widget.awal?['id'] as int?,
      finalkan: finalkan,
      alasan: alasan,
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final semuaHadir = jumlahHadir;
    final hadir = semuaHadir[hariAktif];
    final absen = peserta.values.where((p) => p == Kehadiran.tidakHadir).length;
    final izin = peserta.length - hadir - absen;
    final dasar = !semuaHadir.contains(0) && nilai.n('nominal') > 0
        ? hitungDendaHarian(nilai.n('nominal'), semuaHadir)[hariAktif]
        : 0;
    final hari = hariKerja[hariAktif];
    final koreksi = widget.awal?.s('status') == 'final';
    return HalamanForm(
      judul: widget.awal == null
          ? 'Tambah pekerjaan'
          : (koreksi ? 'Koreksi pekerjaan' : 'Edit draf'),
      label: koreksi ? 'Simpan dan finalkan ulang' : 'Finalkan pekerjaan',
      simpan: (context) => _simpan(context, true),
      labelKedua: 'Simpan draf',
      aksiKedua: koreksi ? null : (context) => _simpan(context, false),
      isi: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          kolom(
            'Nama pekerjaan',
            nilai.s('nama'),
            (v) => nilai['nama'] = v,
            wajib: true,
          ),
          kolom(
            'Pemberi kerja',
            nilai.s('pemberi'),
            (v) => nilai['pemberi'] = v,
          ),
          kolom(
            'Total upah borongan',
            nilai.n('nominal') == 0
                ? ''
                : formatRupiahInput(nilai.n('nominal')),
            (v) => setState(
              () => nilai['nominal'] = parseWholeAmountInput(v) ?? 0,
            ),
            nominal: true,
          ),
          kolom(
            'Keterangan',
            nilai.s('catatan'),
            (v) => nilai['catatan'] = v,
            baris: 2,
          ),
          if (koreksi)
            kolom('Alasan koreksi', '', (v) => alasan = v, wajib: true),
          const Divider(),
          Text('Hari kerja', style: Theme.of(context).textTheme.titleMedium),
          Wrap(
            spacing: 8,
            children: [
              for (final (index, entri) in hariKerja.indexed)
                ChoiceChip(
                  label: Text(tanggalTeks(entri.tanggal)),
                  selected: index == hariAktif,
                  onSelected: (_) => setState(() => hariAktif = index),
                ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: pilihTanggal(
                  context,
                  'Tanggal kerja',
                  hari.tanggal,
                  (v) => _ubahTanggal(hari, v),
                  min: widget.buku.s('tanggal_buka'),
                  max: widget.store.hariIni,
                ),
              ),
              IconButton(
                tooltip: 'Hapus hari ini',
                onPressed: hariKerja.length == 1
                    ? null
                    : () => setState(() {
                        hariKerja.removeAt(hariAktif);
                        hariAktif = 0;
                      }),
                icon: const Icon(Icons.remove_circle_rounded),
              ),
            ],
          ),
          OutlinedButton.icon(
            onPressed: _tanggalKosong == null ? null : _tambahHari,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Tambah hari kerja'),
          ),
          Text(
            'Peserta pada hari ini',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            '${peserta.length} peserta • $hadir hadir • $absen alpa • $izin izin/sakit',
          ),
          Text(
            'Denda hari ini: ${formatRupiah(dasar)} per anggota alpa. Total: ${formatRupiah(dasar * absen)}.',
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.select_all_rounded),
            label: const Text('Pilih semua anggota aktif'),
            onPressed: () => setState(() {
              for (final a in widget.anggota.where((a) => a.n('aktif') == 1)) {
                peserta.putIfAbsent(a.n('id'), () => Kehadiran.hadir);
              }
            }),
          ),
          kolom(
            'Cari peserta',
            '',
            (v) => setState(() => cari = v),
            hint: 'Nama atau ID anggota',
          ),
          for (final a in widget.anggota.where(
            (a) => '${a.s('nama')} ${a.s('kode')}'.toLowerCase().contains(
              cari.toLowerCase(),
            ),
          ))
            Column(
              children: [
                CheckboxListTile(
                  key: ValueKey(a.n('id')),
                  contentPadding: EdgeInsets.zero,
                  title: Text(a.s('nama')),
                  subtitle: Text(a.s('kode')),
                  value: peserta.containsKey(a.n('id')),
                  onChanged: (pilih) => setState(() {
                    if (pilih == true) {
                      peserta[a.n('id')] = Kehadiran.hadir;
                    } else {
                      peserta.remove(a.n('id'));
                    }
                  }),
                ),
                if (peserta.containsKey(a.n('id')))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      children: [
                        for (final status in Kehadiran.values)
                          LencanaKehadiran(
                            status,
                            dipilih: peserta[a.n('id')] == status,
                            onSelected: (_) =>
                                setState(() => peserta[a.n('id')] = status),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class DetailPekerjaan extends StatelessWidget {
  const DetailPekerjaan({
    super.key,
    required this.store,
    required this.buku,
    required this.id,
  });
  final AppDatabase store;
  final Baris buku;
  final int id;
  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: () async => (
      (await store.baca('SELECT * FROM pekerjaan WHERE id=?', [id])).single,
      await store.baca(
        """SELECT a.nama,s.tanggal,s.hadir,d.id denda_id,d.nominal FROM peserta_pekerjaan s
        JOIN anggota a ON a.id=s.anggota_id LEFT JOIN denda d ON d.pekerjaan_id=s.pekerjaan_id
          AND d.tanggal=s.tanggal AND d.anggota_id=s.anggota_id AND d.status='aktif'
        WHERE s.pekerjaan_id=? ORDER BY s.tanggal,a.nama""",
        [id],
      ),
      (await store.baca('SELECT * FROM periode_buku WHERE id=?', [
        buku.n('id'),
      ])).single,
      await store.baca(
        'SELECT tanggal FROM hari_pekerjaan WHERE pekerjaan_id=? ORDER BY tanggal',
        [id],
      ),
    ),
    builder: (context, data) {
      final (p, peserta, b, hariKerja) = data;
      final dapatUbah =
          b.s('tanggal_tutup').isEmpty && p.s('status') != 'batal';
      return Scaffold(
        appBar: AppBar(
          title: Text(p.s('nama')),
          actions: [
            if (dapatUbah)
              IconButton(
                tooltip: 'Edit pekerjaan',
                icon: const Icon(Icons.edit_rounded),
                onPressed: () => bukaHalaman(
                  context,
                  FormPekerjaan(store: store, buku: b, awal: p),
                ),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '${statusPekerjaan(p.s('status'))} • ${tanggalTeks(p.s('tanggal'))}',
            ),
            Text(
              'Pemberi kerja: ${p.s('pemberi').isEmpty ? '—' : p.s('pemberi')}',
            ),
            Text('Upah untuk organisasi: ${formatRupiah(p.n('nominal'))}'),
            if (p.s('catatan').isNotEmpty) Text(p.s('catatan')),
            Text(
              '${hariKerja.length} hari kerja • Total denda ${formatRupiah(jumlah(peserta.map((e) => e.n('nominal'))))}',
            ),
            if (p.s('status') == 'final') ...[
              FilledButton.tonalIcon(
                icon: const Icon(Icons.payments_rounded),
                label: const Text('Penerimaan upah'),
                onPressed: () => bukaHalaman(
                  context,
                  DetailPiutang(store: store, jenis: 'upah', id: id),
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.picture_as_pdf_rounded),
                label: const Text('Buat laporan pekerjaan'),
                onPressed: () => bukaHalaman(
                  context,
                  Scaffold(
                    appBar: AppBar(title: const Text('Laporan pekerjaan')),
                    body: Laporan(
                      store: store,
                      buku: [b],
                      jenisAwal: JenisLaporan.pekerjaan,
                      pekerjaan: id,
                    ),
                  ),
                ),
              ),
            ],
            const Divider(),
            for (final hari in hariKerja) ...[
              Text(
                tanggalTeks(hari.s('tanggal')),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (p.s('status') == 'final')
                Builder(
                  builder: (context) {
                    final daftar = peserta.where(
                      (a) => a.s('tanggal') == hari.s('tanggal'),
                    );
                    final hadir = daftar
                        .where((a) => a.s('hadir') == Kehadiran.hadir.name)
                        .length;
                    final alpa = daftar
                        .where((a) => a.s('hadir') == Kehadiran.tidakHadir.name)
                        .toList();
                    return Text(
                      '$hadir hadir • ${alpa.length} alpa'
                      '${alpa.isEmpty ? '' : ' • ${formatRupiah(alpa.first.n('nominal'))} per anggota alpa'}',
                    );
                  },
                ),
              for (final a in peserta.where(
                (a) => a.s('tanggal') == hari.s('tanggal'),
              ))
                Card(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  child: ListTile(
                    title: Text(a.s('nama')),
                    subtitle: Align(
                      alignment: Alignment.centerLeft,
                      child: LencanaKehadiran(
                        Kehadiran.values.byName(a.s('hadir')),
                      ),
                    ),
                    trailing: a['denda_id'] == null
                        ? null
                        : Text(formatRupiah(a.n('nominal'))),
                    onTap: a['denda_id'] == null
                        ? null
                        : () => bukaHalaman(
                            context,
                            DetailPiutang(
                              store: store,
                              jenis: 'denda',
                              id: a.n('denda_id'),
                            ),
                          ),
                  ),
                ),
            ],
            if (dapatUbah)
              TextButton(
                onPressed: () => batalkan(context, store, 'pekerjaan', id),
                child: const Text('Batalkan pekerjaan'),
              ),
            if (p.s('status') == 'batal')
              Text('Alasan pembatalan: ${p.s('alasan_batal')}'),
          ],
        ),
      );
    },
  );
}
