import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/database/app_database.dart';
import '../core/keuangan/hitung.dart';
import '../core/security/pin_aplikasi.dart';
import '../core/utils/currency.dart';
import 'anggota/anggota.dart';
import 'kas/kas.dart';
import 'komponen.dart';
import 'laporan/laporan.dart';
import 'pekerjaan/pekerjaan.dart';
import 'pengaturan/pengaturan.dart';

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
      return Scaffold(
        appBar: AppBar(
          title: Text(
            ['Pemuda Masjid', 'Anggota', 'Pekerjaan', 'Kas', 'Laporan'][_tab],
          ),
          actions: [
            if (_tab == 0)
              IconButton(
                tooltip: 'Pengaturan',
                icon: const Icon(Icons.settings_outlined),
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
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (v) => setState(() => _tab = v),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              label: 'Beranda',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline),
              label: 'Anggota',
            ),
            NavigationDestination(
              icon: Icon(Icons.engineering_outlined),
              label: 'Pekerjaan',
            ),
            NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined),
              label: 'Kas',
            ),
            NavigationDestination(
              icon: Icon(Icons.description_outlined),
              label: 'Laporan',
            ),
          ],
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
      int denda,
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
      bulan: await store.baca(
        """SELECT bulan,SUM(masuk) masuk,SUM(keluar) keluar FROM (
          SELECT substr(tanggal,1,7) bulan,nominal masuk,0 keluar FROM pekerjaan WHERE periode_id=? AND status='final'
          UNION ALL SELECT substr(p.tanggal,1,7),d.nominal,0 FROM denda d JOIN pekerjaan p ON p.id=d.pekerjaan_id WHERE d.periode_id=? AND d.status='aktif'
          UNION ALL SELECT substr(tanggal,1,7),nominal,0 FROM pemasukan_lain WHERE periode_id=? AND status='aktif'
          UNION ALL SELECT substr(tanggal,1,7),0,nominal FROM pengeluaran WHERE periode_id=? AND status='aktif'
        ) GROUP BY bulan ORDER BY bulan DESC LIMIT 6""",
        [id, id, id, id],
      ),
      terbaru: await store.baca(
        """SELECT nama,nominal,tanggal,1 masuk FROM pekerjaan WHERE periode_id=? AND status='final'
        UNION ALL SELECT nama,nominal,tanggal,1 FROM pemasukan_lain WHERE periode_id=? AND status='aktif'
        UNION ALL SELECT nama,nominal,tanggal,0 FROM pengeluaran WHERE periode_id=? AND status='aktif'
        ORDER BY tanggal DESC LIMIT 5""",
        [id, id, id],
      ),
      anggota: (await store.baca(
        'SELECT COUNT(*) total FROM anggota WHERE aktif=1',
      )).single.n('total'),
      denda: jumlah(
        (await store.piutang())
            .where((r) => r.s('jenis') == 'denda')
            .map((r) => r.n('sisa')),
      ),
      setelahTutup: (await store.baca(
        """SELECT COALESCE(SUM(nominal),0) total FROM (
        SELECT nominal FROM penerimaan_upah WHERE periode_id IS NULL AND status='aktif'
        UNION ALL SELECT nominal FROM pembayaran_denda WHERE periode_id IS NULL AND status='aktif')""",
      )).single.n('total'),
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
      final palet = [
        warna.primary,
        warna.tertiary,
        warna.secondary,
        warna.onPrimaryContainer,
        warna.onTertiaryContainer,
      ];
      Color warnaDana(Baris d) => palet[(d.n('dana_id') - 1) % palet.length];
      final bulan = data.bulan.reversed.toList();
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            buku.s('nama'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(
            resmi
                ? 'Buku ditutup • angka resmi'
                : 'Buku terbuka • alokasi perkiraan',
          ),
          if (resmi)
            OutlinedButton.icon(
              icon: const Icon(Icons.book_outlined),
              label: const Text('Buka buku baru'),
              onPressed: () => bukaHalaman(context, FormBuku(store: store)),
            ),
          const SizedBox(height: 12),
          for (final (label, nilai, icon) in [
            (
              'Pemasukan tercatat',
              formatRupiah(r.tercatat),
              Icons.receipt_long_outlined,
            ),
            (
              'Uang kas nyata',
              formatRupiah(r.kas + data.setelahTutup),
              Icons.account_balance_wallet_outlined,
            ),
            (
              'Total piutang',
              formatRupiah(r.piutang - data.setelahTutup),
              Icons.request_quote_outlined,
            ),
            (
              'Denda belum dibayar',
              formatRupiah(data.denda),
              Icons.pending_actions,
            ),
            (
              'Total pengeluaran',
              formatRupiah(r.pengeluaran),
              Icons.payments_outlined,
            ),
            ('Anggota aktif', '${data.anggota}', Icons.people_outline),
          ])
            Card(
              child: ListTile(
                leading: Icon(icon),
                title: Text(label),
                trailing: Text(nilai),
              ),
            ),
          if (!r.seimbang)
            const ListTile(
              leading: Icon(Icons.warning_amber),
              title: Text('Saldo dana, kas, dan piutang tidak seimbang.'),
            ),
          const SizedBox(height: 12),
          Text('Saldo dana', style: Theme.of(context).textTheme.titleLarge),
          for (final d in data.dana)
            ListTile(
              dense: true,
              leading: Icon(Icons.circle, color: warnaDana(d), size: 12),
              title: Text(d.s('nama')),
              trailing: Text(formatRupiah(r.dana[d.n('dana_id')]!.saldo)),
            ),
          if (r.tercatat > 0)
            SizedBox(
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
          if (bulan.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Pemasukan dan pengeluaran bulanan',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text('Batang kiri: pemasukan tercatat • kanan: pengeluaran'),
            SizedBox(
              height: 150,
              child: BarChart(
                BarChartData(
                  barTouchData: BarTouchData(enabled: false),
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
                            color: warna.primary,
                          ),
                          BarChartRodData(
                            toY: bulan[i].n('keluar').toDouble(),
                            color: warna.tertiary,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Transaksi terakhir',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (data.terbaru.isEmpty) const Text('Belum ada transaksi.'),
          for (final e in data.terbaru)
            ListTile(
              title: Text(e.s('nama')),
              subtitle: Text(tanggalTeks(e.s('tanggal'))),
              trailing: Text(
                '${e.n('masuk') == 1 ? '+' : '−'}${formatRupiah(e.n('nominal'))}',
              ),
            ),
        ],
      );
    },
  );
}
