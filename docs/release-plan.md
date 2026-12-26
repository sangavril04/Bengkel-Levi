# Bengkel Levi — rencana rilis produksi (draf)

Status: draf, belum dieksekusi. Produksi tetap read-only sampai ada persetujuan.
Project produksi: `mvslizfzblssgcwohuty`. URL: `https://bengkellevi.vercel.app`.

## 0. Pra-syarat
- Backup: `pg_dump` public schema + auth (dashboard Supabase atau `pg_dump`), simpan di luar repo, uji restore.
- Migration 11 (privilege hygiene) diterapkan dan diuji; migration 12 (rate limit HMAC + RLS + cron) diterapkan/di-deploy, tetapi uji live Turnstile/batas IP menunggu secret dashboard (`TURNSTILE_SECRET`, `RATE_LIMIT_HMAC_SECRET`).
- Urutan deploy: (1) migration 12, (2) Edge Function `create-booking`, (3) set secret dashboard, (4) uji preview, (5) aktifkan form. Rollback: nonaktifkan Edge Function/pemanggilan, balik migration 12 (`drop` tabel/fungsi/cron), restore grants dari `docs/produksi-privilege-hygiene.rollback.sql` bila perlu.
- Cek `staff_roles.active` untuk akun admin yang dipakai; `is_staff` harus `true`. Admin non-active = jangan lanjut.
- Cek status pendaftaran publik produksi (read-only): `disable_signup` di auth config. Jika `false`/publik aktif, matikan pendaftaran publik sebelum rilis; jangan ubah saat uji.
- **Sitekey Turnstile produksi masih kosong** (`window.TURNSTILE_SITEKEY = ""` untuk produksi). Wajib diisi sitekey produksi di `assets/js/config.js` sebelum rilis; jangan memakai sitekey tes.
- Secret dashboard: Turnstile secret/sitekey, email provider (jika dipilih), service role hanya di dashboard/EC; jangan di chat/repo.
- Simpan kredensial lokal (0600, di luar repo); bukan data pelanggan.

## 1. Urutan
1. Backup dan catat `current_setting`/`auth.users`/`staff_roles` (jumlah/role saja, tanpa email).
2. Jeda booking: jalankan halaman maintenance atau matikan tombol/form selama window 30–60 menit. Jangan jalankan migrasi saat booking aktif.
3. Terapkan migration 11 (privilege hygiene) ke produksi hanya setelah v2/Edge cutover; rollback tersedia.
4. Deploy Edge Function create-booking dengan Turnstile + rate limit; deploy `send-staff-email` bila provider dipilih (pending pilihan).
5. Terapkan migration 12 (revoke anon execute `create_booking_v2`) hanya setelah Edge Function live dan sudah diuji; maka anon tidak bisa memanggil RPC create langsung.
6. Terapkan halaman privasi (isi data bengkel, noindex → index setelah review).
7. Aktifkan booking; monitor rate limit, error, kuota, cron, outbox.
8. Smoke test: booking, status, batal token, admin konfirmasi/selesai/batal, retry, kuota 20/hari dan 5/hari per nomor, cron, outbox email, privacy link, login admin/non-staf.
9. Monitor 24 jam; kalau ada masalah, rollback.

## 2. Jeda booking
- Window terjadwal; total ≤60 menit; komunikasi ke pelanggan; form booking dihentikan.
- Kalau tidak ada toggle, gunakan halaman maintenance/redirect; jangan mengubah data untuk menguji.
- Setelah live: cek satu booking sukses + status + admin; batalkan uji.

## 3. Admin active
- `select id, active from staff_roles` (role admin); pastikan `active=true` dan akun tidak diblokir.
- Uji login admin UI, daftar, konfirmasi/selesai/batal; non-staf ditolak.
- Kalau admin non-active, perbaiki `staff_roles.active` sebelum live; rollback jika gagal.

## 4. Smoke test wajib
- Booking anon: create 200; rate limit/turnstile ditolak; status/cancel.
- Anon tidak bisa `SELECT/INSERT/UPDATE/DELETE/TRUNCATE` tabel; `validate_booking_v2` tidak dieksekusi; tabel staff_roles hanya select authenticated.
- Admin: login, konfirmasi, selesai, batal staf, retry, riwayat HP (0812 dan +62812), kuota bersamaan 20/5.
- Cron: `cron.job` dan `cron.job_run_details`; jadwal kembali normal.
- Outbox email: pending → sent/failed; retry; tanpa token di log/payload; provider siap.
- Privacy: halaman 200, data draf terisi, link consent; noindex setelah terbit (sesuai keputusan).
- Monitoring: error rate, latensi, kuota, cron, Supabase status.

## 5. Rollback
- Migrasi: `docs/produksi-privilege-hygiene.rollback.sql` (grants default) + migration balik 12 bila ada; re-grant table/functions.
- Edge Function: deploy versi sebelumnya; matikan/ubah endpoint; jangan hapus data.
- Database: restore backup ke nama/proyek sementara; arahkan app hanya setelah uji; jangan overwrite produksi tanpa otorisasi.
- Booking: restart window; komunikasi; cek data; rollback jika data korup.
- Setelah rollback: verifikasi admin, booking, kuota, cron, outbox; laporkan.

## 6. Catatan
- Produksi read-only; jangan jalankan SQL/edge tanpa persetujuan.
- Secret baru dimasukkan dashboard, bukan chat.
- Provider email belum dipilih; perbandingan gratis siap, tunggu keputusan.
- Turnstile secret/sitekey dimasukkan dashboard; verifikasi server setelah secret.