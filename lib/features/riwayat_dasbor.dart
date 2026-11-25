import 'package:flutter/material.dart';

import '../core/database/app_database.dart';
import '../core/utils/currency.dart';
import 'kas/kas.dart';
import 'komponen.dart';
import 'pekerjaan/pekerjaan.dart';

class DaftarPemasukanTercatat extends StatelessWidget {
  const DaftarPemasukanTercatat({
    super.key,
    required this.store,
    required this.buku,
  });
  final AppDatabase store;
  final Baris buku;

  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: () => store.baca('''
      SELECT id,nama,tanggal,nominal,'pekerjaan' jenis FROM pekerjaan
        WHERE periode_id=? AND status='final'
      UNION ALL SELECT d.id,a.nama,d.tanggal,d.nominal,'denda' FROM denda d
        JOIN anggota a ON a.id=d.anggota_id WHERE d.periode_id=? AND d.status='aktif'
      UNION ALL SELECT id,nama,tanggal,nominal,'pemasukan_lain' FROM pemasukan_lain
        WHERE periode_id=? AND status='aktif'
      ORDER BY tanggal DESC,id DESC
      ''', List.filled(3, buku.n('id'))),
    builder: (context, rows) => rows.isEmpty
        ? daftarKosong('Belum ada pemasukan tercatat.')
        : ListView(
            children: [
              for (final r in rows)
                KartuBaris(
                  aksen: warnaArus(r.s('jenis')),
                  title: Text(r.s('nama')),
                  subtitle: KeteranganBaris([
                    tanggalTeks(r.s('tanggal')),
                    switch (r.s('jenis')) {
                      'pekerjaan' => 'Upah borongan',
                      'denda' => 'Denda',
                      _ => 'Pemasukan lain',
                    },
                  ]),
                  trailing: Text(formatRupiah(r.n('nominal'))),
                  onTap: () => bukaHalaman(context, switch (r.s('jenis')) {
                    'pekerjaan' => DetailPekerjaan(
                      store: store,
                      buku: buku,
                      id: r.n('id'),
                    ),
                    'denda' => DetailPiutang(
                      store: store,
                      jenis: 'denda',
                      id: r.n('id'),
                    ),
                    _ => DetailArus(
                      store: store,
                      tabel: 'pemasukan_lain',
                      id: r.n('id'),
                    ),
                  }),
                ),
            ],
          ),
  );
}

class RiwayatKas extends StatelessWidget {
  const RiwayatKas({super.key, required this.store, required this.buku});
  final AppDatabase store;
  final Baris buku;

  @override
  Widget build(BuildContext context) {
    final id = buku.n('id');
    return DataView(
      store: store,
      muat: () async => (
        await store.kasAwalBuku(buku, await store.ringkasan(id)),
        await store.mutasiKas(id),
      ),
      builder: (context, data) {
        final (awal, mutasi) = data;
        var saldo = awal;
        final sebelumBuka = <Baris>[];
        final baris = <(Baris, int)>[];
        for (final r in mutasi) {
          if (r.s('tanggal').compareTo(buku.s('tanggal_buka')) < 0) {
            sebelumBuka.add(r);
          } else {
            saldo += r.n('perubahan');
            baris.add((r, saldo));
          }
        }
        Widget entri(Baris r, [int? saldoBaris]) => KartuBaris(
          aksen: warnaArus(r.s('tabel')),
          title: Text(r.s('jenis')),
          subtitle: Text(
            '${r.s('nama')}\n${tanggalTeks(r.s('tanggal'))}'
            '${saldoBaris == null ? '' : '\nSaldo: ${formatRupiah(saldoBaris)}'}',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  '${r.n('perubahan') == 0
                      ? ''
                      : r.n('perubahan') < 0
                      ? '−'
                      : '+'}${formatRupiah(r.n('nominal'))}',
                  textAlign: TextAlign.end,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded, size: 19),
            ],
          ),
          onTap: () => bukaHalaman(
            context,
            DetailArus(store: store, tabel: r.s('tabel'), id: r.n('id')),
          ),
          isThreeLine: true,
        );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(buku.s('nama'), style: Theme.of(context).textTheme.titleLarge),
            KartuBaris(
              aksen: WarnaKartu.kas,
              title: const Text('Saldo kas awal'),
              trailing: Text(formatRupiah(awal)),
            ),
            if (sebelumBuka.isNotEmpty)
              ExpansionTile(
                title: const Text('Penerimaan sebelum buka buku'),
                subtitle: const Text('Sudah termasuk dalam saldo kas awal'),
                children: [for (final r in sebelumBuka.reversed) entri(r)],
              ),
            KartuBaris(
              aksen: WarnaKartu.kas,
              title: const Text('Saldo kas akhir'),
              trailing: Text(formatRupiah(saldo)),
            ),
            const Divider(),
            if (baris.isEmpty && sebelumBuka.isEmpty)
              const KartuBaris(title: Text('Belum ada mutasi kas.')),
            for (final (r, saldoBaris) in baris.reversed) entri(r, saldoBaris),
          ],
        );
      },
    );
  }
}

class RiwayatDana extends StatelessWidget {
  const RiwayatDana({
    super.key,
    required this.store,
    required this.buku,
    required this.dana,
  });
  final AppDatabase store;
  final Baris buku, dana;

  @override
  Widget build(BuildContext context) {
    final id = buku.n('id');
    final danaId = dana.n('dana_id');
    return DataView(
      store: store,
      muat: () async => (
        (await store.ringkasan(id)).dana[danaId]!,
        await store.baca(
          '''
          SELECT x.id,x.nama,x.tanggal,-x.nominal nominal,'pengeluaran' tabel,
             k.nama kategori,COALESCE(g.nama,'') kegiatan,'' dari_nama,'' ke_nama
          FROM pengeluaran x JOIN kategori_pengeluaran k ON k.id=x.kategori_id
          LEFT JOIN kegiatan g ON g.id=x.kegiatan_id
          WHERE x.periode_id=? AND x.dana_id=? AND x.status='aktif'
          UNION ALL SELECT x.id,'Pindah dana',x.tanggal,
            CASE WHEN x.ke=? THEN x.nominal ELSE -x.nominal END,'pemindahan_dana',
            '','',f.nama,k.nama
          FROM pemindahan_dana x
          JOIN persentase_periode f ON f.periode_id=x.periode_id AND f.dana_id=x.dari
          JOIN persentase_periode k ON k.periode_id=x.periode_id AND k.dana_id=x.ke
          WHERE x.periode_id=? AND (x.dari=? OR x.ke=?) AND x.status='aktif'
          UNION ALL SELECT p.id,'Pinjaman · ' || p.nama,p.tanggal,-p.nominal,
            'pinjaman','','','',''
          FROM pinjaman p WHERE p.periode_id=? AND p.dana_id=? AND p.status='aktif'
          UNION ALL SELECT x.id,'Pengembalian · ' || p.nama,x.tanggal,x.nominal,
            'pengembalian_pinjaman','','','',''
          FROM pengembalian_pinjaman x JOIN pinjaman p ON p.id=x.pinjaman_id
          WHERE x.periode_id=? AND p.dana_id=? AND x.status='aktif'
          ORDER BY tanggal DESC,id DESC
        ''',
          [id, danaId, danaId, id, danaId, danaId, id, danaId, id, danaId],
        ),
      ),
      builder: (context, data) {
        final (saldo, rows) = data;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(buku.s('nama'), style: Theme.of(context).textTheme.titleLarge),
            for (final (judul, nilai) in [
              ('Saldo lama', saldo.awal),
              ('Alokasi pemasukan buku ini', saldo.alokasi),
              if (saldo.penghapusan > 0)
                ('Penghapusan piutang', -saldo.penghapusan),
              ('Saldo dana', saldo.saldo),
            ])
              KartuBaris(
                title: Text(judul),
                trailing: Text(formatRupiah(nilai)),
              ),
            const Divider(),
            Text(
              'Riwayat penggunaan dana',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (rows.isEmpty)
              const KartuBaris(title: Text('Belum ada penggunaan dana.')),
            for (final r in rows)
              KartuBaris(
                aksen: warnaArus(r.s('tabel')),
                title: Text(r.s('nama')),
                subtitle: Text(tanggalTeks(r.s('tanggal'))),
                trailing: Text(
                  '${r.n('nominal') < 0 ? '−' : '+'}${formatRupiah(r.n('nominal').abs())}',
                ),
                onTap: () => bukaHalaman(
                  context,
                  DetailArus(store: store, tabel: r.s('tabel'), id: r.n('id')),
                ),
              ),
          ],
        );
      },
    );
  }
}
