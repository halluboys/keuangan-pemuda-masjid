part of 'kas.dart';

String _statusPinjaman(Baris p) => p.s('status') == 'batal'
    ? 'Dibatalkan'
    : switch (p.n('dibayar')) {
        0 => 'Belum dibayar',
        final dibayar when dibayar == p.n('nominal') => 'Lunas',
        _ => 'Dicicil',
      };

Map<int, String> _identitasPeminjam(List<Baris> anggota) {
  String nama(Baris a) => a.s('nama').trim().toLowerCase();
  final jumlah = <String, int>{};
  for (final a in anggota) {
    jumlah.update(nama(a), (n) => n + 1, ifAbsent: () => 1);
  }
  final rincian = rincianPemilihAnggota(anggota);
  return {
    for (final a in anggota)
      if (jumlah[nama(a)]! > 1) a.n('id'): rincian[a.n('id')]!,
  };
}

class DaftarPinjaman extends StatelessWidget {
  const DaftarPinjaman({super.key, required this.store});
  final AppDatabase store;

  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: store.daftarPinjaman,
    builder: (context, hasil) => hasil.isEmpty
        ? daftarKosong('Belum ada pinjaman yang dicatat.')
        : ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            children: [
              for (final p in hasil)
                KartuBaris(
                  warnaPenuh: true,
                  aksen: WarnaKartu.pinjaman,
                  title: Text(p.s('nama')),
                  subtitle: KeteranganBaris([
                    tanggalTeks(p.s('tanggal')),
                    _statusPinjaman(p),
                    if (p.s('status') != 'batal')
                      ..._rincianSisa(p, 'pinjaman', dibayar: p.n('dibayar')),
                  ]),
                  trailing: p.s('status') == 'batal'
                      ? nilaiDenganPanah(formatRupiah(p.n('nominal')))
                      : const Icon(Icons.chevron_right_rounded, size: 19),
                  onTap: () => bukaHalaman(
                    context,
                    DetailPinjaman(store: store, id: p.n('id')),
                  ),
                ),
            ],
          ),
  );
}

class FormPinjaman extends StatefulWidget {
  const FormPinjaman({super.key, required this.store, required this.buku});
  final AppDatabase store;
  final Baris buku;

  @override
  State<FormPinjaman> createState() => _FormPinjamanState();
}

class _FormPinjamanState extends State<FormPinjaman> {
  late final _data = _muat();
  int? dana;
  int anggota = 0;
  int nominal = 0;
  String nama = '';
  String catatan = '';
  late String tanggal = widget.store.hariIni;

  Future<(List<Baris>, List<Baris>)> _muat() async => (
    await widget.store.danaPeriode(widget.buku.n('id')),
    await widget.store.baca(
      'SELECT id,nama,no_hp FROM anggota ORDER BY nama COLLATE NOCASE,id',
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _data,
    builder: (context, snapshot) {
      if (!snapshot.hasData) {
        return Scaffold(
          appBar: AppBar(title: const Text('Catat pinjaman')),
          body: snapshot.hasError
              ? daftarKosong(pesanError(snapshot.error!))
              : const Center(child: CircularProgressIndicator()),
        );
      }
      final (daftarDana, daftarAnggota) = snapshot.requireData;
      final rincian = _identitasPeminjam(daftarAnggota);
      return HalamanForm(
        judul: 'Catat pinjaman',
        isi: (context) => BagianForm(
          'Rincian pinjaman',
          [
            if (daftarAnggota.isNotEmpty)
              pilih('Peminjam', anggota, {
                0: 'Ketik nama peminjam',
                for (final a in daftarAnggota)
                  a.n('id'): rincian.containsKey(a.n('id'))
                      ? "${rincian[a.n('id')]} · ${a.s('nama')}"
                      : a.s('nama'),
              }, (v) => setState(() => anggota = v ?? 0)),
            if (anggota == 0)
              KeyedSubtree(
                key: const ValueKey('nama-peminjam'),
                child: kolom(
                  'Nama peminjam',
                  nama,
                  (v) => nama = v,
                  wajib: true,
                ),
              ),
            KeyedSubtree(
              key: const ValueKey('nominal-pinjaman'),
              child: kolom(
                'Nominal',
                nominal == 0 ? '' : formatRupiahInput(nominal),
                (v) => nominal = parseWholeAmountInput(v) ?? 0,
                nominal: true,
                wajib: true,
              ),
            ),
            pilihTanggal(
              context,
              'Tanggal',
              tanggal,
              (v) => setState(() => tanggal = v),
              min: widget.buku.s('tanggal_buka'),
              max: widget.store.hariIni,
            ),
            pilih('Sumber dana', dana, {
              for (final d in daftarDana) d.n('id'): d.s('nama'),
            }, (v) => setState(() => dana = v)),
            kolom('Catatan', '', (v) => catatan = v, baris: 2),
          ],
          petunjuk:
              'Uang keluar dari kas dan dicatat sebagai piutang, bukan pengeluaran.',
        ),
        simpan: (context) async {
          final sumber = dana;
          if (sumber == null) throw StateError('Pilih sumber dana.');
          final periode = widget.buku.n('id');
          final saldo = await widget.store.ringkasan(periode);
          if (!context.mounted ||
              !await cekNominal(context, nominal, [
                if (nominal > saldo.kas)
                  'Uang kas nyata tidak cukup (${formatRupiah(saldo.kas)} tersedia).',
                if (nominal > saldo.dana[sumber]!.saldo)
                  'Nominal melebihi saldo dana (${formatRupiah(saldo.dana[sumber]!.saldo)}).',
              ])) {
            return false;
          }
          await widget.store.catatPinjaman(
            periode: periode,
            nama: nama,
            anggota: anggota == 0 ? null : anggota,
            dana: sumber,
            tanggal: tanggal,
            nominal: nominal,
            catatan: catatan,
          );
          return true;
        },
      );
    },
  );
}

class DetailPinjaman extends StatelessWidget {
  const DetailPinjaman({super.key, required this.store, required this.id});
  final AppDatabase store;
  final int id;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Rincian pinjaman')),
    body: DataView(
      store: store,
      muat: () async {
        final p = (await store.daftarPinjaman(id: id)).single;
        return (
          p,
          await store.bukuAktif(),
          await store.baca(
            'SELECT * FROM pengembalian_pinjaman WHERE pinjaman_id=? ORDER BY tanggal DESC,id DESC',
            [id],
          ),
          await store.awalCicilan(p.s('tanggal')),
          p['anggota_id'] == null
              ? null
              : _identitasPeminjam(await muatIdentitasAnggota(store))[p.n(
                  'anggota_id',
                )],
        );
      },
      builder: (context, data) {
        final (p, buku, cicilan, awalCicilan, identitas) = data;
        final batal = p.s('status') == 'batal';
        final sisa = p.n('nominal') - p.n('dibayar');
        final warna = Theme.of(context).colorScheme;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            KartuBaris(
              warnaPenuh: true,
              aksen: WarnaKartu.pinjaman,
              title: Text(p.s('nama')),
              subtitle: Text(
                formatRupiah(p.n('nominal')),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              trailing: TandaStatus(_statusPinjaman(p)),
            ),
            BagianForm('Rincian pinjaman', [
              if (identitas != null)
                _NilaiDetail('Identitas anggota', identitas),
              _NilaiDetail('Tanggal', tanggalTeks(p.s('tanggal'))),
              _NilaiDetail('Sumber dana', p.s('dana')),
              if (p.s('catatan').isNotEmpty)
                _NilaiDetail('Catatan', p.s('catatan')),
              if (batal)
                _NilaiDetail(
                  'Alasan pembatalan',
                  p.s('alasan_batal'),
                  warna: warna.error,
                )
              else ...[
                _NilaiDetail('Sudah kembali', formatRupiah(p.n('dibayar'))),
                _NilaiDetail('Sisa pinjaman', formatRupiah(sisa)),
              ],
            ]),
            if (!batal && sisa > 0)
              FilledButton.icon(
                onPressed: () => bukaHalaman(
                  context,
                  _FormCicilan(
                    store: store,
                    id: id,
                    sisa: sisa,
                    awal: awalCicilan,
                  ),
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Catat cicilan'),
              ),
            if (cicilan.isNotEmpty)
              BagianForm('Riwayat pengembalian', [
                for (final c in cicilan)
                  KartuBaris(
                    warnaPenuh: true,
                    aksen: WarnaKartu.pemasukan,
                    title: Text(tanggalTeks(c.s('tanggal'))),
                    subtitle: c.s('status') == 'batal'
                        ? const Text('Dibatalkan')
                        : null,
                    trailing: nilaiDenganPanah(formatRupiah(c.n('nominal'))),
                    onTap: () => bukaHalaman(
                      context,
                      DetailArus(
                        store: store,
                        tabel: 'pengembalian_pinjaman',
                        id: c.n('id'),
                      ),
                    ),
                  ),
              ]),
            if (!batal &&
                p.n('periode_id') == buku?.n('id') &&
                p.n('dibayar') == 0)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: warna.error,
                  side: BorderSide(color: warna.error),
                ),
                onPressed: () => batalkan(context, store, 'pinjaman', id),
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Batalkan transaksi'),
              ),
          ],
        );
      },
    ),
  );
}

class _FormCicilan extends StatefulWidget {
  const _FormCicilan({
    required this.store,
    required this.id,
    required this.sisa,
    required this.awal,
  });
  final AppDatabase store;
  final int id, sisa;
  final String awal;

  @override
  State<_FormCicilan> createState() => _FormCicilanState();
}

class _FormCicilanState extends State<_FormCicilan> {
  late int nominal = widget.sisa;
  late String tanggal = widget.store.hariIni;

  @override
  Widget build(BuildContext context) => HalamanForm(
    judul: 'Catat cicilan',
    isi: (context) => BagianForm('Pengembalian pinjaman', [
      Text('Sisa pinjaman: ${formatRupiah(widget.sisa)}'),
      const SizedBox(height: 12),
      kolom(
        'Nominal',
        formatRupiahInput(widget.sisa),
        (v) => nominal = parseWholeAmountInput(v) ?? 0,
        nominal: true,
        wajib: true,
      ),
      pilihTanggal(
        context,
        'Tanggal',
        tanggal,
        (v) => setState(() => tanggal = v),
        min: widget.awal,
        max: widget.store.hariIni,
      ),
    ]),
    simpan: (context) async {
      if (nominal > widget.sisa) {
        throw StateError('Nominal melebihi sisa pinjaman.');
      }
      if (!await cekNominal(context, nominal)) return false;
      await widget.store.cicilPinjaman(widget.id, tanggal, nominal);
      return true;
    },
  );
}
