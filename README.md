# Bengkel Levi

Website statis Bengkel Levi — servis dan perbaikan mobil di Pontianak.

## Tujuan situs

Menampilkan informasi layanan bengkel, cara menghubungi, dan lokasi, lalu mengarahkan
pengunjung ke WhatsApp sebagai jalur utama pemesanan. Tidak ada backend, database,
atau sistem booking daring.

## Kontak

- WhatsApp: `6287811128333` (tampil `0878-1112-8333`)
- Telepon: `087811128333`
- Alamat: `Gg. Dwikora, Batu Layang, Kec. Pontianak Utara, Kota Pontianak, Kalimantan Barat 78244`
- Jam buka: `Senin–Sabtu, 08.00–17.00`
- Lokasi: Google Maps `https://maps.app.goo.gl/GsUKcRPkDSxs4SqL7`

## Teknologi

HTML, CSS, dan JavaScript statis tanpa framework, tanpa build step, tanpa dependensi
runtime. Halaman bisa langsung dibuka lewat server statis.

## Folder deploy

Root deploy Vercel adalah repo root. Situs statis ada di root:

```
index.html
booking.html
booking-status.html
admin.html
sitemap.xml
robots.txt
googledd3b2a027654fcd8.html   # verifikasi Google
assets/
├── css/style.css
└── js/
    ├── main.js
    ├── booking.js
    ├── admin.js
    └── config.js
```

`supabase/`, `README.md`, dan `assets/brand-guidelines.md` bukan bagian dari halaman publik.

## Aset gambar

Banner dan gambar OG sudah dikonversi ke WebP. PNG asal (hero, wide, OG) dihapus
karena tidak dirujuk siapa pun; og-image juga menyediakan versi `.jpg` karena
sebagian crawler sosial hanya menerima JPEG.

| File | Ukuran | Dipakai |
| --- | --- | --- |
| `assets/images/banners/og-image.jpg` | 105 KB | meta `og:image` dan `twitter:image` |
| `assets/images/banners/og-image.webp` | 38 KB | meta `og:image` (versi WebP) |
| `assets/images/banners/banner-hero.webp` | 76 KB | belum dipakai halaman |
| `assets/images/banners/banner-wide.webp` | 13 KB | belum dipakai halaman |

`assets/images/banners/banner-card.png` (386 KB) belum dioptimalkan; ikut PR terpisah.

### Logo WebP (dipakai)

`assets/images/logo/logo-full-web.webp` — 48.516 byte (47,4 KB), 560×511.
Dipakai di hero dan blok about `index.html` (atribut `width="560" height="511"`).
File PNG `logo-full-web.png` dan `logo-full.png` tetap ada di repo, tidak diubah
dan tidak dihapus.

## Verifikasi lokal

```bash
cd /path/to/repo
python3 -m http.server 8000
# buka http://localhost:8000
```

Situs statis ini tidak memakai build step atau dependensi runtime.

## Catatan

- Jangan menambah data pribadi ke repo publik.
- Perubahan Supabase dibuat sebagai migrasi baru.
- Root deploy Vercel adalah repo root.
- Cloudflare migration tidak termasuk pekerjaan ini.
