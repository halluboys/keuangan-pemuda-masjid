import 'package:flutter/material.dart';

import '../../core/database/app_database.dart';
import '../../core/keuangan/hitung.dart';
import '../../core/utils/currency.dart';
import '../../core/utils/identitas_anggota.dart';
import '../../core/utils/whole_amount_input_formatter.dart';
import '../kas/kas.dart';
import '../komponen.dart';
import '../laporan/laporan.dart';

class DaftarPekerjaan extends StatefulWidget {
  const DaftarPekerjaan({
    super.key,
    required this.store,
    required this.buku,
    this.keyboardTerbuka = false,
  });
  final AppDatabase store;
  final List<Baris> buku;
  final bool keyboardTerbuka;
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
    final bisaTambah =
        b.s('tanggal_tutup').isEmpty &&
        !widget.keyboardTerbuka &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    return Scaffold(
      floatingActionButton: bisaTambah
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
            child: BagianForm('Pilih buku', [
              pilih('Periode buku', id, {
                for (final b in widget.buku) b.n('id'): b.s('nama'),
              }, (v) => setState(() => periode = v)),
            ]),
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
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  itemCount: hasil.length,
                  itemBuilder: (context, i) {
                    final p = hasil[i];
                    return KartuBaris(
                      title: Text(p.s('nama')),
                      aksen: WarnaKartu.upah,
                      ikon: Icons.engineering_rounded,
                      subtitle: KeteranganBaris([
                        'Pemberi kerja: ${_namaPemberiKerja(p)}',
                        tanggalTeks(p.s('tanggal')),
                        statusPekerjaan(p.s('status')),
                        if (p.s('status') == 'final')
                          statusBayar(
                            p.n('nominal'),
                            p.n('diterima'),
                            p.n('dihapus'),
                          ),
                      ]),
                      isThreeLine: true,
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
          if (bisaTambah) ruangTombolTambah,
        ],
      ),
    );
  }
}

String statusPekerjaan(String s) => switch (s) {
  'draf' => 'Berjalan',
  'batal' => 'Dibatalkan',
  _ => 'Selesai',
};

String _namaPemberiKerja(Baris pekerjaan) =>
    pekerjaan.s('pemberi').isEmpty ? '—' : pekerjaan.s('pemberi');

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
  final _bagianHari = GlobalKey();
  Map<int, Kehadiran> get peserta => hariKerja[hariAktif].peserta;
  List<int> get jumlahHadir => [
    for (final h in hariKerja)
      h.peserta.values.where((s) => s == Kehadiran.hadir).length,
  ];
  String cari = '';
  String alasan = '';
  bool get dendaIzin =>
      widget.awal?.s('status') != 'final' || widget.awal!.n('versi_denda') == 2;

  void _ubahTanggal(_HariKerja hari, String tanggal) {
    if (hariKerja.any((h) => h != hari && h.tanggal == tanggal)) {
      kabar(context, 'Tanggal sudah digunakan oleh hari kerja lain.');
      return;
    }
    setState(() => hari.tanggal = tanggal);
  }

  Future<void> _tambahHari() async {
    final baru = await _pilihHariTambahan(
      context,
      widget.buku,
      widget.store.hariIni,
      hariKerja.map((h) => h.tanggal).toSet(),
    );
    if (baru == null || !mounted) return;
    setState(() {
      hariKerja.add(
        _HariKerja(baru, {
          for (final a in widget.anggota)
            if (a.n('aktif') == 1) a.n('id'): Kehadiran.hadir,
        }),
      );
      hariAktif = hariKerja.length - 1;
    });
  }

  Future<bool> _simpan(BuildContext context, bool finalkan) async {
    final tanpaHadir = jumlahHadir.indexOf(0);
    if (finalkan && tanpaHadir >= 0) {
      setState(() => hariAktif = tanpaHadir);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_bagianHari.currentContext case final bagian?) {
          Scrollable.ensureVisible(
            bagian,
            duration: const Duration(milliseconds: 250),
          );
        }
      });
      kabar(
        context,
        'Hari ${tanpaHadir + 1} (${tanggalTeks(hariKerja[tanpaHadir].tanggal)}) harus memiliki setidaknya satu anggota berstatus Hadir.',
      );
      return false;
    }
    if (!await cekNominal(context, nilai.n('nominal')) || !context.mounted) {
      return false;
    }
    final koreksi = widget.awal?.s('status') == 'final';
    if (finalkan &&
        !await konfirmasi(
          context,
          koreksi ? 'Simpan koreksi pekerjaan?' : 'Selesaikan pekerjaan?',
          dendaIzin
              ? 'Upah dicatat sebagai pemasukan organisasi. Denda dibukukan untuk anggota berstatus Alpa atau Izin.'
              : 'Pekerjaan ini tetap memakai aturan awal: hanya anggota berstatus Alpa yang dikenai denda.',
          tombol: koreksi ? 'Terapkan koreksi' : 'Tandai selesai',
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
    final izin = peserta.values.where((p) => p == Kehadiran.izin).length;
    final sakit = peserta.length - hadir - absen - izin;
    final dasar = hadir > 0 && nilai.n('nominal') > 0
        ? dendaPerAnggota(nilai.n('nominal'), hariKerja.length, hadir)
        : null;
    final hari = hariKerja[hariAktif];
    final rincian = rincianPemilihAnggota(widget.anggota);
    final koreksi = widget.awal?.s('status') == 'final';
    final editDraf = widget.awal?.s('status') == 'draf';
    return HalamanForm(
      judul: widget.awal == null
          ? 'Tambah pekerjaan'
          : (koreksi ? 'Koreksi pekerjaan' : 'Edit pekerjaan'),
      label: koreksi
          ? 'Simpan koreksi'
          : editDraf
          ? 'Simpan perubahan'
          : 'Simpan (berjalan)',
      simpan: (context) => _simpan(context, koreksi),
      labelKedua: editDraf ? 'Tandai selesai' : 'Simpan & tandai selesai',
      aksiKedua: koreksi ? null : (context) => _simpan(context, true),
      aksiTetap: true,
      isi: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BagianForm('Informasi pekerjaan', [
            kolom(
              'Nama pekerjaan',
              nilai.s('nama'),
              (v) => nilai['nama'] = v,
              wajib: true,
            ),
            kolom(
              'Nama pemberi kerja',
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
              kolom(
                'Alasan koreksi',
                '',
                (v) => alasan = v,
                wajib: true,
                hint: 'Jelaskan alasan perubahan',
              ),
          ]),
          const SizedBox(height: 16),
          Text(
            'Hari kerja',
            key: _bagianHari,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          BagianForm('Jadwal pekerjaan', [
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
              onPressed: _tambahHari,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Tambah hari kerja'),
            ),
          ]),
          BagianForm('Peserta pada hari ini', [
            Text('${peserta.length} peserta'),
            _JumlahKehadiran(hadir, absen, izin, sakit),
            if (hadir == 0)
              const Text('Denda belum bisa dihitung: belum ada anggota Hadir.')
            else if (dasar != null)
              Text(
                'Perkiraan denda: ${formatRupiah(dasar)} per anggota yang dikenai denda. Total: ${formatRupiah(dasar * (absen + (dendaIzin ? izin : 0)))}.',
              ),
            const Text(
              'Tetap pilih peserta yang tidak berangkat, lalu tandai Alpa, Izin, atau Sakit sesuai kehadirannya.',
            ),
            _LegendaKehadiran(dendaIzin: dendaIzin),
          ]),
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
            kapital: false,
          ),
          for (final a in cariAnggota(widget.anggota, cari))
            Column(
              children: [
                CheckboxListTile(
                  key: ValueKey(a.n('id')),
                  contentPadding: EdgeInsets.zero,
                  title: Text(a.s('nama')),
                  subtitle: Text(rincian[a.n('id')]!),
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

Future<String?> _pilihHariTambahan(
  BuildContext context,
  Baris buku,
  String hariIni,
  Set<String> terpakai,
) async {
  final awal = DateTime.parse(buku.s('tanggal_buka'));
  final hari = DateTime.parse(hariIni);
  var kandidat = hari;
  while (!kandidat.isBefore(awal) && terpakai.contains(tanggalIso(kandidat))) {
    kandidat = DateTime(kandidat.year, kandidat.month, kandidat.day - 1);
  }
  final dipilih = await showDatePicker(
    context: context,
    initialDate: kandidat.isBefore(awal) ? hari : kandidat,
    firstDate: awal,
    lastDate: hari,
    initialEntryMode: DatePickerEntryMode.calendarOnly,
  );
  if (dipilih == null || !context.mounted) return null;
  final tanggal = tanggalIso(dipilih);
  if (terpakai.contains(tanggal)) {
    kabar(
      context,
      'Tanggal sudah digunakan oleh hari kerja lain. Pilih tanggal lain.',
    );
    return null;
  }
  return tanggal;
}

class _LegendaKehadiran extends StatelessWidget {
  const _LegendaKehadiran({this.dendaIzin = true});
  final bool dendaIzin;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Status kehadiran',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final status in Kehadiran.values) LencanaKehadiran(status),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          dendaIzin
              ? 'Alpa dan Izin didenda. Sakit tidak didenda.'
              : 'Aturan awal: Alpa didenda. Izin dan Sakit tidak didenda.',
        ),
      ],
    ),
  );
}

class _EditHariKerja extends StatelessWidget {
  const _EditHariKerja({
    required this.store,
    required this.buku,
    required this.id,
    required this.tanggal,
    required this.terpakai,
    this.nomor,
  });
  final AppDatabase store;
  final Baris buku;
  final int id;
  final String tanggal;
  final Set<String> terpakai;
  final int? nomor;

  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: () => store.baca(
      '''SELECT a.*,s.hadir FROM anggota a LEFT JOIN peserta_pekerjaan s
      ON s.anggota_id=a.id AND s.pekerjaan_id=? AND s.tanggal=?
      WHERE a.aktif=1 OR s.hadir IS NOT NULL ORDER BY a.nama COLLATE NOCASE''',
      [id, nomor == null ? null : tanggal],
    ),
    builder: (context, anggota) => _ChecklistHariKerja(
      store: store,
      buku: buku,
      id: id,
      tanggal: tanggal,
      terpakai: terpakai,
      nomor: nomor,
      anggota: anggota,
    ),
  );
}

class _ChecklistHariKerja extends StatefulWidget {
  const _ChecklistHariKerja({
    required this.store,
    required this.buku,
    required this.id,
    required this.tanggal,
    required this.terpakai,
    required this.nomor,
    required this.anggota,
  });
  final AppDatabase store;
  final Baris buku;
  final int id;
  final String tanggal;
  final Set<String> terpakai;
  final int? nomor;
  final List<Baris> anggota;

  @override
  State<_ChecklistHariKerja> createState() => _ChecklistHariKerjaState();
}

class _ChecklistHariKerjaState extends State<_ChecklistHariKerja> {
  late String tanggal = widget.tanggal;
  late final peserta = {
    for (final a in widget.anggota)
      if (widget.nomor == null || a['hadir'] != null)
        a.n('id'):
            Kehadiran.values.asNameMap()[a.s('hadir')] ?? Kehadiran.hadir,
  };
  String cari = '';

  void _pilih(int id, Kehadiran? status) => setState(() {
    if (status == null) {
      peserta.remove(id);
    } else {
      peserta[id] = status;
    }
  });

  @override
  Widget build(BuildContext context) => HalamanForm(
    judul: widget.nomor == null
        ? 'Tambah hari kerja'
        : 'Edit Hari ${widget.nomor}',
    label: 'Simpan kehadiran',
    aksiTetap: true,
    simpan: (_) async {
      await widget.store.simpanHariDraf(
        widget.id,
        tanggal,
        peserta,
        tanggalAwal: widget.nomor == null ? null : widget.tanggal,
      );
      return true;
    },
    isi: (context) {
      final rincian = rincianPemilihAnggota(widget.anggota);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BagianForm('Tanggal dan kehadiran', [
            pilihTanggal(
              context,
              'Tanggal kerja',
              tanggal,
              (baru) {
                if (widget.terpakai.contains(baru)) {
                  kabar(
                    context,
                    'Tanggal sudah digunakan oleh hari kerja lain.',
                  );
                } else {
                  setState(() => tanggal = baru);
                }
              },
              min: widget.buku.s('tanggal_buka'),
              max: widget.store.hariIni,
            ),
            const Text(
              'Ketuk nama untuk mengganti Hadir atau Alpa. Ketuk status untuk pilihan lain.',
            ),
            const _LegendaKehadiran(),
          ]),
          BagianForm('Daftar peserta', [
            kolom(
              'Cari anggota',
              '',
              (v) => setState(() => cari = v),
              hint: 'Nama atau ID anggota',
              kapital: false,
            ),
          ]),
          for (final a in cariAnggota(widget.anggota, cari))
            _barisAnggota(a, rincian[a.n('id')]!),
        ],
      );
    },
  );

  Widget _barisAnggota(Baris a, String rincian) {
    final id = a.n('id');
    final status = peserta[id];
    return KartuBaris(
      leading: Icon(
        status == Kehadiran.hadir
            ? Icons.check_circle_rounded
            : Icons.person_rounded,
      ),
      title: Text(a.s('nama')),
      subtitle: Text(rincian),
      onTap: () => _pilih(
        id,
        status == Kehadiran.hadir ? Kehadiran.tidakHadir : Kehadiran.hadir,
      ),
      trailing: PopupMenuButton<Kehadiran>(
        tooltip: 'Ubah status ${a.s('nama')}',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (status == null)
              const Text('Bukan peserta')
            else
              LencanaKehadiran(status),
            const Icon(Icons.expand_more_rounded, size: 20),
          ],
        ),
        itemBuilder: (context) => [
          for (final opsi in Kehadiran.values)
            PopupMenuItem(
              value: opsi,
              onTap: () => _pilih(id, opsi),
              child: LencanaKehadiran(opsi),
            ),
          PopupMenuItem(
            onTap: () => _pilih(id, null),
            child: const Text('Bukan peserta'),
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
      final draf = p.s('status') == 'draf';
      final dapatUbahHari = dapatUbah && draf;
      final tanggalTerpakai = hariKerja.map((h) => h.s('tanggal')).toSet();
      final daftarHari = [
        for (final h in hariKerja)
          peserta.where((a) => a.s('tanggal') == h.s('tanggal')).toList(),
      ];
      final hadirHarian = [
        for (final daftar in daftarHari)
          daftar.where((a) => a.s('hadir') == Kehadiran.hadir.name).length,
      ];
      final tanpaHadir = hadirHarian.indexOf(0);
      return Scaffold(
        appBar: AppBar(
          title: const Text('Rincian pekerjaan'),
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
            BagianForm(p.s('nama'), [
              Text('Pemberi kerja: ${_namaPemberiKerja(p)}'),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TandaStatus(statusPekerjaan(p.s('status'))),
                  Text(tanggalTeks(p.s('tanggal'))),
                ],
              ),
              if (p.s('catatan').isNotEmpty) Text(p.s('catatan')),
            ]),
            BagianForm('Ringkasan pekerjaan', [
              Text('Upah untuk organisasi: ${formatRupiah(p.n('nominal'))}'),
              Text('${hariKerja.length} hari kerja'),
              Text(
                draf
                    ? 'Denda belum dibukukan'
                    : 'Total denda: ${formatRupiah(jumlah(peserta.map((e) => e.n('nominal'))))}',
              ),
              if (dapatUbahHari) ...[
                const SizedBox(height: 8),
                Text(
                  'Tambah hari kerja selama pekerjaan masih berjalan. Ketuk Tandai selesai bila sudah rampung.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (tanpaHadir >= 0)
                  Text(
                    'Hari ${tanpaHadir + 1} belum memiliki anggota Hadir. Periksa kehadiran sebelum menyelesaikan pekerjaan.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ]),
            if (dapatUbahHari) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.add_rounded),
                label: const Text('Tambah hari kerja'),
                onPressed: () async {
                  final tanggal = await _pilihHariTambahan(
                    context,
                    b,
                    store.hariIni,
                    tanggalTerpakai,
                  );
                  if (tanggal == null || !context.mounted) return;
                  await bukaHalaman(
                    context,
                    _EditHariKerja(
                      store: store,
                      buku: b,
                      id: id,
                      tanggal: tanggal,
                      terpakai: tanggalTerpakai,
                    ),
                  );
                },
              ),
              FilledButton.icon(
                icon: const Icon(Icons.done_rounded),
                label: const Text('Tandai selesai'),
                onPressed: tanpaHadir >= 0
                    ? null
                    : () async {
                        final setuju = await konfirmasi(
                          context,
                          'Selesaikan pekerjaan?',
                          'Denda dibukukan dari hari kerja yang tercatat. Setelah selesai, gunakan koreksi pekerjaan untuk mengubahnya.',
                          tombol: 'Tandai selesai',
                        );
                        if (!setuju || !context.mounted) return;
                        try {
                          await store.selesaikanDraf(id);
                        } catch (e) {
                          if (context.mounted) kabar(context, pesanError(e));
                        }
                      },
              ),
            ],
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
            for (final (index, hari) in hariKerja.indexed) ...[
              _RingkasanHariKerja(
                nomor: index + 1,
                tanggal: hari.s('tanggal'),
                peserta: daftarHari[index],
                finalkan: p.s('status') == 'final',
                perkiraan: draf && hadirHarian[index] > 0
                    ? dendaPerAnggota(
                        p.n('nominal'),
                        hariKerja.length,
                        hadirHarian[index],
                      )
                    : null,
                edit: dapatUbahHari
                    ? () => bukaHalaman(
                        context,
                        _EditHariKerja(
                          store: store,
                          buku: b,
                          id: id,
                          tanggal: hari.s('tanggal'),
                          terpakai: tanggalTerpakai.difference({
                            hari.s('tanggal'),
                          }),
                          nomor: index + 1,
                        ),
                      )
                    : null,
              ),
              if (!draf)
                ...peserta
                    .where((a) => a.s('tanggal') == hari.s('tanggal'))
                    .map(
                      (a) => Card(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerLow,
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

class _RingkasanHariKerja extends StatelessWidget {
  const _RingkasanHariKerja({
    required this.nomor,
    required this.tanggal,
    required this.peserta,
    required this.finalkan,
    this.perkiraan,
    this.edit,
  });
  final int nomor;
  final String tanggal;
  final Iterable<Baris> peserta;
  final bool finalkan;
  final int? perkiraan;
  final VoidCallback? edit;

  @override
  Widget build(BuildContext context) {
    final hadir = peserta
        .where((a) => a.s('hadir') == Kehadiran.hadir.name)
        .length;
    final alpa = peserta
        .where((a) => a.s('hadir') == Kehadiran.tidakHadir.name)
        .length;
    final izin = peserta
        .where((a) => a.s('hadir') == Kehadiran.izin.name)
        .length;
    final sakit = peserta.length - hadir - alpa - izin;
    final tercatat = peserta.where((a) => a['denda_id'] != null).firstOrNull;
    final denda = finalkan
        ? tercatat?.n('nominal')
        : alpa + izin > 0
        ? perkiraan
        : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.calendar_today_rounded,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hari $nomor',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        tanggalTeks(tanggal),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (edit != null)
                  TextButton(onPressed: edit, child: const Text('Edit')),
              ],
            ),
            const SizedBox(height: 8),
            _JumlahKehadiran(hadir, alpa, izin, sakit),
            if (denda != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(finalkan ? 'Denda tercatat' : 'Perkiraan denda'),
                  Text(
                    '${formatRupiah(denda)} per orang',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _JumlahKehadiran extends StatelessWidget {
  const _JumlahKehadiran(this.hadir, this.alpa, this.izin, this.sakit);
  final int hadir, alpa, izin, sakit;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 4,
    children: [
      for (final (label, nilai) in [
        ('Hadir', hadir),
        ('Alpa', alpa),
        ('Izin', izin),
        ('Sakit', sakit),
      ])
        Text('$label: $nilai'),
    ],
  );
}
