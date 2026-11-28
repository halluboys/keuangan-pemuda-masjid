import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/database/app_database.dart';
import '../../core/keuangan/hitung.dart';
import '../../core/utils/currency.dart';
import '../../core/utils/rincian_denda.dart';
import '../komponen.dart';
import '../laporan/laporan.dart';

class DaftarAnggota extends StatefulWidget {
  const DaftarAnggota({
    super.key,
    required this.store,
    this.hanyaAktif = false,
    this.keyboardTerbuka = false,
  });
  final AppDatabase store;
  final bool hanyaAktif;
  final bool keyboardTerbuka;
  @override
  State<DaftarAnggota> createState() => _DaftarAnggotaState();
}

class _DaftarAnggotaState extends State<DaftarAnggota> {
  var _cari = '';
  var _filter = 'semua';

  bool _keyboardTerbuka(BuildContext context) =>
      widget.keyboardTerbuka || MediaQuery.viewInsetsOf(context).bottom > 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    floatingActionButton: !_keyboardTerbuka(context)
        ? FloatingActionButton(
            tooltip: 'Tambah anggota',
            onPressed: () =>
                bukaHalaman(context, FormAnggota(store: widget.store)),
            child: const Icon(Icons.person_add_rounded),
          )
        : null,
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: BagianForm('Daftar anggota', [
            kolom(
              'Cari anggota',
              '',
              (v) => setState(() => _cari = v),
              hint: 'Nama atau ID anggota',
            ),
            if (!widget.hanyaAktif && !_keyboardTerbuka(context))
              pilih('Status anggota', _filter, const {
                'semua': 'Semua',
                'aktif': 'Aktif',
                'nonaktif': 'Nonaktif',
              }, (v) => setState(() => _filter = v ?? 'semua')),
          ]),
        ),
        Expanded(
          child: DataView(
            store: widget.store,
            muat: () => widget.store.baca("""SELECT a.*, COALESCE((
          SELECT SUM(d.nominal - COALESCE((SELECT SUM(p.nominal) FROM pembayaran_denda p
            WHERE p.sumber_id=d.id AND p.status='aktif'),0) - COALESCE((SELECT SUM(h.nominal)
            FROM penghapusan_piutang h WHERE h.jenis='denda' AND h.sumber_id=d.id AND h.status='aktif'),0))
          FROM denda d WHERE d.anggota_id=a.id AND d.status='aktif'),0) sisa
          FROM anggota a ORDER BY a.nama COLLATE NOCASE"""),
            builder: (context, anggota) {
              final hasil = anggota
                  .where(
                    (a) =>
                        (!widget.hanyaAktif || a.n('aktif') == 1) &&
                        (_filter == 'semua' ||
                            (a.n('aktif') == 1) == (_filter == 'aktif')) &&
                        '${a.s('nama')} ${a.s('kode')}'.toLowerCase().contains(
                          _cari.trim().toLowerCase(),
                        ),
                  )
                  .toList();
              return hasil.isEmpty
                  ? daftarKosong('Tidak ada anggota yang sesuai.')
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                      itemCount: hasil.length,
                      itemBuilder: (context, i) {
                        final a = hasil[i];
                        return KartuBaris(
                          leading: const CircleAvatar(
                            child: Icon(Icons.person_rounded),
                          ),
                          title: Text(a.s('nama')),
                          subtitle: KeteranganBaris([
                            a.n('aktif') == 1 ? 'Aktif' : 'Nonaktif',
                          ]),
                          trailing: Text(
                            formatRupiah(a.n('sisa')),
                            semanticsLabel:
                                'Sisa denda ${formatRupiah(a.n('sisa'))}',
                          ),
                          onTap: () => bukaHalaman(
                            context,
                            ProfilAnggota(store: widget.store, id: a.n('id')),
                          ),
                        );
                      },
                    );
            },
          ),
        ),
        if (!_keyboardTerbuka(context)) ruangTombolTambah,
      ],
    ),
  );
}

class FormAnggota extends StatefulWidget {
  const FormAnggota({super.key, required this.store, this.awal});
  final AppDatabase store;
  final Baris? awal;
  @override
  State<FormAnggota> createState() => _FormAnggotaState();
}

class _FormAnggotaState extends State<FormAnggota> {
  late final nilai = <String, Object?>{
    'nama': '',
    'no_hp': '',
    'alamat': '',
    'catatan': '',
    'aktif': 1,
    'tanggal': widget.store.hariIni,
    ...?widget.awal,
  };

  @override
  Widget build(BuildContext context) => HalamanForm(
    judul: widget.awal == null ? 'Tambah anggota' : 'Edit anggota',
    isi: (context) => Column(
      children: [
        BagianForm('Identitas dan kontak', [
          kolom(
            'Nama lengkap',
            nilai.s('nama'),
            (v) => nilai['nama'] = v,
            wajib: true,
          ),
          kolom(
            'Nomor HP (opsional)',
            nilai.s('no_hp'),
            (v) => nilai['no_hp'] = v,
            tipe: TextInputType.phone,
          ),
          kolom(
            'Alamat (opsional)',
            nilai.s('alamat'),
            (v) => nilai['alamat'] = v,
            baris: 2,
          ),
        ]),
        BagianForm('Keanggotaan', [
          pilih(
            'Status keanggotaan',
            nilai.n('aktif'),
            const {1: 'Aktif', 0: 'Nonaktif'},
            (v) => setState(() => nilai['aktif'] = v ?? 1),
          ),
          pilihTanggal(
            context,
            'Tanggal bergabung',
            nilai.s('tanggal'),
            (v) => setState(() => nilai['tanggal'] = v),
            max: widget.store.hariIni,
          ),
          kolom(
            'Catatan',
            nilai.s('catatan'),
            (v) => nilai['catatan'] = v,
            baris: 3,
          ),
        ]),
      ],
    ),
    simpan: (_) async {
      await widget.store.simpanAnggota(nilai, widget.awal?['id'] as int?);
      return true;
    },
  );
}

class ProfilAnggota extends StatelessWidget {
  const ProfilAnggota({super.key, required this.store, required this.id});
  final AppDatabase store;
  final int id;

  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: () async => (
      (await store.baca('SELECT * FROM anggota WHERE id=?', [id])).single,
      await store.baca(
        """SELECT p.id,p.nama,s.tanggal,s.hadir,COALESCE(d.nominal,0) denda FROM peserta_pekerjaan s
        JOIN pekerjaan p ON p.id=s.pekerjaan_id LEFT JOIN denda d ON d.pekerjaan_id=p.id
          AND d.tanggal=s.tanggal AND d.anggota_id=s.anggota_id AND d.status='aktif'
        WHERE s.anggota_id=? AND p.status='final' ORDER BY s.tanggal DESC,p.id DESC""",
        [id],
      ),
      await store.baca(
        """SELECT d.*,$namaPekerjaanDenda nama,
        COALESCE((SELECT SUM(nominal) FROM pembayaran_denda WHERE sumber_id=d.id AND status='aktif'),0) dibayar,
        COALESCE((SELECT SUM(nominal) FROM penghapusan_piutang WHERE sumber_id=d.id AND jenis='denda' AND status='aktif'),0) dihapus
        FROM denda d WHERE d.anggota_id=? AND d.status='aktif'
        ORDER BY d.tanggal DESC,d.id DESC""",
        [id],
      ),
      await store.baca(
        """SELECT b.*,$namaPekerjaanDenda nama FROM pembayaran_denda b JOIN denda d ON d.id=b.sumber_id
        WHERE d.anggota_id=? AND b.status='aktif' ORDER BY b.tanggal DESC""",
        [id],
      ),
      await store.baca('SELECT * FROM periode_buku ORDER BY id DESC'),
    ),
    builder: (context, data) {
      final (a, kerja, denda, bayar, buku) = data;
      final sisa = jumlah(denda.map(_sisaDenda));
      void pdf(AksiPdf aksi) => bukaHalaman(
        context,
        Scaffold(
          appBar: AppBar(title: const Text('Laporan anggota')),
          body: Laporan(
            store: store,
            buku: buku,
            anggota: a,
            jenisAwal: JenisLaporan.anggota,
            aksiAwal: aksi,
          ),
        ),
      );
      final daftar = [
        [
          for (final p in kerja)
            KartuBaris(
              title: Text(p.s('nama')),
              subtitle: Text(tanggalTeks(p.s('tanggal'))),
            ),
        ],
        [
          for (final p in kerja)
            KartuBaris(
              title: Text(p.s('nama')),
              subtitle: Text(tanggalTeks(p.s('tanggal'))),
              trailing: LencanaKehadiran(Kehadiran.values.byName(p.s('hadir'))),
            ),
        ],
        [
          for (final p in denda)
            KartuBaris(
              title: Text(p.s('nama')),
              subtitle: KeteranganBaris([
                tanggalTeks(p.s('tanggal')),
                'Denda awal: ${formatRupiah(p.n('nominal'))}',
              ]),
              trailing: Text(
                formatRupiah(p.n('nominal') - p.n('dibayar') - p.n('dihapus')),
              ),
            ),
        ],
        [
          for (final p in bayar)
            KartuBaris(
              title: Text(p.s('nama')),
              subtitle: Text(tanggalTeks(p.s('tanggal'))),
              trailing: Text(formatRupiah(p.n('nominal'))),
            ),
        ],
      ];
      return DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: Text(a.s('nama')),
            actions: [
              IconButton(
                tooltip: 'Edit anggota',
                icon: const Icon(Icons.edit_rounded),
                onPressed: () =>
                    bukaHalaman(context, FormAnggota(store: store, awal: a)),
              ),
            ],
          ),
          body: NestedScrollView(
            headerSliverBuilder: (context, _) => [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    children: [
                      BagianForm('Profil anggota', [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TandaStatus(
                            a.n('aktif') == 1 ? 'Aktif' : 'Nonaktif',
                          ),
                        ),
                        Text('Bergabung ${tanggalTeks(a.s('tanggal'))}'),
                        if (a.s('no_hp').isNotEmpty)
                          Text('Nomor HP: ${a.s('no_hp')}'),
                        if (a.s('alamat').isNotEmpty)
                          Text('Alamat: ${a.s('alamat')}'),
                        if (a.s('catatan').isNotEmpty) Text(a.s('catatan')),
                      ]),
                      BagianForm('Ringkasan keanggotaan', [
                        Text('${kerja.length} hari kerja tercatat'),
                        Text(
                          'Denda dibayar: ${formatRupiah(jumlah(bayar.map((r) => r.n('nominal'))))}',
                        ),
                        Text(
                          'Sisa denda: ${formatRupiah(sisa)}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (sisa > 0)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: OutlinedButton.icon(
                              onPressed: () =>
                                  _tinjauTagihan(context, a, denda),
                              icon: const Icon(Icons.chat_rounded),
                              label: const Text('Tagih denda'),
                            ),
                          ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () => pdf(AksiPdf.unduh),
                              icon: const Icon(Icons.download_rounded),
                              label: const Text('Unduh PDF'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => pdf(AksiPdf.bagikan),
                              icon: const Icon(Icons.share_rounded),
                              label: const Text('Bagikan ke WhatsApp'),
                            ),
                          ],
                        ),
                      ]),
                    ],
                  ),
                ),
              ),
            ],
            body: Column(
              children: [
                const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  labelPadding: EdgeInsets.symmetric(horizontal: 12),
                  tabs: [
                    Tab(text: 'Pekerjaan'),
                    Tab(text: 'Kehadiran'),
                    Tab(text: 'Denda'),
                    Tab(text: 'Bayar'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      for (final item in daftar)
                        ListView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          children: item.isEmpty
                              ? [
                                  const KartuBaris(
                                    title: Text('Belum ada riwayat.'),
                                  ),
                                ]
                              : item,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

int _sisaDenda(Baris d) => d.n('nominal') - d.n('dibayar') - d.n('dihapus');

Future<void> _tinjauTagihan(
  BuildContext context,
  Baris anggota,
  List<Baris> denda,
) async {
  final terbuka = denda.where((d) => _sisaDenda(d) > 0).toList();
  final pesan = [
    'Assalamu’alaikum ${anggota.s('nama')}, berikut rincian sisa denda:',
    '',
    for (final d in terbuka)
      '${d.s('nama')} — ${pemberiDenda(d)} — ${tanggalTeks(d.s('tanggal'))}: ${formatRupiah(_sisaDenda(d))}',
    '',
    'Total yang harus dibayar: ${formatRupiah(jumlah(terbuka.map(_sisaDenda)))}',
    'Terima kasih.',
  ].join('\n');
  final digit = anggota.s('no_hp').replaceAll(RegExp(r'[^0-9]'), '');
  final hp = digit.startsWith('0') ? '62${digit.substring(1)}' : digit;
  final aksi = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Tinjau pesan tagihan'),
      scrollable: true,
      content: SelectableText(pesan),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        if (hp.isNotEmpty)
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Buka WhatsApp'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Bagikan pesan'),
        ),
      ],
    ),
  );
  if (aksi == null || !context.mounted) return;
  try {
    if (aksi &&
        await launchUrl(
          Uri.https('wa.me', '/$hp', {'text': pesan}),
          mode: LaunchMode.externalApplication,
        )) {
      return;
    }
    if (context.mounted) await Share.share(pesan);
  } catch (e) {
    if (context.mounted) kabar(context, pesanError(e));
  }
}
