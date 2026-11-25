import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/database/app_database.dart';
import '../../core/services/cache_cadangan.dart';
import '../../core/services/cadangan_lokal.dart';
import '../komponen.dart';

class Cadangan extends StatefulWidget {
  const Cadangan({super.key, required this.store});
  final AppDatabase store;

  @override
  State<Cadangan> createState() => _CadanganState();
}

class _CadanganState extends State<Cadangan> {
  bool sibuk = false;
  AppDatabase get store => widget.store;
  late final lokal = CadanganLokal(store);

  Future<void> jalankan(Future<void> Function() aksi) async {
    if (sibuk) return;
    setState(() => sibuk = true);
    try {
      await aksi();
    } catch (e) {
      if (mounted) kabar(context, pesanError(e));
    } finally {
      if (mounted) setState(() => sibuk = false);
    }
  }

  Future<void> ekspor({required bool bagikan}) async {
    final izin = await konfirmasi(
      context,
      bagikan ? 'Kirim cadangan' : 'Ekspor cadangan',
      'File tidak dienkripsi dan tidak dilindungi PIN. '
      'Simpan di akun pribadi atau kirim hanya ke penerima tepercaya.',
      tombol: bagikan ? 'Buka menu berbagi' : 'Pilih lokasi simpan',
    );
    if (!izin || !mounted) return;
    await bersihkanCacheCadangan();
    final waktu = DateTime.now()
        .toUtc()
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(':', '-');
    final dir = await (await getTemporaryDirectory()).createTemp('cadangan-');
    final acak = p.basename(dir.path).substring('cadangan-'.length);
    final nama = 'Cadangan_Pemuda_Masjid_${waktu}Z_$acak.db';
    final file = File(p.join(dir.path, nama));
    try {
      await store.cadangkan(file.path);
      if (!mounted) return;
      if (bagikan) {
        final hasil = await Share.shareXFiles([
          XFile(file.path, mimeType: 'application/octet-stream'),
        ], subject: 'Cadangan Pemuda Masjid');
        if (hasil.status == ShareResultStatus.dismissed || !mounted) return;
        final tersimpan = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Sudah tersimpan di Drive/WhatsApp?'),
            content: const Text(
              'Pilih Ya hanya jika file sudah tersimpan atau terkirim ke tujuan.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Belum'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Ya'),
              ),
            ],
          ),
        );
        if (tersimpan != true) return;
      } else {
        final hasil = await FilePicker.platform.saveFile(
          fileName: nama,
          initialDirectory: Platform.isAndroid
              ? 'content://com.android.providers.downloads.documents/root/downloads'
              : null,
          bytes: await file.readAsBytes(),
        );
        if (hasil == null) return;
      }
      await store.tandaiEksporCadangan();
      if (!mounted) return;
      kabar(
        context,
        bagikan
            ? 'Cadangan di luar HP dicatat.'
            : 'Cadangan berhasil disimpan. Salin juga ke luar HP.',
      );
    } finally {
      await dir.delete(recursive: true);
    }
  }

  Future<void> pilihImpor() async {
    final pilihan = await FilePicker.platform.pickFiles(type: FileType.any);
    if (!mounted || pilihan == null) return;
    final file = pilihan.files.single;
    final path = file.path;
    if (path != null) await impor(path, file.name);
  }

  Future<void> impor(String path, String nama) async {
    final berhasil = await lokal.pulihkan(
      path,
      konfirmasi: () async =>
          mounted &&
          await konfirmasi(
            context,
            'Ganti data di HP ini?',
            '$nama sudah diperiksa. Isi pembukuan saat ini akan diganti, '
                'tetapi salinannya akan disimpan otomatis sebelum impor. PIN tidak berubah.',
            tombol: 'Impor dan ganti data',
          ),
    );
    if (berhasil && mounted) kabar(context, 'Cadangan berhasil diimpor.');
  }

  Future<List<(JenisCadanganLokal, File)>> salinanLokal() async {
    final hasil = <(JenisCadanganLokal, File)>[];
    for (final jenis in JenisCadanganLokal.values) {
      for (final file in await lokal.daftar(jenis)) {
        hasil.add((jenis, file));
      }
    }
    return hasil;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Cadangan')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Simpan salinan di luar HP',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'File .db mencakup pembukuan, anggota, foto dan pengaturan. '
              'File tidak dienkripsi dan tidak dilindungi PIN.',
            ),
          ),
          FutureBuilder<String>(
            future: store.cadanganTerakhir(),
            builder: (context, snapshot) {
              final tanggal = snapshot.data;
              if (tanggal == null) return const SizedBox.shrink();
              final usia = store.usiaCadangan(tanggal);
              final perlu = store.perluCadangan(tanggal);
              return Card(
                child: ListTile(
                  leading: Icon(
                    perlu ? Icons.warning_rounded : Icons.backup_rounded,
                  ),
                  title: Text(switch (usia) {
                    null => 'Belum ada ekspor cadangan tercatat',
                    <= 0 => 'Ekspor cadangan terakhir: hari ini',
                    _ => 'Ekspor cadangan terakhir: $usia hari lalu',
                  }),
                  subtitle: perlu
                      ? const Text('Simpan salinan baru di luar HP.')
                      : null,
                ),
              );
            },
          ),
          if (sibuk) const LinearProgressIndicator(),
          const SizedBox(height: 16),
          Text(
            'Ekspor dan impor',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          KartuBaris(
            leading: const Icon(Icons.download_rounded),
            title: const Text('Ekspor ke Download'),
            subtitle: const Text(
              'Simpan file .db ke HP atau pilih lokasi lain',
            ),
            onTap: sibuk ? null : () => jalankan(() => ekspor(bagikan: false)),
          ),
          KartuBaris(
            leading: const Icon(Icons.share_rounded),
            title: const Text('Kirim cadangan'),
            subtitle: const Text(
              'Bagikan ke Google Drive, WhatsApp, atau email',
            ),
            onTap: sibuk ? null : () => jalankan(() => ekspor(bagikan: true)),
          ),
          KartuBaris(
            leading: const Icon(Icons.upload_file_rounded),
            title: const Text('Impor cadangan'),
            subtitle: const Text('Pilih file dari HP atau penyimpanan awan'),
            onTap: sibuk ? null : () => jalankan(pilihImpor),
          ),
          const Divider(height: 32),
          Text(
            'Cadangan otomatis',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const KartuBaris(
            leading: Icon(Icons.cloud_rounded),
            title: Text('Cadangan otomatis Android'),
            subtitle: Text(
              'Aktifkan cadangan Google dan kunci layar di pengaturan Android. '
              'Gunakan akun Google yang sama saat menyiapkan HP baru. '
              'PIN aplikasi perlu dibuat kembali di HP baru.',
            ),
          ),
          const KartuBaris(
            leading: Icon(Icons.history_rounded),
            title: Text('Salinan otomatis di HP ini'),
            subtitle: Text(
              'Dibuat saat tutup buku dan sebelum impor. '
              'Salinan ini tidak melindungi data jika HP hilang atau rusak.',
            ),
          ),
          FutureBuilder(
            future: salinanLokal(),
            builder: (context, data) => Column(
              children: [
                for (final (jenis, file)
                    in data.data ?? const <(JenisCadanganLokal, File)>[])
                  KartuBaris(
                    leading: const Icon(Icons.restore_rounded),
                    title: Text(
                      jenis == JenisCadanganLokal.tutupBuku
                          ? 'Pulihkan salinan tutup buku'
                          : 'Pulihkan salinan sebelum impor',
                    ),
                    subtitle: Text(p.basename(file.path)),
                    onTap: sibuk
                        ? null
                        : () => jalankan(
                            () => impor(file.path, p.basename(file.path)),
                          ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
