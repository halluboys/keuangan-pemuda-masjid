import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/database/app_database.dart';
import '../core/keuangan/hitung.dart';
import '../core/security/pin_aplikasi.dart';
import '../core/theme/warna_keuangan.dart';
import '../core/utils/currency.dart';
import '../core/utils/date.dart';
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
      return PopScope(
        canPop: _tab == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _tab != 0) setState(() => _tab = 0);
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              ['Pemuda Masjid', 'Anggota', 'Pekerjaan', 'Kas', 'Laporan'][_tab],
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
            1 => DaftarAnggota(store: db),
            2 => DaftarPekerjaan(store: db, buku: buku),
            3 => Kas(store: db, buku: buku),
            4 => Laporan(store: db, buku: buku),
            _ => Dasbor(store: db, buku: buku.first),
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
  const Dasbor({super.key, required this.store, required this.buku});
  final AppDatabase store;
  final Baris buku;

  Future<
    ({
      Ringkasan ringkas,
      List<Baris> dana,
      List<Baris> bulan,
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
      bulan: await store.arusBulanan(id),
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
      Color warnaDana(Baris d) =>
          Color(WarnaKeuangan.untukDana(d.n('dana_id')));
      void buka(String judul, Widget isi) => bukaHalaman(
        context,
        Scaffold(
          appBar: AppBar(title: Text(judul)),
          body: isi,
        ),
      );
      void bukaKas(String judul) =>
          buka(judul, Kas(store: store, buku: [buku]));
      void bukaPiutang(String jenis) => buka(
        labelPiutang[jenis]!,
        DaftarPiutang(store: store, periode: buku.n('id'), jenis: jenis),
      );
      Widget nilaiDenganPanah(String nilai) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(nilai, textAlign: TextAlign.end)),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right_rounded, size: 19),
        ],
      );
      final bulan = data.bulan.reversed.toList();
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            buku.s('nama'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TandaStatus(resmi ? 'Buku ditutup' : 'Buku terbuka'),
              Text(resmi ? 'Angka resmi' : 'Alokasi sementara'),
            ],
          ),
          if (resmi)
            OutlinedButton.icon(
              icon: const Icon(Icons.book_rounded),
              label: const Text('Buka buku baru'),
              onPressed: () => bukaHalaman(context, FormBuku(store: store)),
            ),
          const SizedBox(height: 16),
          Text(
            'Ringkasan keuangan',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          for (final (label, nilai, aksen, aksi) in [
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
              () =>
                  buka('Uang kas nyata', RiwayatKas(store: store, buku: buku)),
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
              'Total pengeluaran',
              formatRupiah(r.pengeluaran),
              WarnaKartu.pengeluaran,
              () => bukaKas('Pengeluaran'),
            ),
            (
              'Anggota aktif',
              '${data.anggota}',
              WarnaKartu.anggota,
              () => buka(
                'Anggota aktif',
                DaftarAnggota(store: store, hanyaAktif: true),
              ),
            ),
          ])
            KartuBaris(
              aksen: aksen,
              title: Text(label),
              trailing: nilaiDenganPanah(nilai),
              onTap: aksi,
            ),
          if (!r.seimbang)
            const KartuBaris(
              leading: Icon(Icons.warning_rounded),
              title: Text('Saldo dana, kas, dan piutang tidak seimbang.'),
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
          if (bulan.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Pemasukan dan pengeluaran bulanan',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Wrap(
              spacing: 16,
              children: [
                _LegendaGrafik(
                  WarnaKartu.pemasukan.warna,
                  'Pemasukan tercatat',
                ),
                _LegendaGrafik(WarnaKartu.pengeluaran.warna, 'Pengeluaran'),
              ],
            ),
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: SizedBox(
                height: 150,
                child: BarChart(
                  BarChartData(
                    barTouchData: BarTouchData(enabled: false),
                    borderData: FlBorderData(show: false),
                    gridData: FlGridData(
                      drawVerticalLine: false,
                      getDrawingHorizontalLine: (_) =>
                          FlLine(color: warna.outlineVariant, strokeWidth: 1),
                    ),
                    titlesData: FlTitlesData(
                      leftTitles: const AxisTitles(),
                      rightTitles: const AxisTitles(),
                      topTitles: const AxisTitles(),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (n, _) =>
                              n.toInt() >= 0 && n.toInt() < bulan.length
                              ? Text(bulan[n.toInt()].s('bulan').substring(5))
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < bulan.length; i++)
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: bulan[i].n('masuk').toDouble(),
                              color: WarnaKartu.pemasukan.warna,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                            ),
                            BarChartRodData(
                              toY: bulan[i].n('keluar').toDouble(),
                              color: WarnaKartu.pengeluaran.warna,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
            for (final b in bulan)
              KartuBaris(
                title: Text(
                  formatBulanTahun(
                    int.parse(b.s('bulan').substring(5)),
                    int.parse(b.s('bulan').substring(0, 4)),
                  ),
                ),
                subtitle: KeteranganBaris([
                  'Pemasukan tercatat: ${formatRupiah(b.n('masuk'))}',
                  'Pengeluaran: ${formatRupiah(b.n('keluar'))}',
                ]),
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
                        ringkas: e,
                        terbuka: !resmi,
                      ),
              ),
            ),
        ],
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
