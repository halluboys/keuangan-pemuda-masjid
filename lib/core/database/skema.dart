const skemaPekerjaan =
    '''CREATE TABLE pekerjaan(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    periode_id INTEGER NOT NULL REFERENCES periode_buku, nama TEXT NOT NULL,
    pemberi TEXT NOT NULL, tanggal TEXT NOT NULL, nominal INTEGER NOT NULL CHECK(nominal>0),
    status TEXT NOT NULL CHECK(status IN ('draf','final','batal')), catatan TEXT NOT NULL,
    created_at TEXT NOT NULL, updated_at TEXT, dibatalkan_at TEXT, alasan_batal TEXT)''';

const skemaHariPekerjaan = '''CREATE TABLE hari_pekerjaan(
    pekerjaan_id INTEGER NOT NULL REFERENCES pekerjaan, tanggal TEXT NOT NULL,
    PRIMARY KEY(pekerjaan_id,tanggal))''';

const skemaPesertaPekerjaan = '''CREATE TABLE peserta_pekerjaan(
    pekerjaan_id INTEGER NOT NULL, tanggal TEXT NOT NULL,
    anggota_id INTEGER NOT NULL REFERENCES anggota, hadir TEXT NOT NULL,
    PRIMARY KEY(pekerjaan_id,tanggal,anggota_id),
    FOREIGN KEY(pekerjaan_id,tanggal) REFERENCES hari_pekerjaan(pekerjaan_id,tanggal))''';

const indeksDendaAktif = '''CREATE UNIQUE INDEX satu_denda_aktif
    ON denda(pekerjaan_id,tanggal,anggota_id) WHERE status='aktif' ''';

const skemaSaldoAwal = [
  '''CREATE TABLE saldo_awal(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    periode_id INTEGER NOT NULL REFERENCES periode_buku, tanggal TEXT NOT NULL,
    nominal INTEGER NOT NULL CHECK(nominal>0), status TEXT NOT NULL DEFAULT 'aktif',
    created_at TEXT NOT NULL, dibatalkan_at TEXT, alasan_batal TEXT,
    UNIQUE(id,periode_id))''',
  '''CREATE UNIQUE INDEX satu_saldo_awal_aktif
    ON saldo_awal(periode_id) WHERE status='aktif' ''',
  '''CREATE TABLE rincian_saldo_awal(saldo_awal_id INTEGER NOT NULL,
    periode_id INTEGER NOT NULL, dana_id INTEGER NOT NULL,
    nominal INTEGER NOT NULL CHECK(nominal>0), PRIMARY KEY(saldo_awal_id,dana_id),
    FOREIGN KEY(saldo_awal_id,periode_id) REFERENCES saldo_awal(id,periode_id),
    FOREIGN KEY(periode_id,dana_id) REFERENCES persentase_periode(periode_id,dana_id))''',
];

const skema = [
  '''CREATE TABLE pengaturan(kunci TEXT PRIMARY KEY, nilai TEXT, foto BLOB)''',
  '''CREATE TABLE dana(id INTEGER PRIMARY KEY, nama TEXT NOT NULL)''',
  '''CREATE TABLE periode_buku(id INTEGER PRIMARY KEY, nama TEXT NOT NULL,
    tanggal_buka TEXT NOT NULL, tanggal_tutup TEXT, ditutup_at TEXT)''',
  '''CREATE UNIQUE INDEX satu_buku_buka ON periode_buku((1))
    WHERE tanggal_tutup IS NULL''',
  '''CREATE TABLE persentase_periode(periode_id INTEGER NOT NULL REFERENCES periode_buku,
    dana_id INTEGER NOT NULL REFERENCES dana, nama TEXT NOT NULL,
    basis_poin INTEGER NOT NULL CHECK(basis_poin BETWEEN 0 AND 10000),
    terkunci INTEGER NOT NULL DEFAULT 0 CHECK(terkunci IN (0,1,2)),
    alokasi_aktif INTEGER NOT NULL DEFAULT 1 CHECK(alokasi_aktif IN (0,1)),
    PRIMARY KEY(periode_id,dana_id))''',
  '''CREATE TABLE anggota(id INTEGER PRIMARY KEY AUTOINCREMENT, kode TEXT UNIQUE,
    nama TEXT NOT NULL, no_hp TEXT NOT NULL, alamat TEXT NOT NULL,
    aktif INTEGER NOT NULL CHECK(aktif IN (0,1)), tanggal TEXT NOT NULL, catatan TEXT NOT NULL)''',
  '''CREATE TABLE kategori_pengeluaran(id INTEGER PRIMARY KEY,
    nama TEXT UNIQUE COLLATE NOCASE, dana_id INTEGER NOT NULL REFERENCES dana)''',
  '''CREATE TABLE kegiatan(id INTEGER PRIMARY KEY, periode_id INTEGER NOT NULL REFERENCES periode_buku,
    nama TEXT NOT NULL COLLATE NOCASE, UNIQUE(periode_id,nama))''',
  skemaPekerjaan,
  skemaHariPekerjaan,
  skemaPesertaPekerjaan,
  '''CREATE TABLE denda(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    pekerjaan_id INTEGER NOT NULL REFERENCES pekerjaan, anggota_id INTEGER NOT NULL REFERENCES anggota,
    periode_id INTEGER NOT NULL REFERENCES periode_buku, tanggal TEXT NOT NULL,
    nominal INTEGER NOT NULL CHECK(nominal>=0),
    status TEXT NOT NULL DEFAULT 'aktif', created_at TEXT NOT NULL, dibatalkan_at TEXT, alasan_batal TEXT)''',
  indeksDendaAktif,
  '''CREATE TABLE penerimaan_upah(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    sumber_id INTEGER NOT NULL REFERENCES pekerjaan, periode_id INTEGER REFERENCES periode_buku,
    tanggal TEXT NOT NULL, nominal INTEGER NOT NULL CHECK(nominal>0), status TEXT NOT NULL DEFAULT 'aktif',
    created_at TEXT NOT NULL, dibatalkan_at TEXT, alasan_batal TEXT)''',
  '''CREATE TABLE pembayaran_denda(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    sumber_id INTEGER NOT NULL REFERENCES denda, periode_id INTEGER REFERENCES periode_buku,
    tanggal TEXT NOT NULL, nominal INTEGER NOT NULL CHECK(nominal>0), status TEXT NOT NULL DEFAULT 'aktif',
    created_at TEXT NOT NULL, dibatalkan_at TEXT, alasan_batal TEXT)''',
  '''CREATE TABLE penghapusan_piutang(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    periode_id INTEGER NOT NULL REFERENCES periode_buku, jenis TEXT NOT NULL CHECK(jenis IN ('upah','denda')),
    sumber_id INTEGER NOT NULL, tanggal TEXT NOT NULL, nominal INTEGER NOT NULL CHECK(nominal>0),
    alasan TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'aktif', created_at TEXT NOT NULL,
    dibatalkan_at TEXT, alasan_batal TEXT)''',
  '''CREATE TABLE pemasukan_lain(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    periode_id INTEGER NOT NULL REFERENCES periode_buku, nama TEXT NOT NULL, jenis TEXT NOT NULL,
    tanggal TEXT NOT NULL, nominal INTEGER NOT NULL CHECK(nominal>0), catatan TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'aktif', created_at TEXT NOT NULL, dibatalkan_at TEXT, alasan_batal TEXT)''',
  '''CREATE TABLE pengeluaran(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    periode_id INTEGER NOT NULL REFERENCES periode_buku, nama TEXT NOT NULL,
    kategori_id INTEGER NOT NULL REFERENCES kategori_pengeluaran, dana_id INTEGER NOT NULL REFERENCES dana,
    kegiatan_id INTEGER REFERENCES kegiatan, tanggal TEXT NOT NULL, nominal INTEGER NOT NULL CHECK(nominal>0),
    catatan TEXT NOT NULL, foto BLOB, status TEXT NOT NULL DEFAULT 'aktif',
    created_at TEXT NOT NULL, dibatalkan_at TEXT, alasan_batal TEXT)''',
  '''CREATE TABLE pemindahan_dana(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    periode_id INTEGER NOT NULL REFERENCES periode_buku, dari INTEGER NOT NULL REFERENCES dana,
    ke INTEGER NOT NULL REFERENCES dana CHECK(dari<>ke),
    tanggal TEXT NOT NULL, nominal INTEGER NOT NULL CHECK(nominal>0), alasan TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'aktif', created_at TEXT NOT NULL, dibatalkan_at TEXT, alasan_batal TEXT)''',
  '''CREATE TABLE hasil_tutup_buku(periode_id INTEGER PRIMARY KEY REFERENCES periode_buku,
    data TEXT NOT NULL)''',
  '''CREATE TABLE piutang_tutup_buku(periode_id INTEGER NOT NULL REFERENCES periode_buku,
    jenis TEXT NOT NULL, sumber_id INTEGER NOT NULL, pihak TEXT NOT NULL, nama TEXT NOT NULL,
    sisa INTEGER NOT NULL, PRIMARY KEY(periode_id,jenis,sumber_id))''',
  '''CREATE TABLE log_audit(id INTEGER PRIMARY KEY, waktu TEXT NOT NULL, tabel TEXT NOT NULL,
    data_id INTEGER NOT NULL, aksi TEXT NOT NULL, data_lama TEXT, data_baru TEXT, alasan TEXT)''',
];

const skemaPinjaman = [
  '''CREATE TABLE pinjaman(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    periode_id INTEGER NOT NULL REFERENCES periode_buku,
    anggota_id INTEGER REFERENCES anggota, nama TEXT NOT NULL,
    dana_id INTEGER NOT NULL REFERENCES dana, tanggal TEXT NOT NULL,
    nominal INTEGER NOT NULL CHECK(nominal>0), catatan TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'aktif', created_at TEXT NOT NULL,
    dibatalkan_at TEXT, alasan_batal TEXT)''',
  '''CREATE TABLE pengembalian_pinjaman(id INTEGER PRIMARY KEY, kode TEXT UNIQUE,
    periode_id INTEGER NOT NULL REFERENCES periode_buku,
    pinjaman_id INTEGER NOT NULL REFERENCES pinjaman, tanggal TEXT NOT NULL,
    nominal INTEGER NOT NULL CHECK(nominal>0),
    status TEXT NOT NULL DEFAULT 'aktif', created_at TEXT NOT NULL,
    dibatalkan_at TEXT, alasan_batal TEXT)''',
  'CREATE INDEX pengembalian_per_pinjaman ON pengembalian_pinjaman(pinjaman_id)',
];

const namaDanaBawaan = {
  1: 'Dana Kegiatan & Liburan',
  2: 'Dana Sosial',
  3: 'Kas Pemuda',
};
const kategoriBawaan = {
  'Kegiatan Pemuda': 1,
  'Acara Keagamaan': 1,
  'Bantuan Sosial': 2,
  'Liburan Anggota': 1,
  'Pembelian Perlengkapan': 3,
  'Operasional Organisasi': 3,
};
