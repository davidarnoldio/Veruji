# Veruji AI Backend

Backend perantara aman antara aplikasi Flutter **Veruji** dan **Gemini API** (`@google/genai`).
API key Gemini **hanya disimpan di server**, tidak pernah ditaruh di aplikasi mobile.

## Menjalankan Secara Lokal

1. Masuk ke folder `backend`:
   ```powershell
   cd backend
   npm install
   ```
2. Salin `.env.example` menjadi `.env`, lalu isi `GEMINI_API_KEY` kamu:
   ```powershell
   Copy-Item .env.example .env
   ```
3. Jalankan server:
   ```powershell
   npm run dev
   ```
   Server aktif di `http://localhost:8080` (untuk emulator Android, akses melalui `http://10.0.2.2:8080`).

## Menyambungkan dari Flutter

Jalankan Flutter dengan flag `--dart-define`:
```powershell
# Emulator Android
flutter run --dart-define=VERUJI_API_BASE_URL=http://10.0.2.2:8080

# Chrome / Desktop / HP fisik (ganti IP lokal komputer)
flutter run --dart-define=VERUJI_API_BASE_URL=http://localhost:8080
```

Jika `VERUJI_API_BASE_URL` tidak diatur atau backend sedang tidak aktif, aplikasi Flutter otomatis memakai *fallback* lokal agar tetap dapat diuji tanpa crash.
