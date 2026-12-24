# Savero & Soffie Desktop (Pure Rust — Windows x64)

Native Windows desktop companion untuk **Savero & Soffie**, ditulis 100% dalam **Rust** (`Dioxus 0.7 Desktop` + WebView2 bawaan Windows, nol Node.js/Electron/Chromium terbundel) dan terhubung real-time ke backend **Supabase** yang sama dengan aplikasi iOS.

## Fitur Utama
- **WhatsApp Desktop Split Chat:** Pane kiri daftar thread (Pasangan dengan animasi SVG Streak Flame + Mimo AI) & pencarian, pane kanan ruang obrolan langsung, balasan, reaksi, `/nonton`, `/bioskop`, serta LiveKit Voice/Video Call overlay.
- **Spotify Desktop Music:** Layout 3-kolom + playback deck permanen bawah, streaming langsung YouTube Music InnerTube via local Rust loopback proxy (zero-CORS), panel kanan `[Poster | Vinyl + Tonearm | Official MV + Lirik blur tanpa bingkai]`, dan sinkron *Listen Together Jam* dengan iPhone.
- **Netflix Desktop Cinema:** Hero widescreen, strip filter platform (`Netflix`, `Prime Video`, `Disney+`, `Apple TV+`, `Max`, `Crunchyroll`, `Vidio`, `Viu`), *Continue Watching* gabungan Savero & Soffie dengan chibi badge, *My List*, *You May Also Like*, *Comments*, serta Theater Player 8 provider (tanpa HTML `sandbox`, dilindungi WebView2 Navigation & Popup Shield + auto-subtitle OpenSubtitles v3/v2 + PiP Mini-Player + *Watch Together*).
- **Kita (Us), Agenda & Color Studio:** Liquid Heart harian, Morning Briefing (1-klik tutup), Instant Check-in, Galeri Memori Lightbox, Jadwal Shift, Prediksi Siklus, Wishlist, dan 6 tema resmi 1:1 `ThemeEngine.swift`.
- **Installer 1-Klik & Auto-Update GitHub:** Setiap push ke `main` yang mengubah `desktop/**` otomatis mem-build `SaveroSoffie-Setup-latest.exe` (NSIS per-user tanpa UAC + auto-fetch WebView2 jika belum ada) + `latest.json` (SHA-256) di GitHub Releases. Aplikasi memeriksa update otomatis, memverifikasi SHA-256, dan memasang + membuka ulang secara senyap.

## Pengembangan Lokal
Pastikan `.env` di root repo (`d:\Savero-Soffie\.env`) berisi `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, dan `VITE_TMDB_API_KEY`:

```powershell
cargo test --manifest-path desktop\Cargo.toml --workspace
cargo run --manifest-path desktop\Cargo.toml --bin savero-soffie
```

## Rilis & Auto-Update (GitHub Actions)
Push perubahan di `desktop/**` ke branch `main` (atau tag `desktop-vX.Y.Z`) untuk memicu `.github/workflows/desktop-windows-release.yml`. Unduh `SaveroSoffie-Setup-latest.exe` dari halaman **GitHub Releases** — instalasi cukup sekali, pembaruan berikutnya berjalan otomatis di dalam aplikasi.

*UI crafted with `impeccable`, `apple-hig`, and `unslop` by `@heydamir`.*
