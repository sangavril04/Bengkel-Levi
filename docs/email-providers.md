# Perbandingan penyedia email gratis (draft)

Status: menunggu keputusan sangavril. Belum ada Edge Function email yang di-deploy.
Target: notifikasi staf dari `notification_outbox`, retry, status `sent`/`failed`,
tanpa token pelanggan di payload/log.

| Resend | 3.000 bulan, 100/hari, 3 domain | API transaksi sederhana; `onboarding@resend.dev` hanya untuk email sendiri/testing; untuk penerima lain wajib domain terverifikasi | Edge Function transaksi ringan (rekomendasi awal) |
| Brevo | 300/hari (setelah approval; angka bulanan tidak tercantum) | Sender harus diverifikasi; domain auth dengan DKIM/DMARC/Brevo code disarankan; tanpa domain tetap perlu sender valid | Kalau volume harian lebih besar |
| Mailjet | 6.000 bulan, 200/hari | Sender/domain harus validasi; domain butuh TXT/SPF/DKIM; logo Mailjet pada email gratis | Kalau perlu kuota bulanan dan logo tidak masalah |

## 2. Domain/pengirim (dokumentasi resmi)
- **Resend:** `onboarding@resend.dev` hanya tes ke email sendiri; untuk penerima lain verifikasi domain di Resend, lalu `from` pakai domain terverifikasi (subdomain boleh). Resend tidak butuh "sender" terpisah; alamat di `from` pada domain terverifikasi boleh dipakai.
- **Brevo:** sender email harus diverifikasi; domain diakses via Domains; autentikasi domain dengan Brevo code/DKIM/DMARC (otomatis/manual). Untuk deliverability, pakai domain kustom, bukan @gmail/@yahoo.
- **Mailjet:** sender/domain harus daftar/validasi; domain butuh TXT, lalu SPF/DKIM; verifikasi DNS sebelum kirim.

## 3. Rekomendasi
- **Tanpa domain:** Resend, `onboarding@resend.dev` ke email sendiri (tes saja), atau sender email yang sudah diverifikasi; jangan untuk pelanggan.
- **Dengan domain:** Resend domain terverifikasi (paling sederhana) atau Brevo/Mailjet dengan domain + SPF/DKIM/DMARC. Domain kustom diperlukan untuk pengiriman pelanggan.
- Saran: mulai Resend; pindah Brevo bila volume >100/hari; Mailjet bila kuota bulanan >3.000 dan logo tidak masalah. Setiap keputusan butuh domain terverifikasi + secret dashboard. Kode `send-staff-email` disiapkan; deploy menunggu pilihan.