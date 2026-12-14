import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/database/app_database.dart';
import '../../core/database/skema.dart';
import '../../core/keuangan/hitung.dart';
import '../../core/security/pin_aplikasi.dart';
import '../../core/services/cadangan_lokal.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency.dart';
import '../../core/utils/whole_amount_input_formatter.dart';
import '../komponen.dart';
import '../kunci_aplikasi.dart';
import '../laporan/laporan.dart';
import '../pekerjaan/pekerjaan.dart' show DetailPekerjaan, statusPekerjaan;
import 'cadangan.dart';
import 'pangkas_foto.dart';

Future<Uint8List?> ambilFoto() async => (await ImagePicker().pickImage(
  source: ImageSource.gallery,
  maxWidth: 1400,
  maxHeight: 1400,
  imageQuality: 75,
))?.readAsBytes();

class Penyiapan extends StatelessWidget {
  const Penyiapan({
    super.key,
    required this.store,
    required this.organisasiAda,
  });
  final AppDatabase store;
  final bool organisasiAda;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pengaturan awal')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Icon(
          Icons.engineering_rounded,
          size: 72,
          color: Theme.of(context).colorScheme.primary,
        ),
        Text(
          'KasKita',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 16),
        const Text(
          'Siapkan nama organisasi dan buka buku pertama untuk mulai mencatat keuangan.',
        ),
        const SizedBox(height: 20),
        KartuBaris(
          leading: const CircleAvatar(child: Text('1')),
          title: const Text('Profil organisasi'),
          trailing: Icon(
            organisasiAda
                ? Icons.check_circle_rounded
                : Icons.chevron_right_rounded,
          ),
          onTap: () => bukaHalaman(context, FormOrganisasi(store: store)),
        ),
        KartuBaris(
          leading: const CircleAvatar(child: Text('2')),
          title: const Text('Buka buku pertama'),
          trailing: const Icon(Icons.chevron_right_rounded),
          enabled: organisasiAda,
          onTap: organisasiAda
              ? () => bukaHalaman(context, FormBuku(store: store))
              : null,
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.restore_rounded),
          label: const Text('Impor cadangan'),
          onPressed: () => bukaHalaman(context, Cadangan(store: store)),
        ),
      ],
    ),
  );
}

class FormOrganisasi extends StatefulWidget {
  const FormOrganisasi({super.key, required this.store, this.awal});
  final AppDatabase store;
  final Baris? awal;

  @override
  State<FormOrganisasi> createState() => _FormOrganisasiState();
}

class FotoOrganisasi extends StatelessWidget {
  const FotoOrganisasi({super.key, required this.foto, this.ukuran = 48});
  final Uint8List? foto;
  final double ukuran;

  @override
  Widget build(BuildContext context) {
    final logo = Image.asset('assets/kaskita.png', fit: BoxFit.cover);
    return SizedBox.square(
      dimension: ukuran,
      child: ClipOval(
        child: foto == null
            ? logo
            : Image.memory(
                foto!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => logo,
              ),
      ),
    );
  }
}

class _FormOrganisasiState extends State<FormOrganisasi> {
  late final data = (jsonDecode(widget.awal?.s('nilai') ?? '{}') as Map)
      .cast<String, Object?>();
  late String nama = data.s('nama').isEmpty ? 'Pemuda Masjid' : data.s('nama');
  late String alamat = data.s('alamat');
  late Uint8List? foto = widget.awal?['foto'] as Uint8List?;

  Future<void> _sesuaikan(Uint8List sumber) async {
    final baru = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(builder: (_) => PangkasFoto(foto: sumber)),
    );
    if (baru != null && mounted) setState(() => foto = baru);
  }

  @override
  Widget build(BuildContext context) => HalamanForm(
    judul: 'Profil organisasi',
    isi: (context) => Column(
      children: [
        BagianForm('Foto profil', [
          Center(child: FotoOrganisasi(foto: foto, ukuran: 80)),
          const SizedBox(height: 12),
          Center(
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.image_rounded),
                  label: Text(foto == null ? 'Pilih foto' : 'Ganti foto'),
                  onPressed: () async {
                    try {
                      final baru = await ambilFoto();
                      if (baru != null && mounted) await _sesuaikan(baru);
                    } catch (e) {
                      if (context.mounted) kabar(context, pesanError(e));
                    }
                  },
                ),
                if (foto != null)
                  TextButton(
                    onPressed: () => setState(() => foto = null),
                    child: const Text('Hapus foto'),
                  ),
              ],
            ),
          ),
        ]),
        BagianForm('Identitas organisasi', [
          kolom('Nama organisasi / masjid', nama, (v) => nama = v, wajib: true),
          kolom(
            'Alamat masjid (opsional)',
            alamat,
            (v) => alamat = v,
            baris: 2,
          ),
        ]),
      ],
    ),
    simpan: (_) async {
      await widget.store.simpanOrganisasi(nama, alamat, foto);
      return true;
    },
  );
}

class FormBuku extends StatefulWidget {
  const FormBuku({super.key, required this.store});
  final AppDatabase store;

  @override
  State<FormBuku> createState() => _FormBukuState();
}

class _FormBukuState extends State<FormBuku> {
  @override
  Widget build(BuildContext context) => DataView(
    store: widget.store,
    muat: () async {
      final sebelumnya = (await widget.store.baca(
        'SELECT * FROM periode_buku ORDER BY id DESC LIMIT 1',
      )).firstOrNull;
      if (sebelumnya == null) {
        return (null, const <Baris>[], const <int, int>{});
      }
      final id = sebelumnya.n('id');
      final ringkas = await widget.store.ringkasan(id);
      return (
        sebelumnya,
        await widget.store.danaPeriode(id),
        ringkas.dana.map((id, dana) => MapEntry(id, dana.saldo)),
      );
    },
    builder: (context, data) => _IsiBuku(
      store: widget.store,
      sebelumnya: data.$1,
      danaLama: data.$2,
      saldoBawaan: data.$3,
    ),
  );
}

class _IsiBuku extends StatefulWidget {
  const _IsiBuku({
    required this.store,
    this.sebelumnya,
    required this.danaLama,
    required this.saldoBawaan,
  });
  final AppDatabase store;
  final Baris? sebelumnya;
  final List<Baris> danaLama;
  final Map<int, int> saldoBawaan;

  @override
  State<_IsiBuku> createState() => _IsiBukuState();
}

class _IsiBukuState extends State<_IsiBuku> {
  String nama = '';
  late String tanggal = widget.store.hariIni;
  bool get _pertama => widget.sebelumnya == null;
  late final poinLama = widget.danaLama
      .where((d) => d.n('alokasi_aktif') == 1)
      .toList();
  late final namaDana = _pertama
      ? {...namaDanaBawaan}
      : {for (final d in poinLama) d.n('dana_id'): d.s('nama')};
  late final poin = _pertama
      ? {...danaBawaan}
      : {for (final d in poinLama) d.n('dana_id'): d.n('basis_poin')};
  late final terkunci = {
    if (_pertama) danaKegiatan,
    for (final d in poinLama)
      if (d.n('terkunci') != 0) d.n('dana_id'),
  };
  int _idBaru = -1;
  final saldo = <int, int>{};
  int? _totalUntukDibagi;
  int _versiIsian = 0;

  int get _total => jumlah(poin.values);

  Map<int, int> _pembagianSaldoLama(int total) {
    final urut = poin.keys.indexed.toList()
      ..sort((a, b) {
        final sisaA = (total * poin[a.$2]!) % 10000;
        final sisaB = (total * poin[b.$2]!) % 10000;
        return sisaA == sisaB ? a.$1.compareTo(b.$1) : sisaB.compareTo(sisaA);
      });
    final hasil = poin.map((id, p) => MapEntry(id, total * p ~/ 10000));
    final sisa = total - jumlah(hasil.values);
    for (final (_, id) in urut.take(sisa)) {
      hasil.update(id, (v) => v + 1);
    }
    return hasil;
  }

  void _bagiSaldoLama() {
    final hasil = _pembagianSaldoLama(_totalUntukDibagi!);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      saldo
        ..clear()
        ..addEntries(hasil.entries.where((e) => e.value > 0));
      _versiIsian++;
    });
  }

  String _teksPoin(int n) => n % 100 == 0
      ? '${n ~/ 100}'
      : '${n ~/ 100},${(n % 100).toString().padLeft(2, '0')}';

  int _bacaPoin(String s) {
    if (s.isEmpty) return 0;
    if (!RegExp(r'^\d{1,3}([,.]\d{0,2})?$').hasMatch(s)) return -1;
    final a = s.replaceAll('.', ',').split(',');
    final n =
        int.parse(a.first) * 100 +
        (a.length == 2 ? int.parse(a.last.padRight(2, '0')) : 0);
    return n <= 10000 ? n : -1;
  }

  @override
  Widget build(BuildContext context) => HalamanForm(
    judul: 'Buka buku',
    label: 'Buka buku',
    aksiTetap: true,
    bolehSimpan: () => _total == 10000,
    isi: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        kolom(
          'Nama periode',
          nama,
          (v) => nama = v,
          wajib: true,
          hint: 'Contoh: Januari–Desember 2026',
        ),
        pilihTanggal(
          context,
          'Tanggal buka',
          tanggal,
          (v) => setState(() => tanggal = v),
          min: widget.sebelumnya?.s('tanggal_tutup'),
          max: widget.store.hariIni,
        ),
        const SizedBox(height: 12),
        Text('Pembagian dana', style: Theme.of(context).textTheme.titleMedium),
        const Text(
          'Atur dana dan persentasenya. Total harus 100%. Jika dana dihapus, saldo lama tetap tersedia tanpa alokasi baru.',
        ),
        Text('Sisa persentase: ${_teksPoin(10000 - _total)}%'),
        if (_pertama)
          BagianForm('Saldo lama (opsional)', [
            const Text(
              'Isi langsung pada tiap dana atau masukkan total untuk dibagi. Jika hanya total yang diisi, saldo dibagi saat buku dibuka. Kosong berarti tidak ada saldo lama.',
            ),
            const SizedBox(height: 12),
            _kolomSaldo(
              'Total untuk dibagi',
              _totalUntukDibagi ?? 0,
              (v) => setState(() => _totalUntukDibagi = v),
            ),
            OutlinedButton(
              onPressed: _total == 10000 && (_totalUntukDibagi ?? 0) > 0
                  ? _bagiSaldoLama
                  : null,
              child: const Text('Bagi sesuai persen'),
            ),
            Text(
              'Saldo lama yang dicatat: ${formatRupiah(saldo.isEmpty ? _totalUntukDibagi ?? 0 : jumlah(saldo.values))}',
            ),
          ])
        else
          const Text(
            'Saldo lama tiap dana dibawa otomatis dari buku sebelumnya.',
          ),
        const SizedBox(height: 12),
        for (final (index, id) in poin.keys.toList().indexed)
          Card(
            key: ValueKey(id),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: kolom(
                          'Nama dana ${index + 1}',
                          namaDana[id]!,
                          (v) => namaDana[id] = v,
                          wajib: true,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Hapus dana ${index + 1}',
                        icon: const Icon(Icons.remove_circle_rounded),
                        onPressed: poin.length == 1
                            ? null
                            : () => setState(() {
                                poin.remove(id);
                                namaDana.remove(id);
                                terkunci.remove(id);
                                saldo.remove(id);
                              }),
                      ),
                    ],
                  ),
                  kolom(
                    'Persentase dana ${index + 1} (%)',
                    _teksPoin(poin[id]!),
                    (v) => setState(() => poin[id] = _bacaPoin(v)),
                    wajib: true,
                    tipe: const TextInputType.numberWithOptions(decimal: true),
                    formatter: [
                      TextInputFormatter.withFunction((lama, baru) {
                        final p = _bacaPoin(baru.text);
                        return p >= 0 && _total - poin[id]! + p <= 10000
                            ? baru
                            : lama;
                      }),
                    ],
                  ),
                  if (_pertama)
                    _kolomSaldo(
                      'Saldo lama',
                      saldo[id] ?? 0,
                      (v) => setState(() {
                        if (v == null) {
                          saldo.remove(id);
                        } else {
                          saldo[id] = v;
                        }
                      }),
                      key: ValueKey((id, _versiIsian)),
                    )
                  else
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Saldo lama: ${formatRupiah(widget.saldoBawaan[id] ?? 0)}',
                      ),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Baru bisa dipakai setelah tutup buku'),
                    value: terkunci.contains(id),
                    onChanged: (v) => setState(() {
                      if (v) {
                        terkunci.add(id);
                      } else {
                        terkunci.remove(id);
                      }
                    }),
                  ),
                ],
              ),
            ),
          ),
        OutlinedButton.icon(
          onPressed: () => setState(() {
            namaDana[_idBaru] = '';
            poin[_idBaru--] = 0;
          }),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Tambah dana'),
        ),
        Text('Total: ${_teksPoin(_total)}%'),
        if (!_pertama)
          for (final d in widget.danaLama)
            if (!poin.containsKey(d.n('dana_id')))
              KartuBaris(
                title: Text(d.s('nama')),
                subtitle: const Text('Saldo lama — tanpa alokasi baru'),
                trailing: TeksNominal(
                  formatRupiah(widget.saldoBawaan[d.n('dana_id')] ?? 0),
                ),
              ),
      ],
    ),
    simpan: (_) async {
      final total = _totalUntukDibagi;
      if (total != null && saldo.isNotEmpty && total != jumlah(saldo.values)) {
        throw StateError(
          'Jumlah saldo per dana harus sama dengan Total untuk dibagi. Sesuaikan jumlahnya atau kosongkan Total untuk dibagi.',
        );
      }
      await widget.store.bukaBuku(
        nama,
        tanggal,
        poin,
        namaDana,
        terkunci: terkunci,
        saldoAwalPerDana: total != null && saldo.isEmpty
            ? _pembagianSaldoLama(total)
            : saldo,
      );
      return true;
    },
  );
}

Widget _kolomSaldo(
  String label,
  int nilai,
  ValueChanged<int?> ubah, {
  Key? key,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: TextFormField(
    key: key,
    initialValue: nilai == 0 ? '' : formatRupiahInput(nilai),
    keyboardType: TextInputType.number,
    inputFormatters: const [WholeAmountInputFormatter()],
    decoration: InputDecoration(
      label: Text(label, maxLines: 2),
      prefixText: 'Rp ',
    ),
    onChanged: (teks) => ubah(parseWholeAmountInput(teks)),
    validator: (teks) {
      if ((teks ?? '').isEmpty) return null;
      final angka = parseWholeAmountInput(teks ?? '');
      return angka == null || angka < 0
          ? 'Isi nominal Rupiah yang valid.'
          : null;
    },
  ),
);

class _KoreksiSaldoAwal extends StatefulWidget {
  const _KoreksiSaldoAwal(
    this.store,
    this.periode,
    this.idSaldo,
    this.dana,
    this.bagian,
  );
  final AppDatabase store;
  final int periode;
  final int? idSaldo;
  final Map<int, String> dana;
  final Map<int, int> bagian;

  @override
  State<_KoreksiSaldoAwal> createState() => _KoreksiSaldoAwalState();
}

class _KoreksiSaldoAwalState extends State<_KoreksiSaldoAwal> {
  late final perDana = {...widget.bagian};
  String alasan = '';

  @override
  Widget build(BuildContext context) => HalamanForm(
    judul: widget.idSaldo == null ? 'Tambah saldo lama' : 'Koreksi saldo lama',
    label: 'Simpan koreksi',
    isi: (_) => Column(
      children: [
        for (final e in widget.dana.entries)
          _kolomSaldo(
            'Saldo lama — ${e.value}',
            perDana[e.key] ?? 0,
            (v) => perDana[e.key] = v ?? 0,
          ),
        kolom(
          'Alasan koreksi',
          alasan,
          (v) => alasan = v,
          wajib: true,
          baris: 2,
        ),
      ],
    ),
    simpan: (_) async {
      await widget.store.koreksiSaldoAwal(
        widget.periode,
        perDana,
        alasan,
        idSaldo: widget.idSaldo,
      );
      return true;
    },
  );
}

class Pengaturan extends StatelessWidget {
  const Pengaturan({super.key, required this.store, this.pin});
  final AppDatabase store;
  final PinAplikasi? pin;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pengaturan')),
    body: DataView(
      store: store,
      muat: () async => (
        (await store.baca('SELECT * FROM pengaturan WHERE kunci=?', [
              'organisasi',
            ])).firstOrNull ??
            <String, Object?>{},
        bacaTema(await store.bacaTema()),
      ),
      builder: (context, data) => ListView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        children: [
          const _JudulPengaturan('Organisasi dan tampilan'),
          KartuBaris(
            leading: const Icon(Icons.mosque_rounded),
            title: const Text('Profil organisasi'),
            onTap: () => bukaHalaman(
              context,
              FormOrganisasi(
                store: store,
                awal: data.$1.isEmpty ? null : data.$1,
              ),
            ),
          ),
          KartuBaris(
            leading: const Icon(Icons.brightness_6_rounded),
            title: const Text('Tema'),
            subtitle: Text(pilihanTema[data.$2]!),
            onTap: () async {
              final pilihan = await showDialog<ThemeMode>(
                context: context,
                builder: (context) => SimpleDialog(
                  title: const Text('Tema'),
                  children: [
                    for (final e in pilihanTema.entries)
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(context, e.key),
                        child: Text(e.value),
                      ),
                  ],
                ),
              );
              if (pilihan != null) await store.simpanTema(pilihan.name);
            },
          ),
          const _JudulPengaturan('Pembukuan'),
          KartuBaris(
            leading: const Icon(Icons.menu_book_rounded),
            title: const Text('Periode buku, dana dan persentase'),
            onTap: () => bukaHalaman(context, PeriodeBuku(store: store)),
          ),
          KartuBaris(
            leading: const Icon(Icons.category_rounded),
            title: const Text('Kategori pengeluaran'),
            onTap: () =>
                bukaHalaman(context, KategoriPengeluaran(store: store)),
          ),
          KartuBaris(
            leading: const Icon(Icons.history_rounded),
            title: const Text('Riwayat perubahan'),
            onTap: () => bukaHalaman(context, Audit(store: store)),
          ),
          const _JudulPengaturan('Data dan aplikasi'),
          if (pin case final p?)
            KartuBaris(
              leading: const Icon(Icons.lock_rounded),
              title: const Text('Kunci PIN'),
              onTap: () => bukaHalaman(context, PengaturanPin(pin: p)),
            ),
          KartuBaris(
            leading: const Icon(Icons.backup_rounded),
            title: const Text('Cadangan'),
            subtitle: const Text('Ekspor, kirim, atau impor data'),
            onTap: () => bukaHalaman(context, Cadangan(store: store)),
          ),
          KartuBaris(
            leading: const Icon(Icons.info_rounded),
            title: const Text('Tentang aplikasi'),
            onTap: () async {
              final info = await PackageInfo.fromPlatform();
              if (!context.mounted) return;
              showAboutDialog(
                context: context,
                applicationName: 'KasKita',
                applicationVersion: info.version,
                applicationIcon: const Icon(Icons.engineering_rounded),
                children: [
                  const Text(
                    'Pembukuan organisasi. Data tersimpan di perangkat ini.',
                  ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}

class _JudulPengaturan extends StatelessWidget {
  const _JudulPengaturan(this.judul);

  final String judul;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
    child: Semantics(
      header: true,
      child: Text(judul, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

class PeriodeBuku extends StatelessWidget {
  const PeriodeBuku({super.key, required this.store});
  final AppDatabase store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Periode buku')),
    body: DataView(
      store: store,
      muat: () => store.baca('SELECT * FROM periode_buku ORDER BY id DESC'),
      builder: (context, buku) => ListView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        children: [
          if (buku.isEmpty || buku.first.s('tanggal_tutup').isNotEmpty)
            KartuBaris(
              aksen: WarnaKartu.kas,
              ikon: Icons.add_rounded,
              title: const Text('Buka buku baru'),
              onTap: () => bukaHalaman(context, FormBuku(store: store)),
            ),
          for (final b in buku)
            KartuBaris(
              leading: Icon(
                b.s('tanggal_tutup').isEmpty
                    ? Icons.menu_book_rounded
                    : Icons.book_rounded,
              ),
              title: Text(b.s('nama')),
              subtitle: KeteranganBaris([
                'Dibuka ${tanggalTeks(b.s('tanggal_buka'))}',
                b.s('tanggal_tutup').isEmpty
                    ? 'Masih terbuka'
                    : 'Ditutup ${tanggalTeks(b.s('tanggal_tutup'))}',
              ]),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () =>
                  bukaHalaman(context, HasilBuku(store: store, buku: b)),
            ),
        ],
      ),
    ),
  );
}

class HasilBuku extends StatelessWidget {
  const HasilBuku({super.key, required this.store, required this.buku});
  final AppDatabase store;
  final Baris buku;

  @override
  Widget build(BuildContext context) => DataView(
    store: store,
    muat: () async {
      final id = buku.n('id');
      final b = (await store.baca(
        'SELECT *, id=(SELECT MIN(id) FROM periode_buku) buku_pertama FROM periode_buku WHERE id=?',
        [id],
      )).single;
      return (
        b,
        await store.ringkasan(id),
        await store.baca(
          'SELECT * FROM persentase_periode WHERE periode_id=? ORDER BY dana_id',
          [id],
        ),
        await store.piutang(
          periode: id,
          resmi: b.s('tanggal_tutup').isNotEmpty,
        ),
        await store.saldoAwalAktif(id),
        await store.saldoAwalDana(id),
        b.s('tanggal_tutup').isNotEmpty
            ? const <Baris>[]
            : await store.baca(
                "SELECT id,nama,pemberi FROM pekerjaan WHERE periode_id=? AND status='draf' ORDER BY tanggal,id",
                [id],
              ),
      );
    },
    builder: (context, data) {
      final (b, r, dana, piutang, saldoAwal, saldoAwalDana, berjalan) = data;
      final tutup = b.s('tanggal_tutup').isNotEmpty;
      return Scaffold(
        appBar: AppBar(
          title: Text(tutup ? 'Hasil tutup buku' : 'Pratinjau tutup buku'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            KartuBaris(
              aksen: WarnaKartu.kas,
              ikon: Icons.menu_book_rounded,
              title: Text(b.s('nama')),
              subtitle: Text(
                tutup
                    ? 'Ditutup ${tanggalTeks(b.s('tanggal_tutup'))}'
                    : 'Perkiraan hingga buku ditutup',
              ),
            ),
            if (berjalan.isNotEmpty) ...[
              BagianForm('Buku belum bisa ditutup', [
                const Text(
                  'Selesaikan atau batalkan pekerjaan yang masih berjalan sebelum tutup buku.',
                ),
              ]),
              for (final p in berjalan)
                KartuBaris(
                  ikon: Icons.engineering_rounded,
                  title: Text(p.s('nama')),
                  subtitle: Text(p.s('pemberi')),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => bukaHalaman(
                    context,
                    DetailPekerjaan(store: store, buku: b, id: p.n('id')),
                  ),
                ),
            ],
            for (final d in dana)
              KartuBaris(
                title: Text(d.s('nama')),
                subtitle: KeteranganBaris([
                  'Alokasi: ${formatRupiah(r.dana[d.n('dana_id')]!.alokasi)}',
                  'Pengeluaran: ${formatRupiah(r.dana[d.n('dana_id')]!.pengeluaran)}',
                ]),
                trailing: TeksNominal(
                  formatRupiah(r.dana[d.n('dana_id')]!.saldo),
                ),
              ),
            KartuBaris(
              title: const Text('Pemasukan tercatat'),
              trailing: TeksNominal(formatRupiah(r.tercatat)),
            ),
            KartuBaris(
              title: const Text('Uang kas nyata'),
              trailing: TeksNominal(formatRupiah(r.kas)),
            ),
            if (saldoAwal != null || (!tutup && b.n('buku_pertama') == 1))
              BagianForm('Saldo lama', [
                TeksNominal(formatRupiah(saldoAwal?.n('nominal') ?? 0)),
                for (final d in dana)
                  if (saldoAwalDana.containsKey(d.n('dana_id')))
                    Text(
                      '${d.s('nama')}: ${formatRupiah(saldoAwalDana[d.n('dana_id')]!)}',
                    ),
                if (!tutup)
                  TextButton(
                    onPressed: () => bukaHalaman(
                      context,
                      _KoreksiSaldoAwal(store, b.n('id'), saldoAwal?.n('id'), {
                        for (final d in dana)
                          if (d.n('alokasi_aktif') == 1)
                            d.n('dana_id'): d.s('nama'),
                      }, saldoAwalDana),
                    ),
                    child: Text(
                      saldoAwal == null
                          ? 'Tambah saldo lama'
                          : 'Koreksi saldo lama',
                    ),
                  ),
                if (!tutup && saldoAwal != null)
                  TextButton(
                    onPressed: () => batalkan(
                      context,
                      store,
                      'saldo_awal',
                      saldoAwal.n('id'),
                    ),
                    child: const Text('Batalkan saldo lama'),
                  ),
              ]),
            for (final e in rekapPiutang(piutang).entries)
              KartuBaris(
                title: Text(labelPiutang[e.key]!),
                trailing: TeksNominal(formatRupiah(e.value)),
              ),
            for (final p in piutang)
              KartuBaris(
                title: Text(p.s('pihak')),
                subtitle: Text(
                  p.s('jenis') == 'pinjaman'
                      ? 'Pinjaman'
                      : '${p.s('jenis') == 'upah' ? 'Upah' : 'Denda'}: ${p.s('nama')}',
                ),
                trailing: TeksNominal(formatRupiah(p.n('sisa'))),
              ),
            if (tutup)
              FilledButton.icon(
                icon: const Icon(Icons.picture_as_pdf_rounded),
                label: const Text('Buat PDF hasil tutup buku'),
                onPressed: () => bukaHalaman(
                  context,
                  Scaffold(
                    appBar: AppBar(title: const Text('PDF hasil tutup buku')),
                    body: Laporan(store: store, buku: [b]),
                  ),
                ),
              )
            else
              FilledButton.icon(
                icon: const Icon(Icons.lock_rounded),
                label: const Text('Tutup buku'),
                onPressed: !r.seimbang || berjalan.isNotEmpty
                    ? null
                    : () {
                        var tanggal = store.hariIni;
                        bukaHalaman(
                          context,
                          HalamanForm(
                            judul: 'Tutup buku',
                            label: 'Kunci dan tutup buku',
                            isi: (context) => StatefulBuilder(
                              builder: (context, ubah) => Column(
                                children: [
                                  const Text(
                                    'Hasil resmi tidak akan berubah. Piutang tetap bisa dibayar sesudah penutupan.',
                                  ),
                                  pilihTanggal(
                                    context,
                                    'Tanggal tutup',
                                    tanggal,
                                    (v) => ubah(() => tanggal = v),
                                    min: b.s('tanggal_buka'),
                                    max: store.hariIni,
                                  ),
                                ],
                              ),
                            ),
                            simpan: (context) async {
                              final tersimpan = await CadanganLokal(
                                store,
                              ).tutupBuku(b.n('id'), tanggal);
                              if (context.mounted) {
                                kabar(
                                  context,
                                  tersimpan
                                      ? 'Buku ditutup dan salinan di HP dibuat.'
                                      : 'Buku ditutup, tetapi salinan di HP gagal dibuat. Ekspor cadangan dari Pengaturan.',
                                );
                              }
                              return true;
                            },
                          ),
                        );
                      },
              ),
          ],
        ),
      );
    },
  );
}

class KategoriPengeluaran extends StatelessWidget {
  const KategoriPengeluaran({super.key, required this.store});
  final AppDatabase store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kategori pengeluaran')),
    body: DataView(
      store: store,
      muat: () async => (
        await store.baca(
          'SELECT k.*,d.nama dana FROM kategori_pengeluaran k JOIN dana d ON d.id=k.dana_id ORDER BY k.nama',
        ),
        await store.baca(
          'SELECT dana_id id,nama FROM persentase_periode WHERE periode_id=(SELECT MAX(id) FROM periode_buku) AND alokasi_aktif=1 ORDER BY dana_id',
        ),
      ),
      builder: (context, data) => ListView(
        children: [
          KartuBaris(
            leading: const Icon(Icons.add_rounded),
            title: const Text('Tambah kategori'),
            onTap: () => tambahKategori(context, store, data.$2),
          ),
          for (final k in data.$1)
            KartuBaris(title: Text(k.s('nama')), subtitle: Text(k.s('dana'))),
        ],
      ),
    ),
  );
}

Future<void> tambahKategori(
  BuildContext context,
  AppDatabase store,
  List<Baris> dana,
) async {
  String nama = '';
  final awal = dana.first.n('id');
  var danaId = awal;
  await bukaHalaman(
    context,
    HalamanForm(
      judul: 'Tambah kategori',
      isi: (_) => Column(
        children: [
          kolom('Nama kategori', '', (v) => nama = v, wajib: true),
          pilih('Sumber dana bawaan', danaId, {
            for (final d in dana) d.n('id'): d.s('nama'),
          }, (v) => danaId = v ?? awal),
        ],
      ),
      simpan: (_) async {
        await store.simpanKategori(nama, danaId);
        return true;
      },
    ),
  );
}

class Audit extends StatefulWidget {
  const Audit({super.key, required this.store});
  final AppDatabase store;
  @override
  State<Audit> createState() => _AuditState();
}

const labelTabel = {
  'anggota': 'Anggota',
  'periode_buku': 'Periode buku',
  'pekerjaan': 'Pekerjaan',
  'denda': 'Denda',
  'penerimaan_upah': 'Penerimaan upah',
  'pembayaran_denda': 'Pembayaran denda',
  'pengeluaran': 'Pengeluaran',
  'pemasukan_lain': 'Pemasukan lain',
  'saldo_awal': 'Saldo lama',
  'pemindahan_dana': 'Pindah dana',
  'penghapusan_piutang': 'Penghapusan piutang',
  'pinjaman': 'Pinjaman diberikan',
  'pengembalian_pinjaman': 'Pengembalian pinjaman',
};

class _AuditState extends State<Audit> {
  String _tabel = '';

  Baris _dataAudit(String teks) {
    if (teks.isEmpty) return const {};
    try {
      final data = jsonDecode(teks);
      return data is Map<String, dynamic> ? data : const {};
    } on FormatException {
      return const {};
    }
  }

  List<String> _isiAudit(
    Baris data,
    String tabel,
    Map<(String, int), String> nama,
    Map<(int, int), String> namaDanaBuku, {
    required int? idBuku,
    required Map<int, Baris> denda,
  }) {
    final buku = data['periode_id'] is int ? data.n('periode_id') : idBuku;
    String? namaDana(int id) =>
        (buku == null ? null : namaDanaBuku[(buku, id)]) ?? nama[('dana', id)];
    const teks = {
      'nama': 'Nama',
      'pemberi': 'Pemberi kerja',
      'nama_pekerjaan': 'Pekerjaan',
      'catatan': 'Catatan',
      'no_hp': 'Nomor HP',
      'alamat': 'Alamat',
      'alasan': 'Alasan',
      'alasan_batal': 'Alasan pembatalan',
    };
    const tanggal = {
      'tanggal': 'Tanggal',
      'tanggal_buka': 'Tanggal buka buku',
      'tanggal_tutup': 'Tanggal tutup buku',
    };
    const uang = {
      'nominal': 'Nominal',
      'tercatat': 'Pemasukan tercatat',
      'diterima': 'Penerimaan',
      'diterima_lama': 'Penerimaan dari buku sebelumnya',
      'kas': 'Uang kas nyata',
      'piutang': 'Piutang',
      'piutang_pinjaman': 'Pinjaman belum kembali',
      'pinjaman': 'Pinjaman diberikan',
      'pengembalian': 'Pengembalian pinjaman',
      'pengeluaran': 'Pengeluaran',
    };
    final relasi = {
      'periode_id': ('Buku', 'periode_buku'),
      'anggota_id': ('Anggota', 'anggota'),
      'pekerjaan_id': ('Pekerjaan', 'pekerjaan'),
      'kategori_id': ('Kategori', 'kategori_pengeluaran'),
      'kegiatan_id': ('Kegiatan', 'kegiatan'),
      'dana_id': ('Dana', 'dana'),
      'dari': ('Dari dana', 'dana'),
      'ke': ('Ke dana', 'dana'),
      'pinjaman_id': ('Peminjam', 'pinjaman'),
      if (tabel == 'penerimaan_upah' || data['jenis'] == 'upah')
        'sumber_id': ('Pekerjaan', 'pekerjaan'),
    };
    final tagihan = tabel == 'pembayaran_denda' || data['jenis'] == 'denda'
        ? denda[data.n('sumber_id')]
        : null;
    final peserta = <String, Map<int, String>>{};
    switch (data['peserta']) {
      case final Map perHari:
        for (final MapEntry(key: hari, value: anggota) in perHari.entries) {
          if (hari is! String || anggota is! Map) continue;
          peserta[hari] = {
            for (final e in anggota.entries)
              if (int.tryParse('${e.key}') case final int id)
                if (e.value is String) id: e.value as String,
          };
        }
      case final List daftar:
        for (final data in daftar) {
          if (data case {
            'tanggal': final String hari,
            'anggota_id': final int id,
            'hadir': final String status,
          }) {
            (peserta[hari] ??= {})[id] = status;
          }
        }
    }
    final hari = <String>{
      ...peserta.keys,
      if (data['hari'] case final List daftar)
        for (final data in daftar)
          if (data case {'tanggal': final String tanggal}) tanggal,
    }.toList()..sort();
    return [
      for (final e in teks.entries)
        if (data.s(e.key).isNotEmpty) '${e.value}: ${data.s(e.key)}',
      for (final e in tanggal.entries)
        if (!(tabel == 'anggota' && e.key == 'tanggal') &&
            data.s(e.key).isNotEmpty)
          '${e.value}: ${tanggalTeks(data.s(e.key))}',
      if (data.s('dibatalkan_at').isNotEmpty)
        'Waktu dibatalkan: ${waktuTeks(data.s('dibatalkan_at'))}',
      for (final e in relasi.entries)
        if (data[e.key] case final int id)
          if ((e.value.$2 == 'dana' ? namaDana(id) : nama[(e.value.$2, id)])
              case final String nilai)
            '${e.value.$1}: $nilai',
      if (tagihan != null) ...[
        'Anggota: ${tagihan.s('anggota')}',
        'Pekerjaan: ${tagihan.s('pekerjaan')}',
        'Pemberi kerja: ${tagihan.s('pemberi')}',
        'Hari kerja: ${tagihan.n('hari_ke') > 0 ? 'Hari ke-${tagihan.n('hari_ke')}, ' : ''}${tanggalTeks(tagihan.s('tanggal'))}',
      ],
      if (data['status'] case final String status)
        if (tabel == 'pekerjaan')
          'Status: ${statusPekerjaan(status)}'
        else if (status == 'aktif' || status == 'batal')
          'Status: ${status == 'aktif' ? 'Aktif' : 'Dibatalkan'}',
      if (data['aktif'] case final int aktif)
        'Status: ${aktif == 1 ? 'Aktif' : 'Nonaktif'}',
      if (tabel == 'periode_buku' && data.isNotEmpty)
        'Status: ${data['tanggal_tutup'] != null || data.containsKey('kas') ? 'Ditutup' : 'Terbuka'}',
      if (data['jenis'] == 'upah') 'Jenis: Piutang pemberi kerja',
      if (data['jenis'] == 'denda') 'Jenis: ${labelPiutang['denda']}',
      if (tabel == 'pemasukan_lain' && data.s('jenis').isNotEmpty)
        'Kategori: ${data.s('jenis')}',
      for (final e in uang.entries)
        if (data[e.key] case final int nominal)
          '${tabel == 'saldo_awal' && e.key == 'nominal' ? 'Total' : e.value}: ${formatRupiah(nominal)}',
      if (data['foto'] != null) 'Bukti foto: Tersimpan',
      if (data['per_dana'] case final List dana)
        for (final d in dana)
          if (d case {'nama': final String label, 'nominal': final int nominal})
            '$label: ${formatRupiah(nominal)}',
      if (data['dana'] case final Map dana)
        for (final MapEntry(:key, :value) in dana.entries)
          if (int.tryParse('$key') case final int id)
            if (value is Map<String, dynamic>) ...[
              value.s('nama').isNotEmpty
                  ? value.s('nama')
                  : namaDana(id) ?? 'Dana tidak ditemukan',
              if (value['awal'] case final int awal)
                'Saldo awal: ${formatRupiah(awal)}',
              if (value.containsKey('alokasi') || value.containsKey('masuk'))
                'Masuk: ${formatRupiah(value.n('alokasi') + value.n('masuk') + value.n('pengembalian'))}',
              if (value.containsKey('pengeluaran') ||
                  value.containsKey('keluar') ||
                  value.containsKey('penghapusan'))
                'Keluar: ${formatRupiah(value.n('pengeluaran') + value.n('keluar') + value.n('penghapusan') + value.n('pinjaman'))}',
              if (value['saldo'] case final int saldo)
                'Sisa: ${formatRupiah(saldo)}',
            ],
      for (final tanggal in hari) ...[
        'Hari kerja: ${tanggalTeks(tanggal)}',
        for (final e in (peserta[tanggal] ?? const <int, String>{}).entries)
          '${nama[('anggota', e.key)] ?? 'Anggota tidak ditemukan'}: ${switch (e.value) {
            'hadir' => 'Hadir',
            'tidakHadir' => 'Alpa',
            'izin' => 'Izin',
            'sakit' => 'Sakit',
            _ => 'Tidak tercatat',
          }}',
      ],
    ];
  }

  String _aksi(String aksi) => switch (aksi) {
    'buat' => 'Ditambahkan',
    'ubah' => 'Diubah',
    'batal' => 'Dibatalkan',
    'finalkan' => 'Tandai selesai',
    'buka buku' => 'Buku dibuka',
    'tutup buku' => 'Buku ditutup',
    'tambah saldo lama' => 'Saldo lama ditambahkan',
    'koreksi saldo lama' => 'Saldo lama dikoreksi',
    _ => 'Data diperbarui',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Riwayat perubahan')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: pilih('Jenis data', _tabel, {
            '': 'Semua jenis',
            ...labelTabel,
          }, (v) => setState(() => _tabel = v ?? '')),
        ),
        Expanded(
          child: DataView(
            store: widget.store,
            muat: () async => (
              await widget.store.baca(
                "SELECT * FROM log_audit WHERE (?='' OR tabel=?) ORDER BY id DESC",
                [_tabel, _tabel],
              ),
              await widget.store.baca('''
                SELECT 'anggota' jenis, id, nama FROM anggota
                UNION ALL SELECT 'pekerjaan', id, nama FROM pekerjaan
                UNION ALL SELECT 'kategori_pengeluaran', id, nama FROM kategori_pengeluaran
                UNION ALL SELECT 'kegiatan', id, nama FROM kegiatan
                UNION ALL SELECT 'periode_buku', id, nama FROM periode_buku
                UNION ALL SELECT 'dana', id, nama FROM dana
                UNION ALL SELECT 'pinjaman', id, nama FROM pinjaman
              '''),
              await widget.store.baca(
                'SELECT periode_id, dana_id, nama FROM persentase_periode',
              ),
              await widget.store.baca('''
                SELECT d.id, a.nama anggota, $namaPekerjaanDenda pekerjaan,
                  COALESCE(NULLIF(d.pemberi,''), 'Tidak tercatat') pemberi,
                  d.hari_ke, d.tanggal
                FROM denda d JOIN anggota a ON a.id=d.anggota_id
              '''),
            ),
            builder: (context, hasil) {
              final (data, relasi, dana, daftarDenda) = hasil;
              if (data.isEmpty) return daftarKosong('Belum ada perubahan.');
              final nama = {
                for (final r in relasi) (r.s('jenis'), r.n('id')): r.s('nama'),
                for (final r in daftarDenda)
                  ('denda', r.n('id')): r.s('anggota'),
              };
              final namaDanaBuku = {
                for (final r in dana)
                  (r.n('periode_id'), r.n('dana_id')): r.s('nama'),
              };
              final denda = {for (final r in daftarDenda) r.n('id'): r};
              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: data.length,
                itemBuilder: (context, i) {
                  final r = data[i];
                  final tabel = r.s('tabel');
                  final idBuku = tabel == 'periode_buku'
                      ? r.n('data_id')
                      : null;
                  final jenis = labelTabel[tabel] ?? 'Data';
                  final lama = _dataAudit(r.s('data_lama'));
                  final baru = _dataAudit(r.s('data_baru'));
                  final judul = [
                    baru.s('nama'),
                    lama.s('nama'),
                    nama[('pinjaman', baru.n('pinjaman_id'))] ?? '',
                    nama[(tabel, r.n('data_id'))] ?? '',
                  ].firstWhere((teks) => teks.isNotEmpty, orElse: () => jenis);
                  return KartuBaris(
                    aksen: warnaArus(tabel),
                    ikon: Icons.history_rounded,
                    title: Text(judul),
                    subtitle: KeteranganBaris([
                      if (judul != jenis) jenis,
                      _aksi(r.s('aksi')),
                      waktuTeks(r.s('waktu')),
                    ]),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Rincian perubahan'),
                        scrollable: true,
                        content: SizedBox(
                          width: 460,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                judul,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              if (r.s('alasan').isNotEmpty)
                                Text('Alasan: ${r.s('alasan')}'),
                              for (final (judul, isi) in [
                                for (final (label, data) in [
                                  ('Sebelum', lama),
                                  ('Sesudah', baru),
                                ])
                                  (
                                    label,
                                    _isiAudit(
                                      data,
                                      tabel,
                                      nama,
                                      namaDanaBuku,
                                      idBuku: idBuku,
                                      denda: denda,
                                    ),
                                  ),
                              ])
                                BagianForm(judul, [
                                  SelectableText(
                                    isi.isEmpty
                                        ? 'Tidak ada catatan.'
                                        : isi.join('\n'),
                                  ),
                                ]),
                            ],
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Tutup'),
                          ),
                        ],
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

class PengaturanPin extends StatefulWidget {
  const PengaturanPin({super.key, required this.pin});
  final PinAplikasi pin;
  @override
  State<PengaturanPin> createState() => _PengaturanPinState();
}

class _PengaturanPinState extends State<PengaturanPin> {
  final baru = TextEditingController();
  final ulang = TextEditingController();

  @override
  void dispose() {
    baru.dispose();
    ulang.dispose();
    super.dispose();
  }

  Future<bool> _periksa(BuildContext context) async =>
      !widget.pin.aktif ||
      await showDialog<bool>(
            context: context,
            builder: (_) => _KonfirmasiPin(pin: widget.pin),
          ) ==
          true;

  @override
  Widget build(BuildContext context) => HalamanForm(
    judul: 'Kunci PIN',
    isi: (_) => Column(
      children: [
        BagianForm(widget.pin.aktif ? 'PIN aktif' : 'PIN belum aktif', const [
          Text(
            'Gunakan PIN 6 angka untuk mengunci aplikasi saat dibuka kembali.',
          ),
        ]),
        BagianForm('Atur PIN baru', [
          KolomPin(controller: baru, label: 'PIN baru'),
          KolomPin(controller: ulang, label: 'Ulangi PIN baru'),
        ]),
      ],
    ),
    simpan: (context) async {
      if (baru.text != ulang.text) {
        throw StateError('Kedua PIN baru harus sama.');
      }
      final pinBaru = baru.text;
      if (!PinAplikasi.valid(pinBaru)) {
        throw const FormatException('PIN harus 6 angka.');
      }
      if (!await _periksa(context)) return false;
      await widget.pin.simpan(pinBaru);
      return true;
    },
    labelKedua: 'Nonaktifkan PIN',
    aksiKedua: widget.pin.aktif
        ? (context) async {
            if (!await _periksa(context)) return false;
            await widget.pin.hapus();
            return true;
          }
        : null,
  );
}

class _KonfirmasiPin extends StatefulWidget {
  const _KonfirmasiPin({required this.pin});

  final PinAplikasi pin;

  @override
  State<_KonfirmasiPin> createState() => _KonfirmasiPinState();
}

class _KonfirmasiPinState extends State<_KonfirmasiPin> {
  final _kode = TextEditingController();
  String? _pesan;
  bool _sibuk = false;

  @override
  void dispose() {
    _kode.dispose();
    super.dispose();
  }

  Future<void> _periksa() async {
    if (_sibuk) return;
    setState(() => _sibuk = true);
    try {
      final hasil = await widget.pin.cobaBuka(_kode.text);
      if (!mounted) return;
      if (hasil == HasilBukaPin.cocok) {
        Navigator.pop(context, true);
        return;
      }
      setState(
        () => _pesan = switch (hasil) {
          HasilBukaPin.tunggu =>
            'Terlalu banyak percobaan. Tunggu sebelum mencoba lagi.',
          HasilBukaPin.tidakLengkap => 'PIN harus 6 angka.',
          _ => 'PIN saat ini tidak cocok.',
        },
      );
    } catch (e) {
      if (mounted) setState(() => _pesan = pesanError(e));
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Masukkan PIN'),
    scrollable: true,
    content: KolomPin(
      controller: _kode,
      label: 'PIN saat ini',
      pesan: _pesan,
      aktif: !_sibuk,
      onSubmitted: _periksa,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: _sibuk ? null : _periksa,
        child: const Text('Konfirmasi'),
      ),
    ],
  );
}
