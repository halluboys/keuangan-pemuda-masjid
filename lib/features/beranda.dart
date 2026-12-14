import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/database/app_database.dart';
import '../core/keuangan/hitung.dart';
import '../core/security/pin_aplikasi.dart';
import '../core/theme/warna_keuangan.dart';
import '../core/utils/currency.dart';
import 'anggota/anggota.dart';
import 'kas/kas.dart';
import 'komponen.dart';
import 'laporan/laporan.dart';
import 'pekerjaan/pekerjaan.dart';
import 'pengaturan/pengaturan.dart';
import 'riwayat_dasbor.dart';

class Beranda extends StatefulWidget {
  const Beranda({super.key, required this.store, this.pin});
  final AppDatabase store;
  final PinAplikasi? pin;

  @override
  State<Beranda> createState() => _BerandaState();
}

class _BerandaState extends State<Beranda> {
  int _tab = 0;
  AppDatabase get db => widget.store;

  @override
  Widget build(BuildContext context) => DataView(
    store: db,
    muat: () async => (
      await db.baca('SELECT * FROM pengaturan WHERE kunci=?', ['organisasi']),
      await db.baca('SELECT * FROM periode_buku ORDER BY id DESC'),
    ),
    builder: (context, data) {
      final (profil, buku) = data;
      if (profil.isEmpty || buku.isEmpty) {
        return Penyiapan(store: db, organisasiAda: profil.isNotEmpty);
      }
      final keyboardTerbuka = MediaQuery.viewInsetsOf(context).bottom > 0;
      return PopScope(
        canPop: _tab == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _tab != 0) setState(() => _tab = 0);
        },
        child: Scaffold(
          appBar: _tab == 3
              ? null
              : AppBar(
                  title: Text(
                    ['KasKita', 'Anggota', 'Pekerjaan', 'Kas', 'Laporan'][_tab],
                  ),
                  actions: [
                    if (_tab == 0)
                      IconButton(
                        tooltip: 'Pengaturan',
                        icon: const Icon(Icons.settings_rounded),
                        onPressed: () => bukaHalaman(
                          context,
                          Pengaturan(store: db, pin: widget.pin),
                        ),
                      ),
                  ],
                ),
          body: switch (_tab) {
            1 => DaftarAnggota(store: db, keyboardTerbuka: keyboardTerbuka),
            2 => DaftarPekerjaan(
              store: db,
              buku: buku,
              keyboardTerbuka: keyboardTerbuka,
            ),
            3 => Kas(store: db, buku: buku, keyboardTerbuka: keyboardTerbuka),
            4 => Laporan(store: db, buku: buku),
            _ => Dasbor(store: db, buku: buku.first, profil: profil.single),
          },
          bottomNavigationBar: MediaQuery.withClampedTextScaling(
            maxScaleFactor: MediaQuery.sizeOf(context).width <= 360
                ? 1.1
                : double.infinity,
            child: NavigationBar(
              selectedIndex: _tab,
              labelTextStyle: WidgetStatePropertyAll(
                Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 11),
              ),
              onDestinationSelected: (v) => setState(() => _tab = v),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_rounded),
                  label: 'Beranda',
                ),
                NavigationDestination(
                  icon: Icon(Icons.groups_rounded),
                  label: 'Anggota',
                ),
                NavigationDestination(
                  icon: Icon(Icons.engineering_rounded),
                  label: 'Pekerjaan',
                ),
                NavigationDestination(
                  icon: Icon(Icons.account_balance_wallet_rounded),
                  label: 'Kas',
                ),
                NavigationDestination(
                  icon: Icon(Icons.description_rounded),
                  label: 'Laporan',
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class Dasbor extends StatelessWidget {
  const Dasbor({
    super.key,
    required this.store,
    required this.buku,
    required this.profil,
  });
  final AppDatabase store;
  final Baris buku, profil;

  Future<
    ({
      Ringkasan ringkas,
      List<Baris> dana,
      List<Baris> terbaru,
      int anggota,
      Map<String, int> piutang,
      int setelahTutup,
    })
  >
  _muat() async {
    final id = buku.n('id');
    return (
      ringkas: await store.ringkasan(id),
      dana: await store.baca(
        'SELECT * FROM persentase_periode WHERE periode_id=? ORDER BY dana_id',
        [id],
      ),
      terbaru: await store.baca(
        """SELECT id,nama,nominal,tanggal,'pekerjaan' tabel,'' kategori,'' dana,'' kegiatan FROM pekerjaan WHERE periode_id=? AND status='final'
        UNION ALL SELECT id,nama,nominal,tanggal,'pemasukan_lain','','','' FROM pemasukan_lain WHERE periode_id=? AND status='aktif'
        UNION ALL SELECT x.id,x.nama,x.nominal,x.tanggal,'pengeluaran',k.nama,d.nama,COALESCE(g.nama,'')
        FROM pengeluaran x JOIN kategori_pengeluaran k ON k.id=x.kategori_id
        JOIN persentase_periode d ON d.dana_id=x.dana_id AND d.periode_id=x.periode_id
        LEFT JOIN kegiatan g ON g.id=x.kegiatan_id WHERE x.periode_id=? AND x.status='aktif'
        ORDER BY tanggal DESC LIMIT 5""",
        [id, id, id],
      ),
      anggota: (await store.baca(
        'SELECT COUNT(*) total FROM anggota WHERE aktif=1',
      )).single.n('total'),
      piutang: rekapPiutang(await store.piutang(periode: id)),
      setelahTutup: await store.kasSetelahTutup(id),
    );
  }

  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: _muat,
    builder: (context, data) {
      final r = data.ringkas;
      final resmi = buku.s('tanggal_tutup').isNotEmpty;
      final warna = Theme.of(context).colorScheme;
      Color warnaDana(Baris d) {
        final aksen = Color(WarnaKeuangan.untukDana(d.n('dana_id')));
        return warna.brightness == Brightness.dark
            ? Color.lerp(aksen, Colors.white, .24)!
            : aksen;
      }

      void buka(String judul, Widget isi) => bukaHalaman(
        context,
        Scaffold(
          appBar: AppBar(title: Text(judul)),
          body: isi,
        ),
      );
      void bukaPiutang(String jenis) => buka(
        labelPiutang[jenis]!,
        DaftarPiutang(store: store, periode: buku.n('id'), jenis: jenis),
      );
      final organisasi = (jsonDecode(profil.s('nilai')) as Map)
          .cast<String, Object?>();
      final ringkasan = [
        (
          'Pemasukan tercatat',
          formatRupiah(r.tercatat),
          WarnaKartu.pemasukan,
          () => buka(
            'Pemasukan tercatat',
            DaftarPemasukanTercatat(store: store, buku: buku),
          ),
        ),
        (
          'Uang kas nyata',
          formatRupiah(r.kas + data.setelahTutup),
          WarnaKartu.kas,
          () => buka('Uang kas nyata', RiwayatKas(store: store, buku: buku)),
        ),
        (
          labelPiutang['upah']!,
          formatRupiah(data.piutang['upah']!),
          WarnaKartu.upah,
          () => bukaPiutang('upah'),
        ),
        (
          labelPiutang['denda']!,
          formatRupiah(data.piutang['denda']!),
          WarnaKartu.denda,
          () => bukaPiutang('denda'),
        ),
        (
          labelPiutang['pinjaman']!,
          formatRupiah(data.piutang['pinjaman'] ?? 0),
          WarnaKartu.pinjaman,
          () => bukaPiutang('pinjaman'),
        ),
        (
          'Total pengeluaran',
          formatRupiah(r.pengeluaran),
          WarnaKartu.pengeluaran,
          () => bukaHalaman(
            context,
            Kas(store: store, buku: [buku], judul: 'Pengeluaran'),
          ),
        ),
      ];
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              FotoOrganisasi(foto: profil['foto'] as Uint8List?),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      organisasi.s('nama'),
                      style: Theme.of(context).textTheme.titleLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      buku.s('nama'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: warna.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TandaStatus(resmi ? 'Buku ditutup' : 'Buku terbuka'),
              Text(
                resmi ? 'Angka resmi' : 'Alokasi sementara',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: warna.onSurfaceVariant),
              ),
            ],
          ),
          if (resmi)
            OutlinedButton.icon(
              icon: const Icon(Icons.book_rounded),
              label: const Text('Buka buku baru'),
              onPressed: () => bukaHalaman(context, FormBuku(store: store)),
            ),
          const SizedBox(height: 20),
          Text(
            'Ringkasan keuangan',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 10),
          _GridRingkasan(ringkasan),
          if (!r.seimbang)
            const KartuBaris(
              leading: Icon(Icons.warning_rounded),
              title: Text('Saldo dana, kas, dan piutang tidak seimbang.'),
            ),
          KartuBaris(
            aksen: WarnaKartu.anggota,
            title: const Text('Anggota aktif'),
            trailing: nilaiDenganPanah('${data.anggota}'),
            onTap: () => buka(
              'Anggota aktif',
              DaftarAnggota(store: store, hanyaAktif: true),
            ),
          ),
          const SizedBox(height: 12),
          Text('Saldo dana', style: Theme.of(context).textTheme.titleLarge),
          for (final d in data.dana)
            KartuBaris(
              leading: Icon(
                Icons.circle_rounded,
                color: warnaDana(d),
                size: 12,
              ),
              title: Text(d.s('nama')),
              trailing: nilaiDenganPanah(
                formatRupiah(r.dana[d.n('dana_id')]!.saldo),
              ),
              onTap: () => buka(
                d.s('nama'),
                RiwayatDana(store: store, buku: buku, dana: d),
              ),
            ),
          if (data.dana.any((d) => r.dana[d.n('dana_id')]!.alokasi > 0)) ...[
            Text(
              'Alokasi pemasukan per dana',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ExcludeSemantics(
              child: SizedBox(
                height: 150,
                child: PieChart(
                  PieChartData(
                    centerSpaceRadius: 32,
                    sections: [
                      for (final d in data.dana)
                        if (r.dana[d.n('dana_id')]!.alokasi > 0)
                          PieChartSectionData(
                            value: r.dana[d.n('dana_id')]!.alokasi.toDouble(),
                            color: warnaDana(d),
                            showTitle: false,
                            radius: 42,
                          ),
                    ],
                  ),
                ),
              ),
            ),
            for (final d in data.dana)
              if (r.dana[d.n('dana_id')]!.alokasi > 0)
                _LegendaGrafik(
                  warnaDana(d),
                  '${d.s('nama')}: ${formatRupiah(r.dana[d.n('dana_id')]!.alokasi)}',
                ),
          ],
          const SizedBox(height: 16),
          Text(
            'Transaksi terakhir',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (data.terbaru.isEmpty) const Text('Belum ada transaksi.'),
          for (final e in data.terbaru)
            KartuBaris(
              aksen: warnaArus(e.s('tabel')),
              title: Text(e.s('nama')),
              subtitle: Text(tanggalTeks(e.s('tanggal'))),
              trailing: nilaiDenganPanah(
                '${e.s('tabel') == 'pengeluaran' ? '−' : '+'}${formatRupiah(e.n('nominal'))}',
              ),
              onTap: () => bukaHalaman(
                context,
                e.s('tabel') == 'pekerjaan'
                    ? DetailPekerjaan(store: store, buku: buku, id: e.n('id'))
                    : DetailArus(
                        store: store,
                        tabel: e.s('tabel'),
                        id: e.n('id'),
                      ),
              ),
            ),
        ],
      );
    },
  );
}

class _GridRingkasan extends StatelessWidget {
  const _GridRingkasan(this.data);

  final List<(String, String, WarnaKartu, VoidCallback)> data;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, batas) {
      final tema = Theme.of(context);
      final label = tema.textTheme.labelLarge!.copyWith(
        height: 1.2,
        color: tema.colorScheme.onSurfaceVariant,
      );
      final angka = gayaNominal(context, utama: true).copyWith(fontSize: 20);
      const jarak = 10.0;
      const isi = 12.0;
      final lebar = (batas.maxWidth - jarak) / 2;
      final ukuranTeks = MediaQuery.textScalerOf(context);
      final arah = Directionality.of(context);
      double tinggi(String teks, TextStyle gaya, double lebar) {
        final pengukur = TextPainter(
          text: TextSpan(text: teks, style: gaya),
          textDirection: arah,
          textScaler: ukuranTeks,
        )..layout(maxWidth: lebar);
        final hasil = pengukur.height;
        pengukur.dispose();
        return hasil;
      }

      final tinggiLabel = data
          .map((r) => tinggi(r.$1, label, lebar - isi * 2))
          .reduce((a, b) => a > b ? a : b);
      final tinggiAngka = tinggi('0', angka, double.infinity);
      Widget kartu((String, String, WarnaKartu, VoidCallback) ringkasan) {
        final (judul, nilai, aksen, aksi) = ringkasan;
        return Card(
          color: latarRingkasan(context, aksen),
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: aksi,
            child: Padding(
              padding: const EdgeInsets.all(isi),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Ink(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: aksen.warna,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(aksen.ikon, size: 16, color: Colors.white),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: tema.colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: tinggiLabel,
                    child: Text(judul, style: label),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: tinggiAngka,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(nilai, maxLines: 1, style: angka),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.only(bottom: jarak),
        child: Wrap(
          spacing: jarak,
          runSpacing: jarak,
          children: [
            for (final ringkasan in data)
              SizedBox(width: lebar, child: kartu(ringkasan)),
          ],
        ),
      );
    },
  );
}

class _LegendaGrafik extends StatelessWidget {
  const _LegendaGrafik(this.warna, this.label);

  final Color warna;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle_rounded, color: warna, size: 10),
      const SizedBox(width: 6),
      Flexible(
        child: Text(label, style: Theme.of(context).textTheme.labelMedium),
      ),
    ],
  );
}
