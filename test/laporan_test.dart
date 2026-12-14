import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pemudamasjid/core/database/app_database.dart';
import 'package:pemudamasjid/core/database/skema.dart';
import 'package:pemudamasjid/core/keuangan/hitung.dart';
import 'package:pemudamasjid/core/services/data_laporan.dart';
import 'package:pemudamasjid/core/services/laporan_pdf.dart';
import 'package:pemudamasjid/core/theme/warna_keuangan.dart';
import 'package:pemudamasjid/core/utils/rincian_denda.dart';
import 'package:pdf/pdf.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('id_ID'));

  test('PDF buku dan rentang merinci uang masuk dan saldo yang sama', () async {
    final hariIni = DateTime(2026, 11, 29);
    final store = AppDatabase(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
      sekarang: () => hariIni,
    );
    addTearDown(() async {
      await store.close();
      store.dispose();
    });
    await store.simpanOrganisasi('Pemuda Masjid BT', '', null);
    final periode = await store.bukaBuku(
      'Januari - Desember',
      '2026-01-01',
      {danaKegiatan: 4000, danaSosial: 2000, danaKas: 2000, 0: 2000},
      {
        danaKegiatan: 'Dana Kegiatan & Liburan',
        danaSosial: 'Dana Sosial',
        danaKas: 'Kas Pemuda',
        0: 'Masjid',
      },
    );
    final anggota = <String, int>{
      for (final nama in [
        'Agung',
        'Iman',
        'Ahmad',
        'Aldi',
        'Arif',
        'Bagas',
        'Bima',
        'Dimas',
        'Fahri',
        'Farhan',
        'Fikri',
        'Hasan',
        'Ilham',
        'Iqbal',
        'Naufal',
        'Rafi',
        'Rizky',
        'Yusuf',
      ])
        nama: await store.simpanAnggota({
          'nama': nama,
          'tanggal': '2026-01-01',
          'aktif': 1,
        }),
    };
    final pekerjaan = await store.simpanPekerjaan(
      {'nama': 'Macul lahan', 'pemberi': 'Pak To', 'nominal': 30000000},
      {
        '2026-11-14': {
          for (final e in anggota.entries)
            e.value: e.key == 'Agung' ? Kehadiran.tidakHadir : Kehadiran.hadir,
        },
      },
      finalkan: true,
    );
    final denda = (await store.baca(
      'SELECT id FROM denda WHERE pekerjaan_id=? AND anggota_id=?',
      [pekerjaan, anggota['Agung']],
    )).single.n('id');
    await store.terima('upah', pekerjaan, '2026-11-15', 15000000);
    await store.terima('denda', denda, '2026-11-16', 500000);
    final kategori = await store.simpanKategori('Perlengkapan', danaKas);
    await store.catatKas('pengeluaran', {
      'nama': 'Pembelian perlengkapan kegiatan',
      'kategori_id': kategori,
      'dana_id': danaKas,
      'tanggal': '2026-11-17',
      'nominal': 1500000,
    });
    await store.catatPinjaman(
      periode: periode,
      nama: '',
      anggota: anggota['Iman'],
      dana: danaKas,
      tanggal: '2026-11-18',
      nominal: 100000,
      catatan: 'Talangan anggota',
    );
    final buku = (await store.bukuAktif())!;
    Future<DataLaporan> laporan(Baris? periode) => muatLaporan(store, (
      buku: periode,
      dari: '2026-01-01',
      sampai: '2026-11-29',
      label: 'Januari - Desember',
      pekerjaan: null,
      kategori: null,
      dana: null,
      kegiatan: null,
    ));
    for (final periode in [buku, null]) {
      final data = await laporan(periode);
      expect(uangMasukPdf(data), [
        (
          jenis: 'Upah borongan',
          seharusnya: 30000000,
          diterima: 15000000,
          belum: 15000000,
        ),
        (jenis: 'Denda', seharusnya: 1764706, diterima: 500000, belum: 1264706),
        (jenis: 'Pemasukan lain', seharusnya: 0, diterima: 0, belum: 0),
        (
          jenis: 'Total',
          seharusnya: 31764706,
          diterima: 15500000,
          belum: 16264706,
        ),
      ]);
      expect(ringkasanSaldoPdf(data), (
        saldoAkhir: 30264706,
        piutang: 16364706,
        selisih: 0,
      ));
      expect(data.ringkas.kas, 13900000);
      final dana = rekapPerDanaPdf(data);
      expect(dana.last.sisa, 30164706);
      for (final r in dana) {
        expect(r.tersedia - r.terpakai, r.sisa);
      }
      final pdf = await buatPdfGlobal(
        data,
        JenisLaporan.global,
        hariIni: hariIni,
      );
      expect(ascii.decode(pdf.bytes.take(4).toList()), '%PDF');
    }

    for (final (nama, pemberi, upah, bayar, mulai, alpa, izin, sakit) in [
      (
        'Macul kebun singkong',
        'Bu Rina',
        8000000,
        8000000,
        3,
        'Aldi',
        'Arif',
        'Bagas',
      ),
      (
        'Macul lahan sayur',
        'Pak Joko',
        12000000,
        6000000,
        7,
        'Bima',
        'Dimas',
        'Fahri',
      ),
      (
        'Macul kebun jagung',
        'Bu Sari',
        16000000,
        0,
        10,
        'Farhan',
        'Fikri',
        'Hasan',
      ),
    ]) {
      final kerja = await store.simpanPekerjaan(
        {'nama': nama, 'pemberi': pemberi, 'nominal': upah},
        {
          for (var hari = mulai; hari <= mulai + 1; hari++)
            '2026-11-${hari.toString().padLeft(2, '0')}': {
              for (final e in anggota.entries)
                e.value: switch (e.key) {
                  _ when e.key == sakit => Kehadiran.sakit,
                  _ when e.key == alpa && hari == mulai => Kehadiran.tidakHadir,
                  _ when e.key == izin && hari != mulai => Kehadiran.izin,
                  _ => Kehadiran.hadir,
                },
            },
        },
        finalkan: true,
      );
      if (bayar > 0) await store.terima('upah', kerja, '2026-11-19', bayar);
      final tagihan = (await store.baca(
        'SELECT id, nominal FROM denda WHERE pekerjaan_id=? AND anggota_id=?',
        [kerja, anggota[alpa]],
      )).single;
      if (pemberi == 'Bu Rina' || pemberi == 'Pak Joko') {
        await store.terima(
          'denda',
          tagihan.n('id'),
          '2026-11-20',
          pemberi == 'Bu Rina' ? tagihan.n('nominal') : 125000,
        );
      }
    }
    for (final (nama, jenis, nominal) in [
      ('Donasi warga', 'Sumbangan', 2500000),
      ('Hasil bazar makanan', 'Usaha', 1250000),
      ('Iuran agenda pemuda', 'Iuran', 750000),
    ]) {
      await store.catatKas('pemasukan_lain', {
        'nama': nama,
        'jenis': jenis,
        'tanggal': '2026-11-21',
        'nominal': nominal,
      });
    }
    final duplikat = await store.catatKas('pemasukan_lain', {
      'nama': 'Duplikat donasi warga',
      'jenis': 'Sumbangan',
      'tanggal': '2026-11-21',
      'nominal': 2500000,
    });
    await store.batalkan(
      'pemasukan_lain',
      duplikat,
      'Donasi tercatat dua kali',
    );

    final danaMasjid = (await store.danaPeriode(
      periode,
    )).singleWhere((d) => d.s('nama') == 'Masjid').n('id');
    for (final (nama, namaKategori, kegiatan, dana, nominal) in [
      ('Sewa tenda dan kursi', 'Sewa', 'Bazar pemuda', danaKegiatan, 1200000),
      ('Paket sembako warga', 'Sembako', 'Jumat berbagi', danaSosial, 600000),
      (
        'Perbaikan lampu teras',
        'Perawatan',
        'Kerja bakti masjid',
        danaMasjid,
        450000,
      ),
    ]) {
      await store.catatKas('pengeluaran', {
        'nama': nama,
        'kategori_id': await store.simpanKategori(namaKategori, dana),
        'dana_id': dana,
        'kegiatan': kegiatan,
        'tanggal': '2026-11-22',
        'nominal': nominal,
      });
    }
    await store.catatKas('pemindahan_dana', {
      'dari': danaKas,
      'ke': danaSosial,
      'alasan': 'Tambahan dana Jumat berbagi',
      'tanggal': '2026-11-23',
      'nominal': 300000,
    });
    for (final (nama, nominal, kembali) in [
      ('Naufal', 400000, 400000),
      ('Rafi', 650000, 250000),
    ]) {
      final pinjaman = await store.catatPinjaman(
        periode: periode,
        nama: '',
        anggota: anggota[nama],
        dana: danaKas,
        tanggal: '2026-11-24',
        nominal: nominal,
        catatan: 'Talangan anggota',
      );
      await store.cicilPinjaman(pinjaman, '2026-11-26', kembali);
    }

    for (final periode in [buku, null]) {
      final data = await laporan(periode);
      expect(data.pekerjaan.map((r) => r.n('hari')), [2, 2, 2, 1]);
      expect(data.denda.length, 7);
      expect(data.pemasukan.length, 3);
      expect(data.pengeluaran.length, 4);
      expect(data.pinjamanDiberikan, 1150000);
      expect(data.pengembalianPinjaman, 650000);
      expect(data.penerimaanPekerjaan, [
        (
          jenis: 'Upah borongan',
          seharusnya: 66000000,
          diterima: 29000000,
          belum: 37000000,
        ),
        (
          jenis: 'Denda anggota',
          seharusnya: 4014706,
          diterima: 875000,
          belum: 3139706,
        ),
      ]);
      final rekapAgung = data.rekapDendaAnggota(anggota['Agung']!);
      expect(rekapAgung.adaDenda, isTrue);
      expect(rekapAgung.rincian, {
        'Sisa sebelumnya': 0,
        'Denda baru': 1764706,
        'Sudah dibayar': 500000,
        'Dihapus': 0,
        'Belum masuk': 1264706,
      });
      expect(data.rekapDendaAnggota(anggota['Ahmad']!).adaDenda, isFalse);
      final pemasukan = uangMasukPdf(data);
      expect(pemasukan.last, (
        jenis: 'Total',
        seharusnya: 74514706,
        diterima: 34375000,
        belum: 40139706,
      ));
      expect(
        data.uangOrganisasiAwal +
            pemasukan.last.seharusnya -
            data.biaya -
            data.piutangDihapus,
        ringkasanSaldoPdf(data).saldoAkhir,
      );
      expect(
        pemasukan.map((r) => r.jenis),
        isNot(contains('Pengembalian pinjaman')),
      );
      expect(data.pinjamanPerOrang, [
        (nama: 'Iman', awal: 0, dipinjam: 100000, kembali: 0, sisa: 100000),
        (nama: 'Naufal', awal: 0, dipinjam: 400000, kembali: 400000, sisa: 0),
        (
          nama: 'Rafi',
          awal: 0,
          dipinjam: 650000,
          kembali: 250000,
          sisa: 400000,
        ),
      ]);
      expect(
        pemasukan.last.diterima +
            data.pengembalianPinjaman -
            data.biaya -
            data.pinjamanDiberikan,
        data.ringkas.kas,
      );
      expect(ringkasanKasPdf(data), (diterima: 34375000, selisih: 0));
      expect(ringkasanSaldoPdf(data), (
        saldoAkhir: 70764706,
        piutang: 40639706,
        selisih: 0,
      ));
      expect(data.ringkas.kas, 30125000);
      expect(data.sisaMenurutJenis, {
        'upah': 37000000,
        'denda': 3139706,
        'pinjaman': 500000,
      });
      final dendaBelumLunas = data.piutang.where(
        (p) => p.s('jenis') == 'denda',
      );
      expect(
        dendaBelumLunas.map((p) => p.s('pihak')),
        unorderedEquals(['Agung', 'Arif', 'Bima', 'Dimas', 'Farhan', 'Fikri']),
      );
      expect(dendaBelumLunas.every((p) => p.n('sisa') > 0), isTrue);
      final rekapAnggota = rekapAnggotaPdf(data);
      expect(rekapAnggota.map((r) => r[1]), unorderedEquals(anggota.keys));
      expect(rekapAnggota.singleWhere((r) => r[1] == 'Ahmad').skip(2), [
        'Rp 0',
        'Rp 0',
        'Rp 0',
        'Rp 0',
        'Rp 0',
        'Tidak ada denda',
      ]);
      expect(rekapAnggota.singleWhere((r) => r[1] == 'Aldi').last, 'Lunas');
      expect(rekapAnggota.singleWhere((r) => r[1] == 'Agung').last, 'Belum');
      final dana = rekapPerDanaPdf(data);
      expect(dana.last.sisa, 70264706);
      expect(dana.last.dapat, 74514706);
      expect(dana.last.dipakai, 3750000);
      expect(dana.last.pinjaman, 500000);
      expect(dana.last.pindah, 0);
      expect(dana.last.belum, 40139706);
      expect(dana.last.kas, 30125000);
      final danaLain = dana.where((r) => r.dana != null);
      expect(jumlah(danaLain.map((r) => r.kas)), dana.last.kas);
      expect(jumlah(danaLain.map((r) => r.belum)), dana.last.belum);
      expect(dana.singleWhere((r) => r.dana == danaKas).kas, 4575000);
      for (final r in dana) {
        expect(r.terpakai, greaterThan(0));
        expect(r.tersedia - r.terpakai, r.sisa);
        expect(
          r.lama + r.dapat - r.dipakai + r.pindah - r.pinjaman - r.dihapus,
          r.sisa,
        );
        expect(r.sisa - r.belum, r.kas);
      }
      expect(data.ringkas.dana[danaSosial]!.masuk, 300000);
      expect(data.ringkas.dana[danaKas]!.keluar, 300000);
      final pdf = await buatPdfGlobal(
        data,
        JenisLaporan.global,
        hariIni: hariIni,
      );
      expect(ascii.decode(pdf.bytes.take(4).toList()), '%PDF');
      final keluaran = Platform.environment['KASKITA_CONTOH_PDF_DIR'];
      if (keluaran != null) {
        final jenis = periode == null ? 'Rentang' : 'Buku';
        await File(
          '$keluaran/Contoh Laporan KasKita - $jenis.pdf',
        ).writeAsBytes(pdf.bytes);
      }
    }

    final data = await laporan(buku);
    final dataKegiatan = await muatLaporan(store, (
      buku: buku,
      dari: data.filter.dari,
      sampai: data.filter.sampai,
      label: data.filter.label,
      pekerjaan: null,
      kategori: null,
      dana: danaSosial,
      kegiatan: data.pengeluaran
          .singleWhere((r) => r.s('kegiatan') == 'Jumat berbagi')
          .n('kegiatan_id'),
    ));
    expect(dataKegiatan.biaya, 600000);
    expect(dataKegiatan.pengeluaran.single.s('nama'), 'Paket sembako warga');
    final keluaran = Platform.environment['KASKITA_CONTOH_LAIN_DIR'];
    Future<void> periksaPdf(String nama, Future<BerkasPdf> hasil) async {
      final pdf = await hasil;
      expect(ascii.decode(pdf.bytes.take(4).toList()), '%PDF');
      if (keluaran != null) {
        await File('$keluaran/$nama.pdf').writeAsBytes(pdf.bytes);
      }
    }

    for (final nama in ['Agung', 'Ahmad']) {
      await periksaPdf(
        'anggota-${nama.toLowerCase()}',
        buatPdfAnggota(
          store,
          data,
          data.anggota.singleWhere((r) => r.n('id') == anggota[nama]),
        ),
      );
    }
    await periksaPdf(
      'pekerjaan',
      buatPdfGlobal(data, JenisLaporan.pekerjaan, hariIni: hariIni),
    );
    await periksaPdf(
      'pengeluaran',
      buatPdfGlobal(data, JenisLaporan.pengeluaran, hariIni: hariIni),
    );
    await periksaPdf(
      'kegiatan',
      buatPdfGlobal(dataKegiatan, JenisLaporan.pengeluaran, hariIni: hariIni),
    );
  });

  test('tanggal pada PDF mengikuti buku atau rentang yang dipilih', () {
    FilterLaporan filter(Baris? buku) => (
      buku: buku,
      dari: '2026-11-25',
      sampai: '2026-11-27',
      label: 'Label lama',
      pekerjaan: null,
      kategori: null,
      dana: null,
      kegiatan: null,
    );
    final hariIni = DateTime(2028, 2, 2);
    final buku = {'nama': 'Buku kegiatan', 'tanggal_buka': '2027-01-10'};
    expect(
      rentangPdf(filter({...buku, 'tanggal_tutup': '2027-12-22'}), hariIni),
      '10 Januari 2027 – 22 Desember 2027',
    );
    expect(
      rentangPdf(filter(buku), hariIni),
      '10 Januari 2027 – 2 Februari 2028',
    );
    expect(
      rentangPdf(filter(null), hariIni),
      '25 November 2026 – 27 November 2026',
    );
  });

  test(
    'kas PDF memisahkan pinjaman dan cicilan dari pemasukan dan pengeluaran',
    () async {
      final store = AppDatabase(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        sekarang: () => DateTime(2026, 10, 10),
      );
      addTearDown(() async {
        await store.close();
        store.dispose();
      });
      final id = await store.bukaBuku(
        'Buku kas',
        '2026-10-01',
        danaBawaan,
        namaDanaBawaan,
        saldoAwalPerDana: {danaKas: 500000},
      );
      final pinjaman = await store.catatPinjaman(
        periode: id,
        nama: 'Rina',
        dana: danaKas,
        tanggal: '2026-10-02',
        nominal: 200000,
        catatan: '',
      );
      await store.cicilPinjaman(pinjaman, '2026-10-03', 75000);
      final buku = (await store.bukuAktif())!;
      Future<DataLaporan> laporan(Baris? periode, String dari) =>
          muatLaporan(store, (
            buku: periode,
            dari: dari,
            sampai: '2026-10-03',
            label: 'Oktober',
            pekerjaan: null,
            kategori: null,
            dana: null,
            kegiatan: null,
          ));
      for (final (periode, dari, diberikan) in [
        (buku, '2026-10-01', 200000),
        (null, '2026-10-01', 200000),
        (null, '2026-10-03', 0),
      ]) {
        final data = await laporan(periode, dari);
        expect(
          (data.pinjamanDiberikan, data.pengembalianPinjaman),
          (diberikan, 75000),
        );
        expect((data.tercatat, data.biaya, data.ringkas.kas), (0, 0, 375000));
        expect(data.sisaMenurutJenis['pinjaman'], 125000);
        expect(ringkasanKasPdf(data), (diterima: 0, selisih: 0));
        expect(
          data.kasAwal +
              data.saldoAwal +
              uangMasukPdf(data).last.diterima -
              diberikan +
              data.pengembalianPinjaman,
          data.ringkas.kas,
        );
        expect(data.pinjamanPerOrang.single, (
          nama: 'Rina',
          awal: 200000 - diberikan,
          dipinjam: diberikan,
          kembali: 75000,
          sisa: 125000,
        ));
        expect(data.uangOrganisasiAwal, 500000);
        expect(data.rekapSaldoDana.last, (
          nama: 'Total',
          lama: 500000,
          masuk: 75000,
          keluar: 200000,
          sisa: 375000,
        ));
        final rekap = rekapPerDanaPdf(data);
        expect(rekap.map((r) => r.poin), [4000, 3000, 3000, 10000]);
        expect(rekap.singleWhere((r) => r.dana == danaKas).lainnya, -125000);
        expect(rekap.last.sisa, 375000);
        expect(ringkasanSaldoPdf(data), (
          saldoAkhir: 500000,
          piutang: 125000,
          selisih: 0,
        ));
        expect(data.saldoBawaan?.kas, periode == null ? null : 500000);
        expect(
          (await buatPdfGlobal(data, JenisLaporan.global)).bytes,
          isNotEmpty,
        );
      }
      await store.tutupBuku(id, '2026-10-03');
      await expectLater(
        store.cicilPinjaman(pinjaman, '2026-10-02', 25000),
        throwsStateError,
      );
      final jeda = await store.cicilPinjaman(pinjaman, '2026-10-04', 25000);
      Future<Object?> periodeCicilan() async => (await store.baca(
        'SELECT periode_id FROM pengembalian_pinjaman WHERE id=?',
        [jeda],
      )).single['periode_id'];
      expect(await periodeCicilan(), isNull);
      expect(await store.kasSetelahTutup(id), 25000);
      expect((await store.mutasiKas(id)).last.n('perubahan'), 25000);
      expect((await store.piutang(periode: id)).single.n('sisa'), 100000);
      expect(
        (await store.piutang(periode: id, resmi: true)).single.n('sisa'),
        125000,
      );
      Future<void> cekRentangJeda() async {
        final laporan = await muatLaporan(store, (
          buku: null,
          dari: '2026-10-04',
          sampai: '2026-10-04',
          label: 'Jeda buku',
          pekerjaan: null,
          kategori: null,
          dana: null,
          kegiatan: null,
        ));
        expect(laporan.ringkas.kas, 400000);
        expect(laporan.ringkas.dana[danaKas]!.saldo, 400000);
        expect(laporan.pengembalianPinjaman, 25000);
        expect(ringkasanKasPdf(laporan).selisih, 0);
      }

      await cekRentangJeda();
      final baru = await store.bukaBuku(
        'Buku kedua',
        '2026-10-05',
        danaBawaan,
        {...namaDanaBawaan, danaKas: 'Kas baru'},
      );
      expect(await periodeCicilan(), baru);
      await cekRentangJeda();
      final kedua = await muatLaporan(store, (
        buku: await store.bukuAktif(),
        dari: '2026-10-05',
        sampai: '2026-10-10',
        label: 'Buku kedua',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      ));
      final bawaan = kedua.saldoBawaan!;
      expect(bawaan.bukuSebelumnya, 'Buku kas');
      expect(bawaan.dana.singleWhere((d) => d.id == danaKas), (
        id: danaKas,
        nama: 'Kas Pemuda',
        nominal: 375000,
      ));
      expect(bawaan.piutang['pinjaman'], 125000);
      expect(kedua.sisaMenurutJenis['pinjaman'], 100000);
      expect(kedua.kasAwal, 400000);
      expect(kedua.pengembalianPinjaman, 0);
      expect(ringkasanKasPdf(kedua).selisih, 0);
      expect(ringkasanSaldoPdf(kedua), (
        saldoAkhir: 500000,
        piutang: 100000,
        selisih: 0,
      ));
      final total = rekapPerDanaPdf(kedua).last;
      expect(
        (total.lama, total.sisa - total.lama, total.sisa),
        (375000, 25000, 400000),
      );
    },
  );

  test(
    'rekap saldo gabungan tidak menambahkan saldo awal ke pemasukan',
    () async {
      final hari = '2026-10-10';
      final store = AppDatabase(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        sekarang: () => DateTime.parse(hari),
      );
      addTearDown(() async {
        await store.close();
        store.dispose();
      });
      final pertama = await store.bukaBuku(
        'Pertama',
        '2026-10-01',
        danaBawaan,
        namaDanaBawaan,
        saldoAwalPerDana: {1: 120, 2: 90, 3: 90},
      );
      await store.tutupBuku(pertama, '2026-10-03');
      await store.bukaBuku('Kedua', '2026-10-04', danaBawaan, namaDanaBawaan);
      await store.catatKas('pemasukan_lain', {
        'nama': 'Sumbangan',
        'jenis': 'Sumbangan',
        'tanggal': hari,
        'nominal': 50,
      });
      final buku = (await store.bukuAktif())!;
      final laporan = await muatLaporan(store, (
        buku: buku,
        dari: buku.s('tanggal_buka'),
        sampai: hari,
        label: 'Kedua',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      ));
      expect(
        (laporan.kasAwal, laporan.saldoAwal, laporan.tercatat),
        (300, 0, 50),
      );
      expect(laporan.sudahDiterima, 50);
      expect(laporan.ringkas.kas, 350);
      expect(laporan.rekapSaldoDana.last, (
        nama: 'Total',
        lama: 300,
        masuk: 50,
        keluar: 0,
        sisa: 350,
      ));
      expect(
        (
          laporan.totalDana.awal,
          laporan.totalDana.alokasi,
          laporan.totalDana.saldo,
        ),
        (300, 50, 350),
      );
      expect(
        (await buatPdfGlobal(laporan, JenisLaporan.global)).bytes,
        isNotEmpty,
      );
      final rentang = await muatLaporan(store, (
        buku: null,
        dari: '2026-10-01',
        sampai: hari,
        label: 'Oktober',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      ));
      expect(
        (rentang.kasAwal, rentang.saldoAwal, rentang.tercatat),
        (0, 300, 50),
      );
      expect(ringkasanKasPdf(rentang), (diterima: 50, selisih: 0));
    },
  );

  test('PDF dengan nama anggota sama tetap berbeda saat dibagikan', () {
    final pdf = [
      for (final (i, nama) in [
        'Laporan Ahmad Tahun 2027.pdf',
        'Laporan Ahmad Tahun 2027.pdf',
        'Laporan Ahmad Tahun 2027 (2).pdf',
        'Laporan Ahmad Tahun 2027.pdf',
      ].indexed)
        (nama: nama, bytes: Uint8List.fromList([i])),
    ];
    final berbagi = berkasPdfUntukDibagikan(pdf);
    expect(berbagi.map((berkas) => berkas.nama), [
      'Laporan Ahmad Tahun 2027.pdf',
      'Laporan Ahmad Tahun 2027 (3).pdf',
      'Laporan Ahmad Tahun 2027 (2).pdf',
      'Laporan Ahmad Tahun 2027 (4).pdf',
    ]);
    expect(berbagi.map((berkas) => berkas.bytes.single), [0, 1, 2, 3]);
  });

  test(
    'laporan hari kedua menunjukkan denda hari itu dan tidak mencatat upah borongan dua kali',
    () async {
      final store = AppDatabase(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        sekarang: () => DateTime(2026, 10, 10),
      );
      addTearDown(() async {
        await store.close();
        store.dispose();
      });
      final id = await store.bukaBuku(
        'Buku lima dana',
        '2026-10-01',
        {1: 4000, 2: 2000, 3: 1000, -1: 2000, -2: 1000},
        {1: 'A', 2: 'B', 3: 'C', -1: 'D', -2: 'E'},
        terkunci: {-1, -2},
      );
      final anggota = [
        for (var i = 0; i < 20; i++)
          await store.simpanAnggota({
            'nama': 'Anggota ${i + 1}',
            'aktif': 1,
            'tanggal': '2026-10-01',
          }),
      ];
      final borongan = {
        'nama': 'Macul',
        'nominal': 2000000,
        'pemberi': 'Pak Amir',
      };
      Map<int, Kehadiran> kehadiran(int hadir) => {
        for (final (i, id) in anggota.indexed)
          id: i < hadir ? Kehadiran.hadir : Kehadiran.tidakHadir,
      };
      await expectLater(
        store.simpanPekerjaan(borongan, {
          '2026-10-03': kehadiran(15),
          '2026-10-06': kehadiran(0),
        }, finalkan: true),
        throwsStateError,
      );
      final pekerjaan = await store.simpanPekerjaan(borongan, {
        '2026-10-03': kehadiran(15),
        '2026-10-06': kehadiran(19),
      }, finalkan: true);
      await store.simpanPekerjaan(
        borongan,
        {
          '2026-10-03': {
            ...kehadiran(15),
            anggota[15]: Kehadiran.izin,
            anggota[16]: Kehadiran.sakit,
          },
          '2026-10-06': kehadiran(19),
        },
        id: pekerjaan,
        finalkan: true,
        alasan: 'Perbaiki status izin dan sakit',
      );
      final denda = await store.baca(
        "SELECT id,tanggal,nominal FROM denda WHERE anggota_id=? AND status='aktif' ORDER BY tanggal",
        [anggota.last],
      );
      expect(denda.map((d) => (d.s('tanggal'), d.n('nominal'))), [
        ('2026-10-03', 66667),
        ('2026-10-06', 52632),
      ]);
      await expectLater(
        store.terima('denda', denda.last.n('id'), '2026-10-05', 100),
        throwsStateError,
      );
      await store.terima('upah', pekerjaan, '2026-10-04', 1000000);
      await expectLater(store.tutupBuku(id, '2026-10-05'), throwsStateError);
      expect(
        (await store.saldoPada('2026-10-05')).tercatat,
        2000000 + 4 * 66667,
      );
      final data = await muatLaporan(store, (
        buku: null,
        dari: '2026-10-06',
        sampai: '2026-10-06',
        label: 'Hari kedua',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      ));
      expect(data.dana, hasLength(5));
      expect(data.upah, 0);
      expect(data.upahPekerjaan, 2000000);
      expect(data.penerimaanPekerjaan.first, (
        jenis: 'Upah borongan',
        seharusnya: 2000000,
        diterima: 1000000,
        belum: 1000000,
      ));
      expect(data.pekerjaan.single.s('pemberi'), 'Pak Amir');
      expect(data.pekerjaan.single.n('id'), pekerjaan);
      expect(data.denda.single.n('nominal'), 52632);
      final rincian = data.denda.single;
      expect(rincian.s('nama'), 'Macul');
      expect(pemberiDenda(rincian), 'Pemberi kerja: Pak Amir');
      expect(rincian.n('hari_ke'), 2);
      expect(rincian.s('tanggal'), '2026-10-06');
      expect(sebabDenda(rincian), 'Kehadiran: Alpa');
      expect(
        caraHitungDenda(rincian),
        'Rp 2.000.000 ÷ 2 hari ÷ 19 hadir = Rp 52.632',
      );
      expect(
        caraHitungDenda({...rincian, 'nominal': 50000}),
        'Nominal sesuai catatan: Rp 50.000.',
      );
      expect(data.hariKerja.single.n('hadir'), 19);
      expect(data.hariKerja.single.n('denda'), 52632);
      expect(data.sisaMenurutJenis, {'upah': 1000000, 'denda': 319300});
      expect(jumlah(data.sisaMenurutJenis.values), data.ringkas.piutang);
      expect(data.rekapDendaAnggota(anggota.last).rincian.values, [
        66667,
        52632,
        0,
        0,
        119299,
      ]);
      expect(data.ringkas.seimbang, isTrue);
      final pdf = await buatPdfGlobal(data, JenisLaporan.global);
      expect(pdf.bytes, isNotEmpty);
      expect(
        (await buatPdfGlobal(data, JenisLaporan.pekerjaan)).bytes,
        isNotEmpty,
      );
    },
  );

  test(
    'borongan Rp3 juta: denda terkunci per hari dan cocok di laporan',
    () async {
      final store = AppDatabase(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        sekarang: () => DateTime(2026, 10, 10),
      );
      addTearDown(() async {
        await store.close();
        store.dispose();
      });
      final buku = await store.bukaBuku(
        'Oktober',
        '2026-10-01',
        danaBawaan,
        namaDanaBawaan,
      );
      final anggota = [
        for (var i = 1; i <= 20; i++)
          await store.simpanAnggota({
            'nama': 'Anggota $i',
            'tanggal': '2026-10-01',
            'aktif': 1,
          }),
      ];
      Map<int, Kehadiran> kehadiran(int hadir) => {
        for (final (i, id) in anggota.indexed)
          id: i < hadir ? Kehadiran.hadir : Kehadiran.tidakHadir,
      };
      const borongan = {
        'nama': 'Macul',
        'nominal': 3000000,
        'pemberi': 'Pak Kon',
      };
      const pertama = '2026-10-02', kedua = '2026-10-03', ketiga = '2026-10-04';
      final hari2 = {...kehadiran(18), anggota[18]: Kehadiran.izin};
      final hari3 = {
        ...kehadiran(16),
        anggota[16]: Kehadiran.sakit,
        anggota[17]: Kehadiran.izin,
      };
      final pekerjaan = await store.simpanPekerjaan(borongan, {
        pertama: kehadiran(19),
      });
      await store.simpanHariDraf(pekerjaan, kedua, hari2);
      await store.simpanHariDraf(pekerjaan, ketiga, kehadiran(0));
      await expectLater(store.selesaikanDraf(pekerjaan), throwsStateError);
      expect(await store.baca('SELECT id FROM denda'), isEmpty);
      expect(await store.piutang(), isEmpty);
      await store.simpanHariDraf(pekerjaan, ketiga, hari3, tanggalAwal: ketiga);
      await store.selesaikanDraf(pekerjaan);
      await expectLater(store.selesaikanDraf(pekerjaan), throwsStateError);
      await expectLater(
        store.simpanHariDraf(
          pekerjaan,
          ketiga,
          kehadiran(17),
          tanggalAwal: ketiga,
        ),
        throwsStateError,
      );
      await expectLater(
        store.simpanPekerjaan(
          borongan,
          {pertama: kehadiran(19)},
          id: pekerjaan,
          alasan: 'Buka ulang',
        ),
        throwsStateError,
      );
      final denda = await store.baca(
        'SELECT * FROM denda ORDER BY tanggal, anggota_id',
      );
      expect(
        denda.map((r) => (r.s('tanggal'), r.n('anggota_id'), r.n('nominal'))),
        [
          (pertama, anggota[19], 52632),
          (kedua, anggota[18], 55556),
          (kedua, anggota[19], 55556),
          (ketiga, anggota[17], 62500),
          (ketiga, anggota[18], 62500),
          (ketiga, anggota[19], 62500),
        ],
      );
      expect(rekapPiutang(await store.piutang()), {
        'upah': 3000000,
        'denda': 351244,
      });
      await store.terima('denda', denda.last.n('id'), ketiga, 50000);
      expect(rekapPiutang(await store.piutang()), {
        'upah': 3000000,
        'denda': 301244,
      });
      await store.tutupBuku(buku, '2026-10-05');
      final data = await muatLaporan(store, (
        buku: (await store.baca('SELECT * FROM periode_buku WHERE id=?', [
          buku,
        ])).single,
        dari: '2026-10-01',
        sampai: '2026-10-05',
        label: 'Oktober',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      ));
      expect(data.upah, 3000000);
      expect(data.totalDenda, 351244);
      expect(data.hariKerja.map((r) => (r.n('hadir'), r.n('denda'))), [
        (19, 52632),
        (18, 111112),
        (16, 187500),
      ]);
      expect(data.sisaMenurutJenis, {'upah': 3000000, 'denda': 301244});
      expect(data.ringkas.piutang, 3301244);
      expect(data.totalDana.alokasi, 3351244);
      expect(data.rekapDendaAnggota(anggota.last).rincian.values, [
        0,
        170688,
        50000,
        0,
        120688,
      ]);
      expect(
        riwayatAnggota(
          store,
          anggota.last,
          data.filter,
        ).then((rows) => rows.map((r) => r.n('denda')).toList()),
        completion([52632, 55556, 62500]),
      );
      final pdf = await buatPdfAnggota(
        store,
        data,
        data.anggota.singleWhere((r) => r.n('id') == anggota.last),
      );
      expect(pdf.nama, 'Laporan Anggota 20 Oktober.pdf');
      expect(ascii.decode(pdf.bytes.take(4).toList()), '%PDF');
      final merah = PdfColor.fromInt(WarnaKeuangan.pengeluaran);
      final rgb = [
        merah.red,
        merah.green,
        merah.blue,
      ].map((nilai) => nilai.toStringAsFixed(5)).join(' ');
      final stream = RegExp(
        r'/Filter\s*/FlateDecode\s*/Length\s+(\d+)\s*>>\s*stream\n',
      );
      final isiPdf = latin1.decode(pdf.bytes);
      final operatorMerah = stream.allMatches(isiPdf).expand((m) {
        final panjang = int.parse(m.group(1)!);
        final isi = latin1.decode(
          zlib.decode(pdf.bytes.sublist(m.end, m.end + panjang)),
        );
        return '$rgb rg'.allMatches(isi);
      });
      // Satu angka ringkasan, tiga angka rincian harian, dan catatan.
      expect(operatorMerah.length, 5);
    },
  );

  test(
    'PDF resmi dan PDF anggota tetap melaporkan piutang pada saat buku ditutup',
    () async {
      final store = AppDatabase(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        sekarang: () => DateTime(2026, 10, 10),
      );
      addTearDown(() async {
        await store.close();
        store.dispose();
      });
      final id = await store.bukaBuku(
        'Oktober',
        '2026-10-01',
        danaBawaan,
        namaDanaBawaan,
      );
      await store.simpanOrganisasi('Pemuda Masjid Uji', '', null);
      final a = await store.simpanAnggota({
        'nama': 'Ali',
        'aktif': 1,
        'tanggal': '2026-10-01',
      });
      final b = await store.simpanAnggota({
        'nama': 'Budi',
        'aktif': 1,
        'tanggal': '2026-10-01',
      });
      final kerja = await store.simpanPekerjaan(
        {
          'nama': 'Macul',
          'jenis': 'Pertanian',
          'pemberi': 'Pak Amir',
          'tanggal': '2026-10-03',
          'nominal': 2000000,
        },
        {
          '2026-10-03': {a: Kehadiran.hadir, b: Kehadiran.tidakHadir},
        },
        finalkan: true,
      );
      await store.terima('upah', kerja, '2026-10-03', 2000000);
      await store.tutupBuku(id, '2026-10-04');
      await store.simpanAnggota({
        'nama': 'Budi',
        'aktif': 1,
        'tanggal': '2026-10-05',
      });
      await store.bukaBuku(
        'Buku baru',
        '2026-10-05',
        danaBawaan,
        namaDanaBawaan,
      );
      final d = (await store.baca('SELECT id FROM denda')).single.n('id');
      await store.terima('denda', d, '2026-10-09', 2000000);
      final buku = (await store.baca('SELECT * FROM periode_buku WHERE id=?', [
        id,
      ])).single;
      final data = await muatLaporan(store, (
        buku: buku,
        dari: '2026-10-01',
        sampai: '2026-10-04',
        label: 'Oktober',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      ));
      expect(data.ringkas.piutang, 2000000);
      expect(data.piutang.single.s('pihak'), 'Budi');
      expect(data.denda.single.n('dibayar'), 0);
      expect(data.rekapDendaAnggota(b).sisa, 2000000);
      final global = await buatPdfGlobal(data, JenisLaporan.global);
      final anggota = await buatPdfAnggota(
        store,
        data,
        data.anggota.singleWhere((r) => r.n('id') == b),
      );
      expect(anggota.nama, 'Laporan Budi Oktober.pdf');
      for (final file in [global, anggota]) {
        expect(ascii.decode(file.bytes.take(4).toList()), '%PDF');
        expect(file.bytes.length, greaterThan(10000));
      }

      final sebelumLunas = await muatLaporan(store, (
        buku: null,
        dari: '2026-10-05',
        sampai: '2026-10-08',
        label: 'Rentang tanggal',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      ));
      expect(sebelumLunas.denda, isEmpty);
      expect(sebelumLunas.piutang.single.n('sisa'), 2000000);
      final rekapBudi = await buatPdfAnggota(
        store,
        sebelumLunas,
        data.anggota.singleWhere((r) => r.n('id') == b),
      );
      expect(rekapBudi.bytes, isNotEmpty);
      expect(rekapBudi.nama, 'Laporan Budi Rentang tanggal.pdf');
      expect(sebelumLunas.rekapDendaAnggota(b).sisa, 2000000);
    },
  );

  test('kas per dana memakai persentase buku asal piutang', () async {
    final store = AppDatabase(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
      sekarang: () => DateTime(2026, 10, 10),
    );
    addTearDown(() async {
      await store.close();
      store.dispose();
    });
    final lama = await store.bukaBuku('Lama', '2026-10-01', {
      danaKegiatan: 2000,
      danaSosial: 2000,
      danaKas: 6000,
    }, namaDanaBawaan);
    Future<int> anggota(String nama) => store.simpanAnggota({
      'nama': nama,
      'aktif': 1,
      'tanggal': '2026-10-01',
    });
    final ali = await anggota('Ali');
    final budi = await anggota('Budi');
    Future<int> catatPekerjaan(String tanggal, int upah) =>
        store.simpanPekerjaan(
          {'nama': 'Macul', 'nominal': upah},
          {
            tanggal: {ali: Kehadiran.hadir, budi: Kehadiran.tidakHadir},
          },
          finalkan: true,
        );

    final kerjaLama = await catatPekerjaan('2026-10-02', 1000);
    await store.terima('upah', kerjaLama, '2026-10-03', 500);
    await store.tutupBuku(lama, '2026-10-04');
    final baru = await store.bukaBuku('Baru', '2026-10-05', {
      danaSosial: 8000,
      danaKas: 2000,
    }, namaDanaBawaan);
    await store.terima('upah', kerjaLama, '2026-10-07', 200);
    await catatPekerjaan('2026-10-07', 500);
    await store.tutupBuku(baru, '2026-10-09');
    final terakhir = (await store.baca(
      'SELECT * FROM periode_buku WHERE id=?',
      [baru],
    )).single;

    for (final buku in [terakhir, null]) {
      final data = await muatLaporan(store, (
        buku: buku,
        dari: '2026-10-01',
        sampai: '2026-10-09',
        label: 'Oktober',
        pekerjaan: null,
        kategori: null,
        dana: null,
        kegiatan: null,
      ));
      final dana = rekapPerDanaPdf(data).where((d) => d.dana != null).toList();
      expect(
        {for (final d in dana) d.dana: (d.belum, d.kas)},
        {
          danaKegiatan: (260, 140),
          danaSosial: (1060, 140),
          danaKas: (980, 420),
        },
      );
      expect(jumlah(dana.map((d) => d.kas)), data.ringkas.kas);
      expect(rekapPerDanaPdf(data).last.kas, 700);
    }
  });

  test(
    'rekap denda memisahkan saldo awal, beban, pembayaran, dan penghapusan',
    () async {
      final store = AppDatabase(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        sekarang: () => DateTime(2026, 10, 10),
      );
      addTearDown(() async {
        await store.close();
        store.dispose();
      });
      final lama = await store.bukaBuku(
        'Buku lama',
        '2026-10-01',
        danaBawaan,
        namaDanaBawaan,
      );
      Future<int> anggota(String nama) => store.simpanAnggota({
        'nama': nama,
        'aktif': 1,
        'tanggal': '2026-10-01',
      });
      final ali = await anggota('Ali');
      final budi = await anggota('Budi');
      Future<void> catatPekerjaan(String tanggal, int upah) async {
        await store.simpanPekerjaan(
          {
            'nama': 'Macul',
            'jenis': 'Pertanian',
            'tanggal': tanggal,
            'nominal': upah,
          },
          {
            tanggal: {ali: Kehadiran.hadir, budi: Kehadiran.tidakHadir},
          },
          finalkan: true,
        );
      }

      await catatPekerjaan('2026-10-02', 2000000);
      final denda = (await store.baca('SELECT id FROM denda')).single.n('id');
      await store.terima('denda', denda, '2026-10-03', 300000);
      await store.tutupBuku(lama, '2026-10-04');
      await store.terima('denda', denda, '2026-10-04', 200000);
      Future<Baris> buku(int id) async => (await store.baca(
        'SELECT * FROM periode_buku WHERE id=?',
        [id],
      )).single;
      Future<DataLaporan> laporan(
        String dari,
        String sampai, {
        Baris? periode,
        int? filterKategori,
      }) => muatLaporan(store, (
        buku: periode,
        dari: dari,
        sampai: sampai,
        label: 'Oktober',
        pekerjaan: null,
        kategori: filterKategori,
        dana: null,
        kegiatan: null,
      ));
      Future<void> cekPenerimaanJeda(int? periode) async {
        final data = await laporan('2026-10-03', '2026-10-04');
        expect(data.pembayaran.last['periode_id'], periode);
        expect((data.sudahDiterima, data.penerimaanLama), (300000, 200000));
        expect(data.ringkas.kas, 500000);
        expect(ringkasanKasPdf(data), (diterima: 300000, selisih: 0));
        expect(
          pelunasanSebelumnyaPdf(data, uangMasukPdf(data).last.diterima),
          500000,
        );
      }

      await cekPenerimaanJeda(null);
      final baru = await store.bukaBuku(
        'Buku baru',
        '2026-10-05',
        danaBawaan,
        namaDanaBawaan,
      );
      await cekPenerimaanJeda(baru);
      await store.terima(
        'denda',
        denda,
        '2026-10-05',
        100000,
        hapus: 'Dibebaskan',
      );

      void cek(DataLaporan data, List<int> nilai) {
        final rekap = data.rekapDendaAnggota(budi);
        expect(rekap.rincian.values.toList(), nilai);
        expect(
          rekap.sisa,
          jumlah(
            data.piutang
                .where((p) => p.s('jenis') == 'denda')
                .map((p) => p.n('sisa')),
          ),
        );
        expect(data.rekapDendaAnggota(ali).sisa, 0);
      }

      final hanyaDendaLama = await laporan(
        '2026-10-05',
        '2026-10-10',
        periode: await buku(baru),
      );
      cek(hanyaDendaLama, [1500000, 0, 0, 100000, 1400000]);
      expect(hanyaDendaLama.pembayaran, isEmpty);
      expect(hanyaDendaLama.kasAwal, 500000);
      expect(hanyaDendaLama.saldoBawaan!.kas, 300000);
      expect(hanyaDendaLama.saldoBawaan!.piutang, {
        'upah': 2000000,
        'denda': 1700000,
      });

      await catatPekerjaan('2026-10-06', 500000);
      await store.terima('denda', denda, '2026-10-07', 400000);
      final kategori = await store.simpanKategori('Belanja', danaKas);
      await store.catatKas('pengeluaran', {
        'nama': 'Belanja',
        'kategori_id': kategori,
        'dana_id': danaKas,
        'nominal': 50000,
        'tanggal': '2026-10-07',
      });
      await store.catatKas('pemindahan_dana', {
        'dari': danaKas,
        'ke': danaSosial,
        'alasan': 'Kebutuhan dana sosial',
        'nominal': 30000,
        'tanggal': '2026-10-07',
      });
      cek(await laporan('2026-10-05', '2026-10-08'), [
        1500000,
        500000,
        400000,
        100000,
        1500000,
      ]);
      await store.tutupBuku(baru, '2026-10-08');
      await store.terima('denda', denda, '2026-10-09', 100000);
      cek(
        await laporan('2026-10-01', '2026-10-04', periode: await buku(lama)),
        [0, 2000000, 300000, 0, 1700000],
      );
      final resmi = await laporan(
        '2026-10-05',
        '2026-10-08',
        periode: await buku(baru),
      );
      cek(resmi, [1500000, 500000, 400000, 100000, 1500000]);
      expect(resmi.pembayaran.map((r) => r.s('tanggal')), ['2026-10-07']);
      expect(resmi.kasAwal, 500000);
      expect(resmi.penerimaanLama, 400000);
      expect(resmi.piutangDihapus, 100000);
      expect(resmi.biaya, 50000);
      expect(resmi.ringkas.kas, 850000);
      expect(resmi.ringkas.dana[danaKas]!.keluar, 30000);
      expect(
        jumlah(resmi.ringkas.dana.values.map((d) => d.penghapusan)),
        100000,
      );
      expect(ringkasanKasPdf(resmi), (diterima: 0, selisih: 0));
      expect(uangMasukPdf(resmi).last.diterima, 0);
      expect(pelunasanSebelumnyaPdf(resmi, 0), 400000);
      final perDana = rekapPerDanaPdf(resmi);
      expect(perDana.singleWhere((r) => r.dana == danaKas).dipakai, 50000);
      expect(perDana.last.dapat, resmi.tercatat);
      expect(perDana.last.lainnya, -100000);
      for (final r in perDana) {
        expect(r.lama + r.dapat - r.dipakai + r.lainnya, r.sisa);
        expect(r.tersedia - r.terpakai, r.sisa);
      }
      final rentang = await laporan('2026-10-01', '2026-10-08');
      expect(rentang.penerimaanLama, 600000);
      expect(
        rentang.tercatat,
        rentang.upah + rentang.totalDenda + rentang.lainnya,
      );
      expect(ringkasanKasPdf(rentang), (diterima: 300000, selisih: 0));
      expect(uangMasukPdf(rentang).last.diterima, 900000);
      expect(
        pelunasanSebelumnyaPdf(rentang, uangMasukPdf(rentang).last.diterima),
        0,
      );
      final tanpaBelanja = await laporan(
        '2026-10-05',
        '2026-10-08',
        periode: await buku(baru),
        filterKategori: await store.simpanKategori('Perlengkapan', danaKas),
      );
      expect(ringkasanKasPdf(tanpaBelanja), (diterima: 0, selisih: -50000));
      final global = await buatPdfGlobal(resmi, JenisLaporan.global);
      expect(ascii.decode(global.bytes.take(4).toList()), '%PDF');
      final pdf = await buatPdfAnggota(
        store,
        resmi,
        resmi.anggota.singleWhere((a) => a.n('id') == budi),
      );
      expect(ascii.decode(pdf.bytes.take(4).toList()), '%PDF');
    },
  );
}
