# Laundry Management System – Aplikasi Manajemen Laundry

Aplikasi operasional laundry berbasis Flutter yang dapat dijalankan sebagai web
app dan memiliki tampilan responsif untuk layar laptop maupun smartphone.

## Menjalankan aplikasi

```powershell
flutter pub get
flutter run -d chrome
```

Untuk membuat bundle web:

```powershell
flutter build web
```

## Akun demo

- Tanpa konfigurasi Firebase, admin demo: `admin` / `admin123`
- Tanpa konfigurasi Firebase, pelanggan demo: `pelanggan` / `pelanggan123`
- Dengan Firebase aktif, masuk memakai email/password Firebase Authentication.
  Role dibaca dari Firestore `users/{uid}` (`role: admin` atau `role:
  customer`; pelanggan juga memerlukan `customerId`).

Admin dapat mengelola layanan, laporan, dan pengaturan usaha serta mencatat
transaksi, pelanggan, status pengerjaan, pembayaran, dan pengambilan. Akun
pelanggan hanya dapat melihat profil dan pesanan yang terhubung ke akun Firebase
mereka; fitur pengelolaan admin tidak tersedia untuk peran ini. Pelanggan dapat
memilih layanan, melihat harga, mengisi detail penyerahan, memeriksa ringkasan
checkout, dan membuat pesanan. Data contoh pelanggan dan pesanan tidak
ditampilkan; profil demo baru tersimpan sebagai pelanggan setelah pesanan dibuat.
Pesanan dari pelanggan berstatus menunggu konfirmasi hingga admin menyetujui
atau menolaknya dari menu Pesanan & Pelanggan. Statistik operasional pesanan
hanya menghitung pesanan yang sudah diterima admin.

## Fitur yang tersedia

- Dashboard dengan ringkasan pesanan, pendapatan, pembayaran, dan grafik 7 hari.
- Dashboard pelanggan menampilkan jumlah pesanan aktif, sedang diproses, serta
  siap diambil, termasuk petunjuk saat belum ada pesanan siap diambil.
- CRUD pelanggan dan layanan laundry.
- Nomor transaksi otomatis, kalkulasi harga, catatan, serta nota yang dapat
  dilihat, disalin, dan dicetak.
- Alur status pengerjaan, pembayaran bertahap, pencarian transaksi, dan
  konfirmasi pengambilan.
- Menu Pesanan & Pelanggan menggabungkan tab Daftar Pesanan dan Data Pelanggan.
  Admin dapat mengelola status pesanan, mencari dan memfilter pesanan, serta
  mengelola profil pelanggan beserta jumlah dan riwayat pesanan mereka.
- Daftar Pesanan menampilkan nomor transaksi, pelanggan dan telepon, layanan,
  jumlah, total, pembayaran, status, tanggal masuk, serta estimasi selesai.
  Menu Riwayat hanya menampilkan transaksi yang selesai, termasuk tanggal
  selesai jika sudah tercatat.
- Admin dapat menandai pesanan siap diambil; waktu kesiapan tampil pada
  dashboard dan daftar pesanan pelanggan. Pelanggan mengonfirmasi sendiri
  setelah mengambil pesanan; admin memantau statusnya.
- Katalog laundry kiloan dan satuan dengan harga yang dapat diatur admin.
- Checkout pelanggan dengan pilihan pembayaran Tunai atau QRIS.
- Pesanan Saya menampilkan tanggal masuk dan estimasi selesai, status pembayaran
  terpisah dari status pengerjaan, tahapan progres, nota, serta konfirmasi
  pengambilan oleh pelanggan.
- Unggah bukti QRIS, status menunggu verifikasi, serta persetujuan atau
  penolakan bukti oleh admin.
- Pengaturan QRIS khusus admin: preview, simpan, ganti, dan hapus gambar resmi.
  Dengan Firebase aktif, gambar disimpan di Firebase Storage dan metadatanya
  di Firestore. Mengganti QRIS tidak otomatis menghapus gambar sebelumnya dari
  Storage; hapus QRIS aktif secara manual jika memang ingin menonaktifkannya.
  Tanpa Firebase, QRIS disimpan lokal di perangkat/browser.
- Pembayaran pelanggan menggunakan QRIS tersimpan dan mengirim bukti untuk
  diverifikasi admin. Aplikasi tidak membuat QRIS.
- Laporan pendapatan harian, mingguan, dan bulanan berdasarkan waktu pembayaran
  terverifikasi, grafik dengan pilihan periode dan tanggal, serta ekspor CSV.
- Pengaturan profil usaha dan logout.
- Data pelanggan dan pesanan dimulai kosong; katalog layanan tersedia untuk
  membantu pengujian pemesanan.

## Penyimpanan dan batas penggunaan

Tanpa konfigurasi Firebase, data disimpan di perangkat/browser melalui
`shared_preferences`. Dengan Firebase aktif, pelanggan, layanan, pesanan,
status pengerjaan, profil usaha, dan pembayaran disimpan di Cloud Firestore
serta diperbarui lintas perangkat. Admin pertama kali memigrasikan data lokal
yang belum ada di Firestore; dokumen cloud yang sudah ada tidak ditimpa.

QRIS resmi disimpan di Firebase Storage dan metadatanya di Firestore
(maksimal 5 MB). Bukti QRIS disimpan di Firebase Storage, dengan status
verifikasi di Firestore (maksimal 1,5 MB). Tanpa Firebase, QRIS dan bukti
pembayaran tersimpan lokal.

### Menyiapkan Firebase

1. Buat proyek Firebase, aktifkan Email/Password di Authentication, Firestore,
   dan Firebase Storage.
2. Deploy `firestore.rules` dan `storage.rules`:

   ```powershell
   firebase deploy --only firestore:rules,storage
   ```

3. Buat akun admin/pelanggan di Firebase Authentication. Di Firestore, buat
   `users/{uid}` untuk setiap akun. Contoh admin: `{"role":"admin","name":"Admin"}`
   dan pelanggan: `{"role":"customer","customerId":"PLG-001","name":"Nama"}`.
   Buat dokumen role melalui Firebase Console atau Admin SDK tepercaya; aturan
   menolak pembuatan/perubahan role dari aplikasi.
4. Jalankan web dengan konfigurasi aplikasi Firebase dari Firebase Console:

   ```powershell
   flutter run -d chrome `
     --dart-define=FIREBASE_API_KEY=... `
     --dart-define=FIREBASE_PROJECT_ID=... `
     --dart-define=FIREBASE_MESSAGING_SENDER_ID=... `
     --dart-define=FIREBASE_STORAGE_BUCKET=... `
     --dart-define=FIREBASE_WEB_APP_ID=... `
     --dart-define=FIREBASE_AUTH_DOMAIN=...
   ```

   Build produksi harus memakai `--dart-define` yang sama. Untuk Android, iOS,
   atau macOS, berikan app ID platform terkait melalui
   `FIREBASE_ANDROID_APP_ID`, `FIREBASE_IOS_APP_ID`, atau
   `FIREBASE_MACOS_APP_ID`. Jangan memasukkan service-account key ke aplikasi.

Akun demo hanya aktif tanpa konfigurasi Firebase. Setelah Firebase aktif,
autentikasi dan role divalidasi oleh Firebase. Firestore Rules membatasi data
pesanan pelanggan ke pemilik akun, memberi akses pengelolaan kepada admin, dan
Storage Rules membatasi akses bukti pembayaran. Deploy rules sebelum memakai
fitur sinkronisasi. Verifikasi QRIS tetap dilakukan admin secara manual.
