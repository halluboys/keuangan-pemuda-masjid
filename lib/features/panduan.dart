import 'package:flutter/material.dart';

import 'komponen.dart';

class PanduanSingkat extends StatelessWidget {
  const PanduanSingkat({super.key});

  static const langkah = [
    (
      'Buka buku',
      'Buka Pengaturan → Periode buku, dana dan persentase. Isi tanggal mulai, pembagian dana, dan saldo lama jika ada.',
    ),
    (
      'Catat pekerjaan dan absen',
      'Buka Pekerjaan dan ketuk +. Isi pemberi kerja dan upah. Catat absen tiap hari, lalu selesaikan pekerjaan.',
    ),
    (
      'Catat upah atau denda yang dibayar',
      'Buka Kas → Uang belum masuk. Pilih tagihan dan catat jumlah yang benar-benar diterima. Pembayarannya muncul di Uang masuk.',
    ),
    (
      'Catat pengeluaran atau pinjaman',
      'Buka Kas → Uang keluar. Pilih Pengeluaran atau Pinjaman diberikan, lalu ketuk +. Pinjaman bukan pengeluaran biasa; cicilannya dicatat dari Uang belum masuk.',
    ),
    (
      'Tutup buku',
      'Cocokkan uang kas dan periksa catatan. Buka Pengaturan → Periode buku, dana dan persentase untuk menutup buku. Tagihan yang tersisa dibawa ke buku berikutnya.',
    ),
    (
      'Simpan cadangan',
      'Buka Pengaturan → Cadangan → Ekspor ke Download. Simpan salinannya di luar HP agar data bisa dipulihkan atau dipindah ke HP pengurus baru.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Panduan singkat')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final (i, (judul, isi)) in langkah.indexed)
          BagianForm('${i + 1}. $judul', [Text(isi)]),
      ],
    ),
  );
}
