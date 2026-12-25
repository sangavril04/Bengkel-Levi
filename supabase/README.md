# Booking data (Supabase)

Dua halaman baru:

- `booking.html` — form permintaan servis.
- `admin.html` — login dan manajemen status.

Form memakai RPC database `public.create_booking`, bukan akses langsung tabel `bookings`. Kapasitas dan validasi berjalan di database, jadi penolakan tidak bisa dilewati dari frontend.

Aturan yang sudah dipakai:

- Global: maks. 20 permintaan/hari.
- Per nomor telepon: maks. 5 permintaan/hari, termasuk permintaan daftar tunggu.
- Reset per tanggal WIB (`Asia/Jakarta`).
- Status awal: `menunggu`.
- Status lain: `belum_dikonfirmasi`, `sudah_dikonfirmasi`, `sedang_dikerjakan`, `selesai`, `dibatalkan`.
- Retensi: penghapus/dianonimkan 1 bulan sejak `created_at`.
- Daftar tunggu: tidak dihitung dalam kuota 20/hari, tapi ikut batas 5 pesan per nomor.

## Setup admin

1. Buat akun auth di Supabase Dashboard > Authentication > Users untuk Anda dan Ayah.
2. Masukkan email masing-masing ke `staff_roles`:

```sql
insert into public.staff_roles (user_id, role)
select id, 'admin' from auth.users where email = 'email-anda@contoh.com';

insert into public.staff_roles (user_id, role)
select id, 'owner' from auth.users where email = 'email-ayah@contoh.com';
```

3. Buka `admin.html` dan login.

## Follow-up admin dan retensi

Sudah dipasang di database:

- `run_admin_followups()` berjalan setiap 5 menit.
  - Setelah 30 menit: `admin_alert_30_at` diisi.
  - Setelah 1 jam: `follow_up_admin_at` diisi.
  - Hanya untuk status `menunggu`/`belum_dikonfirmasi`.
- `purge_old_bookings()` dijalankan harian pukul 02.00 WIB dan menghapus booking lebih dari 1 bulan sejak `created_at`.
- Dashboard admin punya filter “Perlu tindakan” dan badge “Perlu tindakan”.
- Ini alert di dashboard/database. Pengiriman email/WhatsApp otomatis belum ada karena channel belum dikonfigurasi.

Catatan retensi: penghapus di sistem utama tidak otomatis menghapus cadangan backup; sebutkan retensi backup secara terpisah.

## Catatan PostgREST

Fungsi RPC memakai parameter bernama `p`. Klien memanggil dengan wrapper:

```js
supabase.rpc("create_booking", { p: payload })
```

Jangan kirim `payload` langsung; tanpa wrapper bisa menghasilkan `PGRST202` walaupun fungsi ada di database.

## Cek cepat

```bash
curl -sS -o /dev/null -w '%{http_code}\n' \
  -X POST 'https://<project-ref>.supabase.co/rest/v1/rpc/create_booking' \
  -H "apikey: <publishable-key>" \
  -H 'Content-Type: application/json' \
  --data '{"customer_name":"Tes","phone":"081200000000","service":"Test","consent":false}'
```

Harus mengembalikan error `Persetujuan data wajib` (bukan `PGRST202`). Kalau `PGRST202`, schema cache Supabase perlu refresh/delay beberapa detik setelah fungsi dibuat.

## Catatan

- Form belum memakai Edge Function; validasi dan kapasitas di RPC database. Ini sengaja dipakai agar penolakan dan hitung kapasitas atomik tanpa menyimpan service-role key di client.
- Follow-up otomatis admin belum terpasang. Baru ada UI admin.
- Daftar tunggu belum punya form terpisah; schema siap dipakai.
- Klien memakai publishable key; service role tidak disimpan di frontend.