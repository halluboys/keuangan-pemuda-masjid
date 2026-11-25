# Pemuda Masjid

Aplikasi Android untuk pembukuan pengurus. Data tersimpan di SQLite pada satu perangkat; aplikasi tidak membutuhkan akun atau server.

- Catat anggota, kerja borongan, kehadiran, denda, penerimaan, dan pengeluaran kegiatan.
- Persentase per dana dihitung atas penghasilan tercatat. Kas nyata dan piutang dipisah, dan laporan tutup buku tidak berubah ketika piutang lama dibayar.
- Simpan PDF ke `Download/Pemuda Masjid` atau bagikan melalui menu Android. Gunakan **Pengaturan → Cadangkan data** untuk memindahkan pembukuan ke perangkat lain.

## Pengembangan

Flutter dengan Dart 3.11, Android SDK, dan JDK 17:

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

Rumus bisnis ada di `lib/core/keuangan/`; skema dan transaksi SQLite di `lib/core/database/`. Tes memakai SQLite FFI dan tidak membutuhkan perangkat Android.
