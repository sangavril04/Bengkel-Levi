# Bengkel Levi

Website statis Bengkel Levi — servis dan perbaikan mobil di Pontianak.

## Keterangan situs

- Halaman utama: layanan, cara kontak, lokasi, dan jam buka.
- Formulir booking: membuat permintaan servis, divalidasi server, lalu mengarahkan ke halaman status.
- Admin: login staff, melihat permintaan, dan mengubah status.
- Status: dicek berdasarkan referensi booking via RPC, tanpa data pelanggan.
- Backend: Supabase (Postgres, RLS, RPC, pg_cron). Tidak ada aplikasi server sendiri.

## Kontak

- WhatsApp: `6287811128333` (tampil `0878-1112-8333`)
- Telepon: `087811128333`
- Alamat: `Gg. Dwikora, Batu Layang, Kec. Pontianak Utara, Kota Pontianak, Kalimantan Barat 78244`
- Jam buka: `Senin–Sabtu, 08.00–17.00`
- Lokasi: Google Maps `https://maps.app.goo.gl/GsUKcRPkDSxs4SqL7`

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
Aset gambar/logo ada di `assets/images/`.

## Supabase

Migrasi ada di `supabase/migrations/`. Semua versi migrasi wajib unik (timestamp unik per file). Terapkan sesuai urutan nama file; jangan edit migrasi lama. `20261226030000_booking_validation.sql` harus berjalan sebelum `20261226040000_security_pr_b.sql`, dan `security_pr_b` tidak boleh menimpa `create_booking` dengan versi tanpa validasi/honeypot. Migrasi `20261227010000_disable_purge_old_bookings.sql` mematikan cron lama `bengkel-purge-old-bookings` secara idempoten. **Jangan jalankan `supabase db push` ke produksi sebelum riwayat `supabase_migrations.schema_migrations` diselaraskan** (lihat rencana repair di PR ini). Backup dan rollback memerlukan definisi fungsi/policy/grant/cron serta data yang relevan.

## Verifikasi lokal

```bash
cd /path/to/repo
python3 -m http.server 8000
# buka http://localhost:8000
```

Situs statis ini tidak memakai build step atau dependensi runtime.

## Deploy otomatis

Deploy ke Vercel otomatis saat push ke `main` (koneksi Vercel ke GitHub repo). PR dapat memiliki preview deployment.

> Menjalankan lokal tetap bisa terhubung ke database produksi karena file JS mengkonfigurasi URL Supabase dan key publik. Jangan commit key `service_role` atau secret apa pun.

## Pembersihan

Sisa React/Vite lama (`src/`, `package.json`, `package-lock.json`), `measure.js`, `measure.py`, dan file `*,` sudah dihapus. Folder `bengkel-levi-website (2)/` juga sudah dipindah isinya ke repo root dan dihapus.

## Catatan

- Jangan menambah data pribadi ke repo publik.
- Perubahan Supabase dibuat sebagai migrasi baru.
- Root deploy Vercel adalah repo root.
- Cloudflare migration tidak termasuk pekerjaan ini.