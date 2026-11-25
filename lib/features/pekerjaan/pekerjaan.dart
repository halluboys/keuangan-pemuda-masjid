import 'package:flutter/material.dart';

import '../../core/database/app_database.dart';
import '../../core/keuangan/hitung.dart';
import '../../core/utils/currency.dart';
import '../../core/utils/whole_amount_input_formatter.dart';
import '../anggota/anggota.dart';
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
              child: const Icon(Icons.add),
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
                      leading: const Icon(Icons.engineering_outlined),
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
      await store.baca('SELECT DISTINCT jenis FROM pekerjaan ORDER BY jenis'),
    ),
    builder: (context, data) => _IsiPekerjaan(
      store: store,
      buku: buku,
      awal: awal,
      anggota: data.$1,
      pesertaAwal: data.$2,
      jenisLama: data.$3,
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
    required this.jenisLama,
  });
  final AppDatabase store;
  final Baris buku;
  final Baris? awal;
  final List<Baris> anggota;
  final List<Baris> pesertaAwal;
  final List<Baris> jenisLama;
  @override
  State<_IsiPekerjaan> createState() => _IsiPekerjaanState();
}

class _IsiPekerjaanState extends State<_IsiPekerjaan> {
  late final nilai = <String, Object?>{
    'nama': '',
    'jenis': '',
    'pemberi': '',
    'tanggal': widget.store.hariIni,
    'nominal': 0,
    'catatan': '',
    ...?widget.awal,
  };
  late final peserta = {
    for (final p in widget.pesertaAwal)
      p.n('anggota_id'): Kehadiran.values.byName(p.s('hadir')),
  };
  String cari = '';
  String alasan = '';
  int versiJenis = 0;

  Future<bool> _simpan(BuildContext context, bool finalkan) async {
    if (finalkan && !peserta.containsValue(Kehadiran.hadir)) {
      throw StateError(
        'Tidak ada yang hadir. Periksa kehadiran atau simpan pekerjaan sebagai draf.',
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
      peserta,
      id: widget.awal?['id'] as int?,
      finalkan: finalkan,
      alasan: alasan,
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final hadir = peserta.values.where((p) => p == Kehadiran.hadir).length;
    final absen = peserta.values.where((p) => p == Kehadiran.tidakHadir).length;
    final izin = peserta.values.where((p) => p == Kehadiran.izin).length;
    final dasar = hadir > 0 && nilai.n('nominal') > 0
        ? dasarDenda(nilai.n('nominal'), hadir)
        : 0;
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
            'Jenis pekerjaan',
            nilai.s('jenis'),
            (v) => nilai['jenis'] = v,
            wajib: true,
            key: ValueKey(versiJenis),
          ),
          if (widget.jenisLama.isNotEmpty)
            Wrap(
              spacing: 6,
              children: [
                for (final j in widget.jenisLama.take(8))
                  ActionChip(
                    label: Text(j.s('jenis')),
                    onPressed: () => setState(() {
                      nilai['jenis'] = j.s('jenis');
                      versiJenis++;
                    }),
                  ),
              ],
            ),
          kolom(
            'Pemberi kerja',
            nilai.s('pemberi'),
            (v) => nilai['pemberi'] = v,
          ),
          pilihTanggal(
            context,
            'Tanggal pekerjaan',
            nilai.s('tanggal'),
            (v) => setState(() => nilai['tanggal'] = v),
            min: widget.buku.s('tanggal_buka'),
            max: widget.store.hariIni,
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
          Text(
            'Peserta yang menyanggupi',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            '${peserta.length} peserta • $hadir hadir • $absen tidak hadir • $izin izin/sakit',
          ),
          Text(
            'Dasar denda: ${formatRupiah(dasar)} per orang. Total denda: ${formatRupiah(dasar * absen)}.',
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.select_all),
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
                  pilih(
                    'Kehadiran ${a.s('nama')}',
                    peserta[a.n('id')],
                    labelKehadiran,
                    (v) => setState(
                      () => peserta[a.n('id')] = v ?? Kehadiran.hadir,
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
        """SELECT a.nama,s.hadir,d.id denda_id,d.nominal FROM peserta_pekerjaan s
        JOIN anggota a ON a.id=s.anggota_id LEFT JOIN denda d ON d.pekerjaan_id=s.pekerjaan_id
          AND d.anggota_id=s.anggota_id AND d.status='aktif'
        WHERE s.pekerjaan_id=? ORDER BY a.nama""",
        [id],
      ),
      (await store.baca('SELECT * FROM periode_buku WHERE id=?', [
        buku.n('id'),
      ])).single,
    ),
    builder: (context, data) {
      final (p, peserta, b) = data;
      final dapatUbah =
          b.s('tanggal_tutup').isEmpty && p.s('status') != 'batal';
      final hadir = peserta
          .where((r) => r.s('hadir') == Kehadiran.hadir.name)
          .length;
      final absen = peserta
          .where((r) => r.s('hadir') == Kehadiran.tidakHadir.name)
          .length;
      final dasar = hadir == 0 ? 0 : dasarDenda(p.n('nominal'), hadir);
      return Scaffold(
        appBar: AppBar(
          title: Text(p.s('nama')),
          actions: [
            if (dapatUbah)
              IconButton(
                tooltip: 'Edit pekerjaan',
                icon: const Icon(Icons.edit_outlined),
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
              '${statusPekerjaan(p.s('status'))} • ${p.s('jenis')} • ${tanggalTeks(p.s('tanggal'))}',
            ),
            Text(
              'Pemberi kerja: ${p.s('pemberi').isEmpty ? '—' : p.s('pemberi')}',
            ),
            Text('Upah untuk organisasi: ${formatRupiah(p.n('nominal'))}'),
            if (p.s('catatan').isNotEmpty) Text(p.s('catatan')),
            Text(
              '$hadir hadir • $absen tidak hadir • ${peserta.length - hadir - absen} izin/sakit',
            ),
            Text(
              'Dasar denda ${formatRupiah(dasar)} • Total ${formatRupiah(jumlah(peserta.map((e) => e.n('nominal'))))}',
            ),
            if (p.s('status') == 'final') ...[
              FilledButton.tonalIcon(
                icon: const Icon(Icons.payments_outlined),
                label: const Text('Penerimaan upah'),
                onPressed: () => bukaHalaman(
                  context,
                  DetailPiutang(store: store, jenis: 'upah', id: id),
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.picture_as_pdf),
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
            for (final a in peserta)
              ListTile(
                title: Text(a.s('nama')),
                subtitle: Text(teksKehadiran(a.s('hadir'))),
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
