# Situs unduh KasKita

Situs statis berbahasa Indonesia dengan fitur, galeri screenshot asli 1.4.0,
panduan instalasi, FAQ, checksum, dan endpoint APK Cloudflare Workers.
Tidak memakai analitik, akun pengunjung, atau layanan font pihak ketiga.
Logo, warna, dan Plus Jakarta Sans mengikuti aplikasi Android.

## Menjalankan

Node.js 22+ dan npm diperlukan. Tidak ada pre-commit hook pada repository ini.

```sh
cd website
npm ci
npm run build -- '/absolute/path/KasKita 1.4.0.apk'
npm test
npm run dev
```

Build memerlukan **APK rilis asli** milik pengurus (bukan membangun APK baru).
File yang digunakan adalah KasKita 1.4.0, package `org.haluboy.pemudamasjid`,
versionCode 6, minimum Android API 24 / Android 7.0. SHA-256 dan ukuran harus
sesuai `release.json`; build berhenti jika file berbeda. APK dan hasil build
tidak disimpan di git. Sumber aset: lampiran rilis 1.4.0 di sesi build
https://app.devin.ai/sessions/db430ab11eee4f1dab1e9a4ce34bbc1e.

## Unduhan APK

APK berukuran lebih dari batas 25 MiB per aset Cloudflare. Build memecahnya
menjadi bagian 20 MiB yang disimpan sebagai Workers Static Assets. Worker
menyalurkan kembali byte asli secara berurutan melalui satu respons unduhan;
pengunjung mendapat satu APK utuh, bukan ZIP atau penggabungan di browser.
Mendukung HEAD, Content-Length, byte ranges, dan melanjutkan unduhan.
Tes memeriksa SHA-256 seluruh hasil streaming dan rentang lintas bagian.
Tidak perlu R2, bucket publik, database, atau mengunggah kode aplikasi privat.

## Publikasi Cloudflare

```sh
npx wrangler login
npm run deploy
```

Perintah deploy memerlukan akun Cloudflare milik pengelola dan otorisasinya.
Tidak ada akun hosting bersama milik Devin yang disediakan oleh repository.
Setelah deploy berhasil, Wrangler memberikan URL `workers.dev` yang nyata.
Jangan mengarang nama subdomain akun atau nilai DNS sebelum deploy berhasil.

Untuk `kaskita.haluboy.org`, tambahkan Custom Domain pada Worker di dashboard
Cloudflare (Workers & Pages → kaskita → Settings → Domains & Routes → Add →
Custom Domain). Bila zona berada di akun yang sama, Cloudflare mengelola DNS
dan sertifikatnya. **CNAME ke workers.dev saja tidak memasangkan custom
domain ke Worker.** Domain tetap memerlukan pengaturan di sisi hosting.

Preview Devin hanya untuk mencoba situs oleh pengguna yang memiliki akses
ke sesi, bukan hosting publik dan bukan tujuan CNAME.

## Pembaruan rilis

Perbarui `release.json`, tautan/versi/checksum pada `public/index.html`, dan
catatan rilis di FAQ. Masukkan APK yang sudah disetujui, jalankan build dan
tes, cek hasil unduh dari hosting, lalu deploy. Jangan mengganti isi versi
rilis lama diam-diam. Screenshot memakai data contoh; tidak memuat data
pengguna asli. Font menyertakan lisensi OFL.
