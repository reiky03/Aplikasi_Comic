<p align="center">
  <img src="assets/branding/kizen_mark.png" width="110" alt="Kizen Logo" style="border-radius: 22px;" />
</p>

<h1 align="center">Kizen 📖</h1>

<p align="center">
  <b>Aplikasi baca manga, manhwa & manhua yang enteng, simpel, dan bebas iklan nyampah.</b><br>
  Dibikin khusus buat Android & iOS.
</p>

<p align="center">
  <a href="https://github.com/reiky03/Aplikasi_Comic/releases/download/v2.0.1/kizen-v2.0.1.apk">
    <img src="https://img.shields.io/badge/Download-APK%20Android%20(v2.0.1)-38bdf8?style=for-the-badge&logo=android&logoColor=white" alt="Download APK" />
  </a>
  <a href="https://github.com/reiky03/Aplikasi_Comic/releases/latest">
    <img src="https://img.shields.io/github/v/release/reiky03/Aplikasi_Comic?color=10b981&label=Rilis%20Terbaru%20(v2.0.1)&style=for-the-badge" alt="Rilis Terbaru" />
  </a>
  <img src="https://img.shields.io/badge/Versi-v2.0.1-6366f1?style=for-the-badge" alt="Versi Saat Ini" />
</p>

---

## ⚡ Kenapa Kizen?

Jujur aja, aplikasi ini awalnya dibuat karena capek tiap mau baca komik di browser selalu kena iklan pop-up yang gak abis-abis, situs yang suka ganti domain tiba-tiba, atau aplikasi baca yang terlalu berat dan penuh bloatware.

Kizen hadir buat bikin pengalaman maraton komik jadi tenang dan sat-set. Mulai seri **v2.0** (termasuk **v2.0.1**), Kizen dilengkapi pencarian & filter genre instan ala Mihon yang otomatis membaca daftar genre asli dari website sumbernya serta mesin parsing multi-website yang jauh lebih fleksibel — tinggal cari komik, simpan ke library, dan baca dengan nyaman di mata.

---

## ✨ Fitur-Fitur Seru

- 🏷️ **Filter & Navigasi Genre Dinamis Ala Mihon**: Daftar genre di bar filter dan *Filter Sheet* otomatis ditarik langsung sesuai genre yang disediakan website komik masing-masing (plus fallback standar bila web diblokir), ketuk chip genre langsung di detail komik untuk mencari sejenis di sumbernya, lengkap dengan kombinasi cari judul + genre.
- 🧠 **Smart Multi-Website Parser Fleksibel**: Mendukung berbagai tema & framework web komik (WordPress MangaThemesia/Madara/NatsuID, SvelteKit, Next.js App Router, Nuxt, Blogspot/Blogger, hingga situs custom CSS/Tailwind lewat *Homepage Self-Discovery* & *Heuristic Reader Density*).
- 📜 **Reader Ultra-Mulus & Hemat Memori (Webtoon & Halaman)**: Scroll vertikal super lancar buat manhwa dengan precache pintar dan kontrol aspect ratio, atau mode lembar per-halaman buat manga, lengkap dengan bookmark panel favorit.
- 🛡️ **Kizen VPN Bawaan (DoH & SNI)**: Gak perlu download VPN luar, cukup 1-tap di layar bacaan buat langsung buka web komik yang keblokir, dan otomatis berhenti saat app ditutup agar hemat baterai.
- 📚 **Library & Swap Koleksi**: Kelompokkan komik sesukamu, tinggal geser/swap layar kanan-kiri buat pindah antar koleksi, plus sinkronisasi bab terbaru otomatis.
- 🧩 **Support Ekstensi (Ala Mihon/Tachiyomi)**: Bebas pasang berbagai repo ekstensi GitHub buat akses ribuan komik, atau tinggal tempel link web komik favoritmu di Sumber Saya.
- 🔓 **Anti-Cloudflare & Deteksi Pengalihan Domain**: Gak pusing lagi web komik tiba-tiba pindah domain atau nyangkut di Cloudflare, Kizen otomatis menangani sesi dan domain barunya.
- ☁️ **Login Google & Cloud Sync**: Data library dan riwayat baca tersimpan aman di cloud Firebase. Ganti HP? Tinggal login ulang dan semua komikmu balik lagi.
- 🚀 **Update Otomatis In-App**: Ada versi baru? Bisa langsung cek dan download update aplikasinya dari menu Pengaturan tanpa repot bolak-balik browser.
- 🌓 **Desain Gelap yang Adem**: Tampilan obsidian modern yang clean, enteng, dan gak bikin mata perih pas maraton baca komik tengah malam.

---

## 💡 Tips Menambahkan Sumber Komik

Ada dua cara gampang buat nambahin komik di Kizen:

1. **Lewat Repositori Ekstensi (Ala Mihon / Tachiyomi)**:
   - Buka menu **Jelajahi** > tab **Repository**, lalu tambahkan URL repo ekstensi pihak ketiga (format repo GitHub ala Mihon/Tachiyomi). Kamu bisa langsung pasang beragam ekstensi sumber komik siap pakai dari berbagai bahasa.
   - Kalau ada ekstensi yang error atau gagal saat dipakai, kabari aja di **[GitHub Issues](https://github.com/reiky03/Aplikasi_Comic/issues)** biar kita cek dan perbaiki!
2. **Tambah Link Web Sendiri (Sumber Saya)**:
   - Buka menu **Jelajahi** > tab **Sumber Saya** > tekan tombol **Tambah**.
   - Salin dan tempel link halaman depan/home situsnya (contoh: `https://namasitus.com`), lalu tekan **Test Sumber**.
   - Kalau pas di-test ternyata gagal atau websitenya belum didukung, kabari aja link situsnya lewat **[GitHub Issues](https://github.com/reiky03/Aplikasi_Comic/issues)** biar bisa segera diperbaiki dan ditambahkan parser-nya!

---

## 📲 Cara Download & Pasang (Android)

1. Klik tombol **[Download APK](https://github.com/reiky03/Aplikasi_Comic/releases/download/v2.0.1/kizen-v2.0.1.apk)** di atas (Versi 2.0.1).
2. Buka file `kizen-v2.0.1.apk` yang sudah didownload di HP kamu.
3. Kalau ada peringatan *"Izinkan instalasi dari sumber tidak dikenal"*, centang izinkan/lanjutkan.
4. Buka **Kizen** dan langsung nikmati maraton komik favoritmu tanpa gangguan!

---

## ☕ Catatan & Penafian

Kizen adalah proyek pribadi open source yang dibuat untuk tujuan belajar dan kenyamanan membaca pribadi. Kizen tidak meng-host atau menyimpan file gambar komik apa pun di server sendiri; semua konten diambil langsung dari website publik atau ekstensi sumber yang kamu tambahkan.

Tetap dukung author dan penerbit resmi komiknya ya! Kalau nemu bug atau punya saran fitur seru, langsung aja buka **[GitHub Issues](https://github.com/reiky03/Aplikasi_Comic/issues)**. Selamat maraton! 🚀
