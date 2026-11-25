# Bengkel Levi

Website statis Bengkel Levi — servis dan perbaikan mobil di Pontianak.

## Tujuan situs

Menampilkan informasi layanan bengkel, cara menghubungi, dan lokasi, lalu mengarahkan
pengunjung ke WhatsApp sebagai jalur utama pemesanan. Tidak ada backend, database,
atau sistem booking daring.

## Kontak

- WhatsApp: `6287811128333`
- Telepon: `087811128333`
- Alamat: menunggu alamat final (belum diisi)
- Jam buka: Senin–Sabtu, 08.00–17.00

## Teknologi

HTML, CSS, dan JavaScript statis tanpa framework, tanpa build step, tanpa dependensi
runtime. Halaman bisa langsung dibuka lewat server statis.

## Folder yang di-deploy

`bengkel-levi-website (2)/` — ini folder root untuk deploy. Isinya:

```
bengkel-levi-website (2)/
├── index.html          # halaman satu-satunya
├── sitemap.xml
└── assets/
    ├── css/style.css
    ├── js/main.js
    └── images/         # banner, favicon, logo
```

Sisa folder di root repo (misalnya `src/`) bukan bagian dari hasil deploy.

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
- Penggantian domain final: canonical di `index.html` dan `sitemap.xml`.
