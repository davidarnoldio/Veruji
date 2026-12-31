# VERUJI — Aplikasi Persiapan Karier TI Berbasis AI

VERUJI adalah aplikasi persiapan karier teknologi informasi lintas platform (**Android, iOS, dan Web**) yang menggabungkan pemetaan arah karier berbasis CV, **Pusat Pembelajaran 10 Bab**, **Tes Kompeten** berbasis kriteria lowongan kerja dengan pengawasan kamera on-device, **Wawancara Verbal AI**, **Daily Quest UTC**, **Review H-1**, dan **Pelacak Lamaran (Job Tracker)**.

---

## Permasalahan & Target Pengguna

- **Permasalahan**: Banyak mahasiswa, lulusan baru, dan pencari kerja TI belum tahu bidang yang tepat, belajar terpisah dari kebutuhan lowongan kerja nyata, serta belum memiliki evaluasi jujur untuk mengukur kesiapan melamar.
- **Target Pengguna**: Mahasiswa TI, *fresh graduate*, dan *career switcher* (termasuk pemula) di bidang **Frontend**, **Backend**, **Mobile**, dan **UI/UX**.

---

## Alur Utama & Aturan Bisnis

1. **Autentikasi & Perekaman Wajah**: Registrasi Email + OTP Gmail atau Google Sign-In, pembuatan kata sandi, profil pengguna, dan perekaman profil wajah on-device.
2. **Pemetaan Arah Karier**: Unggah CV (`PDF`/`JPG`/`JPEG`) untuk 2 rekomendasi bidang (Utama & Alternatif) oleh Gemini AI tanpa menyimpan berkas mentah CV secara permanen, atau gunakan Tes Minat & Bakat / pilih manual.
3. **Konfirmasi & Penguncian Bidang**: Konfirmasi 2 langkah + pop-up pemberitahuan bidang terkunci. Pergantian bidang hanya terbuka di **0%** (belum belajar) atau **100%** (10 bab selesai). Progres tiap bidang bersifat independen.
4. **Pusat Pembelajaran (10 Bab) & Tes Belajar**: Passing grade **85** untuk membuka bab berikutnya. Menyelesaikan **minimal 6 bab (60%)** membuka **Tes Kompeten** (tanpa membuka pergantian bidang).
5. **Input Kriteria Lowongan & Analisis AI**: Input kriteria manual atau scan screenshot lowongan, dianalisis Gemini AI (`POST /api/jobs/analyze`), dan disimpan terpisah per perusahaan.
6. **Tes Kompeten (8 Soal · 90 Menit · 2–4–2)**:
   - **Kelompok Mudah**: 2 soal · 10 menit (600 dtk) · Bobot 10% (5 poin/benar) · Bonus `+0.25`/benar jika `< 510 dtk` (`08:30`).
   - **Kelompok Sedang**: 4 soal · 30 menit (1800 dtk) · Bobot 30% (7.5 poin/benar) · Bonus `+0.375`/benar jika `< 1530 dtk` (`25:30`).
   - **Kelompok Sulit**: 2 soal · 50 menit (3000 dtk) · Bobot 60% (30 poin/benar) · Bonus `+1.5`/benar jika `< 2550 dtk` (`42:30`).
   - Bonus maks **5 poin**, nilai akhir maks **100**, **passing grade 90** (evaluasi nilai aktual presisi milli-poin, tampilan 2 desimal), diskualifikasi = **0** tanpa bonus. Gagal dapat langsung mengulang dengan 8 soal baru tanpa remedial.
7. **Pengawasan Kamera (Proctoring)**: On-device via Google ML Kit (Android/iOS) dan MediaPipe Face Landmarker (Web). Anomali > **3 detik** (`> 3000 ms`) = 1 peringatan per kejadian berkelanjutan; **3 peringatan** = diskualifikasi nilai 0. Deteksi suara tidak aktif pada tes tertulis.
8. **Wawancara Verbal AI (5 Tahap · Maks. 20 Menit)**: Terbuka setelah lulus Tes Kompeten (`>= 90`) untuk lowongan terkait. Urutan wajib: Q1 Self Introduction (2m), Q2 Behavioral (3m), Q3 Technical (5m), Q4 Problem Solving (5m), Q5 Adaptive Follow-up (5m). Evaluasi berdasarkan data aktual tanpa nilai buatan.
9. **Daily Quest UTC & Review H-1**: Terbuka pukul **00:00 UTC (07:00 WIB)** setelah Tes Kompeten lulus dan Wawancara selesai (tanpa menunggu 24 jam). Tanpa countdown timer (durasi dicatat), hari terlewat menambah soal latihan, dan Review H-1 terbuka 1 hari sebelum jadwal wawancara perusahaan (opsional, boleh dilewati).

---

## Arsitektur & Technology Stack

- **Frontend**: Flutter & Dart (`lib/`, package internal `langkah_karier`) — Android, iOS, Web.
- **Backend**: Express.js + TypeScript (`backend/src/`) di Vercel Serverless.
- **AI**: Google Gemini API (`@google/genai`, dipanggil eksklusif dari backend).
- **Database & Auth**: Firebase Authentication + Cloud Firestore (`firestore.rules` + `firebase-admin` di backend).
- **Proctoring & Speech**: `google_mlkit_face_detection` (Android/iOS), MediaPipe (Web), `speech_to_text`.

---

## Instalasi & Menjalankan Lokal

### Frontend (Flutter)
```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

### Backend (Express TypeScript)
```bash
cd backend
npm ci
npm run build
npm test
npm run dev
```

### Environment Variables Backend (`backend/.env`)
```env
GEMINI_API_KEY=<kunci-gemini-api>
GEMINI_MODEL=gemini-3.5-flash-lite
GMAIL_USER=<email-pengirim-otp>
GMAIL_APP_PASSWORD=<app-password-gmail>
OTP_SIGNING_SECRET=<secret-hmac-otp>
FIREBASE_SERVICE_ACCOUNT_JSON=<opsional-json-service-account-firestore-admin>
```

---

## Build Release
```bash
flutter build apk --release
flutter build web --release --pwa-strategy=none
```

---

## Keterbatasan & Catatan Pengujian
- Build & penandatanganan native **iOS** memerlukan lingkungan **macOS + Xcode** (konfigurasi `ios/Podfile`, `ios/Runner/Info.plist`, dan `GoogleService-Info.plist` telah disiapkan).
- Persistensi sesi lintas cold-start instance Vercel memerlukan konfigurasi `FIREBASE_SERVICE_ACCOUNT_JSON` pada environment variable Vercel (fallback ke in-memory saat dijalankan lokal tanpa service account).
- Akurasi pengawasan kamera on-device dan Speech-to-Text memerlukan validasi pada perangkat fisik Android/iOS dalam mode `--profile`/`--release`.
