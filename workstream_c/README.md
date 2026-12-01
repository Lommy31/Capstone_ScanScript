# ScanScript – Workstream C (UI, Correction & Export)

App Flutter (Android) untuk layar ScanScript. Integrasi ke Workstream A/B lewat
interface `ScanPipeline`: `ServerScanPipeline` (server A + `PaddleOcrEngine`
dari B) atau `MockScanPipeline` (tanpa server).

## Menjalankan

```bash
cd workstream_c
flutter pub get
flutter analyze
flutter test
# Mode demo: riwayat contoh di memori + pipeline mock (tanpa server)
flutter run --dart-define=SCANSCRIPT_DEMO=true
# Pipeline mock, riwayat sqflite
flutter run --dart-define=SCANSCRIPT_MOCK=true
# End-to-end dengan server A & B (ganti IP laptop)
flutter run \
  --dart-define=SCANSCRIPT_PREPROCESS_URL=http://192.168.1.10:8000 \
  --dart-define=SCANSCRIPT_OCR_URL=http://192.168.1.10:8002
```

Menyalakan server di laptop (root repo, `pip install -r requirements.txt`):

```bash
python preprocessing_server.py                         # A, port 8000
uvicorn paddle_api:app --host 0.0.0.0 --port 8002      # B, port 8002
```

HP dan laptop harus di Wi-Fi yang sama. Cek dari browser HP:
`http://<IP>:8000/health` dan `http://<IP>:8002/health`.

> `test/data/sqflite_history_repository_test.dart` memakai `sqflite_common_ffi`.
> Di Linux perlu `libsqlite3` (`sudo apt install libsqlite3-dev`); Windows/macOS
> tidak perlu apa-apa.

## Status per layar

| Layar | Status |
|---|---|
| Fondasi (tema, model kontrak, config, pipeline, riwayat) | ✅ |
| Beranda (7 state desain) | ✅ |
| Preview + Processing + adapter A/B | ✅ |
| Hasil (koreksi, autosave, Salin, Simpan .txt) | ✅ |
| Riwayat (grup tanggal, geser hapus, foto hilang) | ✅ |

## Struktur

```
lib/
  app.dart, app_scope.dart (DI), app_routes.dart (navigasi terpusat)
  config/    AppConfig – satu-satunya pembaca assets/config.json
  models/    BoundingBox, PreprocessResult (A), OcrResult/OcrLine (B), ScanRecord
  services/  ScanPipeline (+mock), ConfidenceFlagger, ImageInputService
  data/      HistoryRepository (+in-memory, +sqflite), demo_records
  screens/   app_shell (tab + alur kamera/galeri), home/
  widgets/   AppButton, StatusSheet, Mascot, NoteList*, ScanBottomNav, ...
  theme/     AppColors, AppSpacing/AppRadius, AppTextStyles, AppTheme
```

State management: `ChangeNotifier` + `ListenableBuilder` (bawaan Flutter).
Navigasi: `Navigator` + `MaterialPageRoute`, semua lewat `AppRoutes`.

## Layar Hasil (sesi 3)

* Penanda baris dihitung `FlagTracker` (memakai `ConfidenceFlagger` +
  threshold config). Penanda melekat pada **isi baris**: begitu baris
  bertanda diubah, penandanya hilang (dianggap sudah dicek); bila dikembalikan
  persis seperti semula, penanda muncul lagi.
* Autosave 0,8 detik setelah berhenti mengetik; keluar layar = simpan
  langsung; bila gagal, muncul konfirmasi "Perubahan belum tersimpan".
* "Simpan .txt" → `Download/ScanScript/ScanScript_<3-kata>_<yyyyMMdd-HHmm>.txt`,
  UTF-8 tanpa BOM. Android 10+ lewat MediaStore (tanpa izin); Android 9-
  butuh izin penyimpanan (diminta otomatis saat pertama menyimpan).

## Layar kamera (revisi 1 Des)

* Tombol "Pilih dari galeri" di Beranda dihapus. Pindai → `CameraScreen`
  (package `camera`): pratinjau + bingkai hijau, hint, tombol **Galeri** di
  kiri dan tombol jepret di tengah.
* Izin kamera ditolak → kembali ke Beranda dengan sheet "Kamera belum
  diizinkan" (Buka Pengaturan / Pilih dari galeri). Kamera tidak tersedia →
  pesan di layar kamera, Galeri tetap bisa dipakai.
* Diuji lewat `CameraService` palsu (`FakeCameraService` di test/helpers.dart).

## Riwayat (sesi 4)

* Semua catatan dikelompokkan per hari kalender lokal HP ("Hari ini",
  "Kemarin", "18 Nov"), terbaru di atas; `ListView.builder` + thumbnail
  `cacheWidth` 144 px.
* Item memakai `NoteListItem.forRecord` — komponen yang sama dengan Beranda.
* Geser kiri → konfirmasi → hapus record **lalu** folder foto
  `<docs>/scans/<id>/` (asli + hasil perapian). Tanpa "Urungkan" (desain:
  dihapus permanen).
* Foto yang dihapus dari luar app dicek lewat `PhotoStore.exists`: thumbnail
  ikon foto rusak, layar Hasil menampilkan keterangan; teks tetap bisa
  disunting & diekspor.

## Batas waktu

| Langkah | Nilai | Tempat |
|---|---|---|
| Tunggu job OCR di B | `ocr_timeout_ms` (60 dtk) | `assets/config.json` → `PaddleOcrEngine(maxProcessingDuration:)` |
| Pengaman klien C untuk OCR | batas OCR + 15 dtk | `AppConfig.ocrClientSafetyMargin` |
| Preprocessing (A) | 45 dtk | `AppConfig.preprocessTimeout` |
| Health check server OCR | 5 dtk | `AppConfig.serverHealthTimeout` |

Panduan menjalankan lengkap (server + app): `../CARA_MENJALANKAN.md`.

## Catatan

* `assets/config.json` adalah **salinan** `workstream_b/assets/config.json`
  (Flutter tidak bisa membaca aset di luar package). Test
  `app_config_test.dart` gagal bila keduanya berbeda.
* Penandaan baris "perlu dicek" dihitung ulang di app dengan threshold dari
  config. Flag `low_confidence` dari backend disimpan tetapi tidak dipakai.
* Font desain (rounded, mirip Nunito) belum dibundel; sementara pakai font
  sistem. Untuk menambahkan: taruh `.ttf` di `assets/fonts/`, daftarkan di
  `pubspec.yaml`, set `fontFamily` di `AppTheme`.
* Tombol "Buka Pengaturan" memakai MethodChannel `scanscript/app_settings`
  di `MainActivity.kt` (tanpa dependency tambahan).
