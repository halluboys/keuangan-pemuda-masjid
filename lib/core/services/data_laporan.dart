import 'dart:convert';
import 'dart:typed_data';

import '../database/app_database.dart';
import '../keuangan/hitung.dart';

enum JenisLaporan {
  global('Laporan organisasi'),
  anggota('Laporan anggota'),
  semuaAnggota('PDF semua anggota'),
  pekerjaan('Laporan pekerjaan'),
  pengeluaran('Laporan pengeluaran / kegiatan');

  const JenisLaporan(this.label);
  final String label;
}

typedef FilterLaporan = ({
  Baris? buku,
  String dari,
  String sampai,
  String label,
  int? pekerjaan,
  int? kategori,
  int? dana,
  int? kegiatan,
});

class RekapDenda {
  const RekapDenda({
    this.awal = 0,
    this.dibebankan = 0,
    this.dibayar = 0,
    this.dihapus = 0,
  });

  final int awal, dibebankan, dibayar, dihapus;

  int get sisa => awal + dibebankan - dibayar - dihapus;

  bool get adaDenda =>
      awal != 0 || dibebankan != 0 || dibayar != 0 || dihapus != 0;

  Map<String, int> get rincian => {
    'Sisa sebelumnya': awal,
    'Denda baru': dibebankan,
    'Sudah dibayar': dibayar,
    'Dihapus': dihapus,
    'Belum masuk': sisa,
  };
}

typedef RekapPenerimaan = ({
  String jenis,
  int seharusnya,
  int diterima,
  int belum,
});

typedef SaldoBawaanLaporan = ({
  String? bukuSebelumnya,
  int kas,
  List<({int id, String nama, int nominal})> dana,
  Map<String, int> piutang,
});

typedef PinjamanOrangLaporan = ({
  String nama,
  int awal,
  int dipinjam,
  int kembali,
  int sisa,
});

class DataLaporan {
  const DataLaporan({
    required this.nama,
    required this.alamat,
    required this.logo,
    required this.filter,
    required this.resmi,
    required this.ringkas,
    required this.kasAwal,
    required this.uangOrganisasiAwal,
    required this.saldoAwal,
    required this.saldoBawaan,
    required this.dana,
    required this.pekerjaan,
    required this.hariKerja,
    required this.pengeluaran,
    required this.pemasukan,
    required this.anggota,
    required this.denda,
    required this.pembayaran,
    required this.piutang,
    required this.piutangPerDana,
    required Map<int, RekapDenda> rekapDenda,
    required this.sudahDiterima,
    required this.penerimaanLama,
    required this.piutangDihapus,
    required this.pinjamanPerOrang,
  }) : _rekapDenda = rekapDenda;
  final String nama, alamat;
  final Uint8List? logo;
  final FilterLaporan filter;
  final bool resmi;
  final Ringkasan ringkas;
  final int kasAwal, saldoAwal, sudahDiterima, penerimaanLama;
  final int uangOrganisasiAwal, piutangDihapus;
  final SaldoBawaanLaporan? saldoBawaan;
  final List<PinjamanOrangLaporan> pinjamanPerOrang;
  final Map<int, int> piutangPerDana;
  int get pinjamanDiberikan => jumlah(pinjamanPerOrang.map((p) => p.dipinjam));
  int get pengembalianPinjaman =>
      jumlah(pinjamanPerOrang.map((p) => p.kembali));
  final Map<int, RekapDenda> _rekapDenda;
  final List<Baris> dana,
      pekerjaan,
      hariKerja,
      pengeluaran,
      pemasukan,
      anggota,
      denda,
      pembayaran,
      piutang;

  int get upahPekerjaan => jumlah(pekerjaan.map((r) => r.n('nominal')));

  List<RekapPenerimaan> get penerimaanPekerjaan => [
    rekapPenerimaan('upah', 'Upah borongan', pekerjaan, 'diterima'),
    rekapPenerimaan('denda', 'Denda anggota', denda, 'dibayar'),
  ];

  RekapPenerimaan rekapPenerimaan(
    String jenis,
    String label,
    Iterable<Baris> sumber,
    String kolomBayar,
  ) {
    final sisa = {
      for (final p in piutang.where((p) => p.s('jenis') == jenis))
        p.n('sumber_id'): p.n('sisa'),
    };
    return (
      jenis: label,
      seharusnya: jumlah(sumber.map((r) => r.n('nominal'))),
      diterima: jumlah(sumber.map((r) => r.n(kolomBayar))),
      belum: jumlah(sumber.map((r) => sisa[r.n('id')] ?? 0)),
    );
  }

  SaldoDana get totalDana {
    final dana = ringkas.dana.values;
    return (
      awal: jumlah(dana.map((d) => d.awal)),
      alokasi: jumlah(dana.map((d) => d.alokasi)),
      pengeluaran: jumlah(dana.map((d) => d.pengeluaran)),
      masuk: jumlah(dana.map((d) => d.masuk)),
      keluar: jumlah(dana.map((d) => d.keluar)),
      penghapusan: jumlah(dana.map((d) => d.penghapusan)),
      pinjaman: jumlah(dana.map((d) => d.pinjaman)),
      pengembalian: jumlah(dana.map((d) => d.pengembalian)),
      saldo: jumlah(dana.map((d) => d.saldo)),
    );
  }

  Iterable<({String nama, int lama, int masuk, int keluar, int sisa})>
  get rekapSaldoDana =>
      [
        for (final d in dana) (d.s('nama'), ringkas.dana[d.n('dana_id')]!),
        ('Total', totalDana),
      ].map((baris) {
        final (nama, saldo) = baris;
        return (
          nama: nama,
          lama: saldo.awal,
          masuk: saldo.alokasi + saldo.masuk + saldo.pengembalian,
          keluar:
              saldo.pengeluaran +
              saldo.keluar +
              saldo.penghapusan +
              saldo.pinjaman,
          sisa: saldo.saldo,
        );
      });

  int get upah => jumlah(
    pekerjaan
        .where(
          (r) =>
              filter.buku != null || r.s('tanggal').compareTo(filter.dari) >= 0,
        )
        .map((r) => r.n('nominal')),
  );
  int get totalDenda => jumlah(denda.map((r) => r.n('nominal')));
  int get lainnya => jumlah(pemasukan.map((r) => r.n('nominal')));
  int get tercatat => upah + totalDenda + lainnya;
  int get biaya => jumlah(pengeluaran.map((r) => r.n('nominal')));
  Map<String, int> get sisaMenurutJenis => rekapPiutang(piutang);

  RekapDenda rekapDendaAnggota(int id) => _rekapDenda[id] ?? const RekapDenda();
}

Future<Map<int, RekapDenda>> _muatRekapDenda(
  AppDatabase store,
  FilterLaporan f,
) async {
  final buku = f.buku;
  final id = buku?.n('id');
  final waktuMutasi = id == null ? 'x.tanggal' : 'x.periode_id';
  final waktuBayar = buku == null
      ? waktuMutasi
      : 'CASE WHEN x.periode_id=? AND x.tanggal<? '
            'THEN x.periode_id-1 ELSE x.periode_id END';
  final waktuDenda = id == null ? 'd.tanggal' : 'd.periode_id';
  final rows = await store.baca(
    '''
    WITH batas(awal, akhir) AS (VALUES (?, ?)),
    denda_aktif AS (
      SELECT d.id,d.anggota_id,d.nominal,$waktuDenda waktu
      FROM denda d JOIN pekerjaan p ON p.id=d.pekerjaan_id
      WHERE d.status='aktif' AND p.status='final'
        ${f.pekerjaan == null ? '' : 'AND p.id=?'}
    ),
    mutasi AS (
      SELECT anggota_id,waktu,nominal beban,0 bayar,0 hapus FROM denda_aktif
      UNION ALL
      SELECT d.anggota_id,$waktuBayar,0,x.nominal,0
      FROM pembayaran_denda x JOIN denda_aktif d ON d.id=x.sumber_id
      WHERE x.status='aktif'
      UNION ALL
      SELECT d.anggota_id,$waktuMutasi,0,0,x.nominal
      FROM penghapusan_piutang x JOIN denda_aktif d ON d.id=x.sumber_id
      WHERE x.status='aktif' AND x.jenis='denda'
    )
    SELECT anggota_id,
      SUM(CASE WHEN waktu<awal THEN beban-bayar-hapus ELSE 0 END) saldo_awal,
      SUM(CASE WHEN waktu>=awal THEN beban ELSE 0 END) dibebankan,
      SUM(CASE WHEN waktu>=awal THEN bayar ELSE 0 END) dibayar,
      SUM(CASE WHEN waktu>=awal THEN hapus ELSE 0 END) dihapus
    FROM mutasi CROSS JOIN batas WHERE waktu<=akhir GROUP BY anggota_id
    ''',
    [
      id ?? f.dari,
      id ?? f.sampai,
      ?f.pekerjaan,
      if (buku != null) ...[id, buku.s('tanggal_buka')],
    ],
  );
  return {
    for (final r in rows)
      r.n('anggota_id'): RekapDenda(
        awal: r.n('saldo_awal'),
        dibebankan: r.n('dibebankan'),
        dibayar: r.n('dibayar'),
        dihapus: r.n('dihapus'),
      ),
  };
}

Future<DataLaporan> muatLaporan(AppDatabase store, FilterLaporan f) async {
  final buku = f.buku;
  final id = buku?.n('id');
  final resmi = f.buku?.s('tanggal_tutup').isNotEmpty ?? false;
  final batasSumber = id == null
      ? 'EXISTS (SELECT 1 FROM hari_pekerjaan h WHERE h.pekerjaan_id=p.id AND h.tanggal BETWEEN ? AND ?)'
      : 'p.periode_id=?';
  final arg = <Object?>[
    if (id == null) ...[f.dari, f.sampai] else id,
  ];
  final argPekerjaan = [...arg, if (f.pekerjaan != null) f.pekerjaan];
  final hanyaPekerjaan = f.pekerjaan != null ? ' AND p.id=?' : '';
  final batasPenerimaan = id == null ? 'tanggal<=?' : 'periode_id<=?';
  final batasPenerimaanArg = id ?? f.sampai;
  final profil = (await store.baca(
    "SELECT * FROM pengaturan WHERE kunci='organisasi'",
  )).firstOrNull;
  final identitas = (jsonDecode(profil?.s('nilai') ?? '{}') as Map)
      .cast<String, Object?>();
  final kerja = await store.baca(
    """SELECT p.*,
    COALESCE((SELECT SUM(nominal) FROM penerimaan_upah WHERE sumber_id=p.id AND status='aktif' AND $batasPenerimaan),0) diterima,
    (SELECT COUNT(*) FROM hari_pekerjaan WHERE pekerjaan_id=p.id) hari
    FROM pekerjaan p WHERE p.status='final' AND $batasSumber$hanyaPekerjaan ORDER BY p.tanggal,p.id""",
    [batasPenerimaanArg, ...argPekerjaan],
  );
  final batasHari = id == null ? 'h.tanggal BETWEEN ? AND ?' : 'p.periode_id=?';
  final hariKerja = await store.baca(
    """SELECT p.id pekerjaan_id,p.nama,h.tanggal,
    (SELECT COUNT(*) FROM peserta_pekerjaan WHERE pekerjaan_id=p.id AND tanggal=h.tanggal AND hadir='hadir') hadir,
    (SELECT COUNT(*) FROM peserta_pekerjaan WHERE pekerjaan_id=p.id AND tanggal=h.tanggal AND hadir='tidakHadir') absen,
    (SELECT COUNT(*) FROM peserta_pekerjaan WHERE pekerjaan_id=p.id AND tanggal=h.tanggal AND hadir='izin') izin,
    (SELECT COUNT(*) FROM peserta_pekerjaan WHERE pekerjaan_id=p.id AND tanggal=h.tanggal AND hadir='sakit') sakit,
    COALESCE((SELECT SUM(nominal) FROM denda WHERE pekerjaan_id=p.id AND tanggal=h.tanggal AND status='aktif'),0) denda
    FROM hari_pekerjaan h JOIN pekerjaan p ON p.id=h.pekerjaan_id
    WHERE p.status='final' AND $batasHari$hanyaPekerjaan ORDER BY h.tanggal,p.id""",
    argPekerjaan,
  );
  final batasDenda = id == null
      ? 'd.tanggal BETWEEN ? AND ?'
      : 'd.periode_id=?';
  final denda = await store.baca(
    """SELECT d.*,$namaPekerjaanDenda nama,
    COALESCE((SELECT SUM(nominal) FROM pembayaran_denda WHERE sumber_id=d.id AND status='aktif' AND $batasPenerimaan),0) dibayar,
    COALESCE((SELECT SUM(nominal) FROM penghapusan_piutang WHERE sumber_id=d.id AND jenis='denda' AND status='aktif' AND $batasPenerimaan),0) dihapus
    FROM denda d JOIN pekerjaan p ON p.id=d.pekerjaan_id WHERE d.status='aktif' AND $batasDenda$hanyaPekerjaan
    ORDER BY d.tanggal,d.id""",
    [batasPenerimaanArg, batasPenerimaanArg, ...argPekerjaan],
  );
  final batas = id == null ? 'x.tanggal BETWEEN ? AND ?' : 'x.periode_id=?';
  final xtra = [
    if (f.kategori != null) 'x.kategori_id=?',
    if (f.dana != null) 'x.dana_id=?',
    if (f.kegiatan != null) 'x.kegiatan_id=?',
  ].map((k) => ' AND $k').join();
  final keluar = await store.baca(
    """SELECT x.nama,x.tanggal,x.nominal,x.dana_id,x.kategori_id,
    x.kegiatan_id,x.catatan,k.nama kategori,d.nama dana,COALESCE(g.nama,'') kegiatan
    FROM pengeluaran x JOIN kategori_pengeluaran k ON k.id=x.kategori_id
    JOIN persentase_periode d ON d.dana_id=x.dana_id AND d.periode_id=x.periode_id
    LEFT JOIN kegiatan g ON g.id=x.kegiatan_id
    WHERE x.status='aktif' AND $batas$xtra ORDER BY x.tanggal,x.id""",
    [...arg, ?f.kategori, ?f.dana, ?f.kegiatan],
  );
  final lainnya = await store.baca("""SELECT x.* FROM pemasukan_lain x
    WHERE x.status='aktif' AND $batas ORDER BY x.tanggal,x.id""", arg);

  final batasKas = buku == null ? batas : '$batas AND x.tanggal>=?';
  final argKas = [...arg, if (buku != null) buku.s('tanggal_buka')];
  final pembayaran = await store.baca(
    """SELECT x.*,$namaPekerjaanDenda nama,d.anggota_id FROM pembayaran_denda x
    JOIN denda d ON d.id=x.sumber_id
    WHERE x.status='aktif' AND $batasKas ORDER BY x.tanggal,x.id""",
    argKas,
  );
  final penerimaan = await store.baca(
    """SELECT x.nominal,x.periode_id,s.periode_id asal FROM penerimaan_upah x
    JOIN pekerjaan s ON s.id=x.sumber_id WHERE x.status='aktif' AND $batasKas
    UNION ALL SELECT x.nominal,x.periode_id,s.periode_id FROM pembayaran_denda x
    JOIN denda s ON s.id=x.sumber_id WHERE x.status='aktif' AND $batasKas""",
    [...argKas, ...argKas],
  );

  final ringkas = id == null
      ? await store.saldoPada(f.sampai)
      : await store.ringkasan(id);
  final mutasiPinjaman = await store.mutasiPinjaman(
    buku?.s('tanggal_buka') ?? f.dari,
    buku == null
        ? f.sampai
        : resmi
        ? buku.s('tanggal_tutup')
        : store.hariIni,
    periode: id,
  );
  final sebelum = buku == null
      ? await store.saldoPada(
          tanggalIso(DateTime.parse(f.dari).subtract(const Duration(days: 1))),
        )
      : null;
  final kasSebelum = sebelum?.kas ?? await store.kasAwalBuku(buku!, ringkas);
  final dana = await store.baca(
    """SELECT * FROM persentase_periode WHERE periode_id=
    (SELECT id FROM periode_buku WHERE ${id == null ? 'tanggal_buka<=?' : 'id=?'} ORDER BY id DESC LIMIT 1)
    ORDER BY dana_id""",
    [id ?? f.sampai],
  );
  final saldoAwal = (await store.baca(
    "SELECT COALESCE(SUM(x.nominal),0) total FROM saldo_awal x WHERE x.status='aktif' AND $batas",
    arg,
  )).single.n('total');
  final piutangDihapus = (await store.baca(
    "SELECT COALESCE(SUM(x.nominal),0) total FROM penghapusan_piutang x WHERE x.status='aktif' AND $batas",
    arg,
  )).single.n('total');
  SaldoBawaanLaporan? saldoBawaan;
  if (id != null) {
    final sebelumnya = (await store.baca(
      'SELECT id,nama FROM periode_buku WHERE id<? AND tanggal_tutup IS NOT NULL ORDER BY id DESC LIMIT 1',
      [id],
    )).firstOrNull;
    if (sebelumnya != null) {
      final asal = sebelumnya.n('id');
      final akhir = await store.ringkasan(asal);
      final danaAsal = await store.baca(
        'SELECT dana_id,nama FROM persentase_periode WHERE periode_id=? ORDER BY dana_id',
        [asal],
      );
      saldoBawaan = (
        bukuSebelumnya: sebelumnya.s('nama'),
        kas: akhir.kas,
        dana: [
          for (final d in danaAsal)
            (
              id: d.n('dana_id'),
              nama: d.s('nama'),
              nominal: akhir.dana[d.n('dana_id')]!.saldo,
            ),
        ],
        piutang: rekapPiutang(await store.piutang(periode: asal, resmi: true)),
      );
    } else if (saldoAwal > 0) {
      saldoBawaan = (
        bukuSebelumnya: null,
        kas: saldoAwal,
        dana: [
          for (final d in dana)
            (
              id: d.n('dana_id'),
              nama: d.s('nama'),
              nominal: ringkas.dana[d.n('dana_id')]!.awal,
            ),
        ],
        piutang: const {},
      );
    }
  }
  final piutang = id == null
      ? await store.piutangPada(f.sampai)
      : await store.piutang(periode: id, resmi: resmi);
  final piutangPerBuku = <int, int>{};
  for (final p in piutang.where((p) => p.s('jenis') != 'pinjaman')) {
    piutangPerBuku.update(
      p.n('sumber_periode_id'),
      (sisa) => sisa + p.n('sisa'),
      ifAbsent: () => p.n('sisa'),
    );
  }
  final piutangPerDana = <int, int>{};
  for (final e in piutangPerBuku.entries) {
    final danaAsal = await store.danaPeriode(e.key);
    final bagian = alokasiDana(e.value, {
      for (final d in danaAsal.where((d) => d.n('alokasi_aktif') == 1))
        d.n('dana_id'): d.n('basis_poin'),
    });
    for (final d in bagian.entries) {
      piutangPerDana.update(
        d.key,
        (sisa) => sisa + d.value,
        ifAbsent: () => d.value,
      );
    }
  }
  final sisaPinjaman = {
    for (final p in piutang.where((p) => p.s('jenis') == 'pinjaman'))
      p.n('sumber_id'): p.n('sisa'),
  };
  final pinjamanPerOrang = <Object, PinjamanOrangLaporan>{};
  for (final p in mutasiPinjaman) {
    final dipinjam = p.n('diberikan');
    final kembali = p.n('kembali');
    final sisa = sisaPinjaman[p.n('id')] ?? 0;
    if (dipinjam == 0 && kembali == 0 && sisa == 0) continue;
    final nama = p.s('nama');
    final orang = p['anggota_id'] ?? nama.toLowerCase();
    final lama = pinjamanPerOrang[orang];
    pinjamanPerOrang[orang] = (
      nama: lama?.nama ?? nama,
      awal: (lama?.awal ?? 0) + sisa - dipinjam + kembali,
      dipinjam: (lama?.dipinjam ?? 0) + dipinjam,
      kembali: (lama?.kembali ?? 0) + kembali,
      sisa: (lama?.sisa ?? 0) + sisa,
    );
  }
  final List<Baris> anggota;
  if (resmi) {
    final snapshot = (await store.baca(
      'SELECT data FROM hasil_tutup_buku WHERE periode_id=?',
      [id],
    )).single;
    anggota = ((jsonDecode(snapshot.s('data')) as Map)['anggota'] as List)
        .map((a) => (a as Map).cast<String, Object?>())
        .toList();
  } else {
    anggota = await store.baca(
      '''
      SELECT a.* FROM anggota a
      WHERE a.tanggal<=?
        OR EXISTS (
          SELECT 1 FROM peserta_pekerjaan s
          JOIN pekerjaan p ON p.id=s.pekerjaan_id
          WHERE s.anggota_id=a.id AND s.tanggal<=? AND p.status='final'
        )
        OR EXISTS (
          SELECT 1 FROM denda d
          WHERE d.anggota_id=a.id AND d.tanggal<=? AND d.status='aktif'
        )
        OR EXISTS (
          SELECT 1 FROM pembayaran_denda x
          JOIN denda d ON d.id=x.sumber_id
          WHERE d.anggota_id=a.id AND x.tanggal<=? AND x.status='aktif'
        )
      ORDER BY a.nama COLLATE NOCASE
      ''',
      [f.sampai, f.sampai, f.sampai, f.sampai],
    );
  }
  var sudahDiterima = jumlah(lainnya.map((r) => r.n('nominal')));
  var penerimaanLama = 0;
  for (final p in penerimaan) {
    if (p['asal'] == p['periode_id']) {
      sudahDiterima += p.n('nominal');
    } else {
      penerimaanLama += p.n('nominal');
    }
  }
  return DataLaporan(
    nama: identitas.s('nama').isEmpty ? 'Pemuda Masjid' : identitas.s('nama'),
    alamat: identitas.s('alamat'),
    logo: profil?['foto'] as Uint8List?,
    filter: f,
    resmi: resmi,
    ringkas: ringkas,
    kasAwal: kasSebelum,
    uangOrganisasiAwal: sebelum != null
        ? sebelum.kas + sebelum.piutang + saldoAwal
        : saldoBawaan == null
        ? saldoAwal
        : saldoBawaan.kas +
              jumlah(saldoBawaan.piutang.values) +
              (saldoBawaan.bukuSebelumnya == null ? 0 : saldoAwal),
    saldoAwal: saldoAwal,
    saldoBawaan: saldoBawaan,
    dana: dana,
    pekerjaan: kerja,
    hariKerja: hariKerja,
    pengeluaran: keluar,
    pemasukan: lainnya,
    anggota: anggota,
    denda: denda,
    pembayaran: pembayaran,
    piutang: piutang,
    piutangPerDana: piutangPerDana,
    rekapDenda: await _muatRekapDenda(store, f),
    sudahDiterima: sudahDiterima,
    penerimaanLama: penerimaanLama,
    piutangDihapus: piutangDihapus,
    pinjamanPerOrang: List.unmodifiable(pinjamanPerOrang.values),
  );
}

Future<List<Baris>> riwayatAnggota(
  AppDatabase store,
  int anggota,
  FilterLaporan f,
) {
  final id = f.buku?.n('id');
  return store.baca(
    """SELECT p.id,p.nama,s.tanggal,s.hadir,COALESCE(d.nominal,0) denda
    FROM peserta_pekerjaan s JOIN pekerjaan p ON p.id=s.pekerjaan_id
    LEFT JOIN denda d ON d.pekerjaan_id=p.id AND d.tanggal=s.tanggal AND d.anggota_id=s.anggota_id AND d.status='aktif'
    WHERE s.anggota_id=? AND p.status='final' AND ${id == null ? 's.tanggal BETWEEN ? AND ?' : 'p.periode_id=?'}
    ORDER BY s.tanggal,p.id""",
    [
      anggota,
      if (id == null) ...[f.dari, f.sampai] else id,
    ],
  );
}
