# Bengkel Levi

Website statis Bengkel Levi — servis dan perbaikan mobil di Pontianak.

## Tujuan situs

Menampilkan informasi layanan bengkel, cara menghubungi, dan lokasi, lalu mengarahkan
pengunjung ke WhatsApp sebagai jalur utama pemesanan. Tidak ada backend, database,
atau sistem booking daring.

## Kontak

- WhatsApp: `6287811128333` (tampil `0878-1112-8333`)
- Telepon: `087811128333`
- Alamat: menunggu alamat final user (baris alamat disembunyikan dari tampilan publik)
- Jam buka: `08.00–17.00` (hari buka belum ditentukan user, jadi tidak ditampilkan)
- Lokasi: Google Maps `https://maps.app.goo.gl/GsUKcRPkDSxs4SqL7`

## Teknologi

HTML, CSS, dan JavaScript statis tanpa framework, tanpa build step, tanpa dependensi
runtime. Halaman bisa langsung dibuka lewat server statis.

## Folder yang di-deploy

`bengkel-levi-website (2)/` — ini folder root untuk deploy. Isinya:

```
bengkel-levi-website (2)/
├── index.html          # halaman satu-satunya
├── sitemap.xml
├── robots.txt
└── assets/
    ├── css/style.css
    ├── js/main.js
    └── images/         # banner, favicon, logo
```

Sisa folder di root repo (misalnya `src/`) bukan bagian dari hasil deploy.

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
cd "bengkel-levi-website (2)"
python3 -m http.server 8000
# buka http://localhost:8000
```

## Usulan PR terpisah (belum dikerjakan)

- Pembersihan sisa React/Vite: folder `src/`, `package.json`, `package-lock.json`.
- Penggantian nama folder `bengkel-levi-website (2)/` menjadi nama tanpa spasi dan
  kurung, sekaligus pembaruan path aset dan konfigurasi deploy.
- Penggantian domain final: canonical di `index.html`, `sitemap.xml`, `robots.txt`, `og:url`,
  `og:image`, dan `url` pada JSON-LD. Saat ini memakai kandidat
  `https://bengkellevi.vercel.app/` (menunggu konfirmasi user).
- Pembersihan data contoh di `src/data/bengkelData.ts` (React sisa, tidak ikut deploy tapi
  repo ini publik): alamat contoh, WhatsApp contoh, rentang harga, dan testimoni
  Andi/Budi/Citra masih ada di sana.
- Penambahan hari buka, alamat, dan harga hanya setelah ada data final dari user.
