-- Booking validation: service/date/time/vehicle/year/honeypot.
-- Applied on production after approval.

revoke all on function public.create_booking(jsonb) from public;

create or replace function public.create_booking(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_name text;
  v_phone text;
  v_service text;
  v_date date;
  v_time time;
  v_notes text;
  v_consent boolean;
  v_make text;
  v_model text;
  v_year_text text;
  v_year int;
  v_honeypot text;
  v_global int;
  v_bookings int;
  v_waiting int;
  v_id uuid;
begin
  v_name := btrim(coalesce(p->>'customer_name', ''));
  v_service := btrim(coalesce(p->>'service', ''));
  v_phone := regexp_replace(coalesce(p->>'phone', ''), '[^0-9]', '', 'g');
  if left(v_phone, 1) = '0' then
    v_phone := '62' || substr(v_phone, 2);
  elsif left(v_phone, 2) <> '62' then
    v_phone := '62' || v_phone;
  end if;
  v_make := nullif(btrim(coalesce(p->>'vehicle_make', '')), '');
  v_model := nullif(btrim(coalesce(p->>'vehicle_model', '')), '');
  v_year_text := nullif(btrim(coalesce(p->>'vehicle_year', '')), '');
  v_notes := nullif(btrim(coalesce(p->>'notes', '')), '');
  v_consent := coalesce((p->>'consent')::boolean, false);
  v_honeypot := coalesce(p->>'website', '');
  v_date := nullif(p->>'preferred_date', '')::date;
  v_time := nullif(p->>'preferred_time', '')::time;

  if v_honeypot <> '' then
    raise exception 'Permintaan tidak dapat diproses' using errcode = '22023';
  end if;
  if char_length(v_name) < 2 or char_length(v_name) > 120 then
    raise exception 'Nama harus 2-120 karakter' using errcode = '22023';
  end if;
  if v_phone !~ '^[0-9]{8,20}$' then
    raise exception 'Nomor telepon tidak valid' using errcode = '22023';
  end if;
  if char_length(v_make) < 1 or char_length(v_make) > 60 then
    raise exception 'Merek kendaraan wajib, maksimal 60 karakter' using errcode = '22023';
  end if;
  if char_length(v_model) < 1 or char_length(v_model) > 60 then
    raise exception 'Model kendaraan wajib, maksimal 60 karakter' using errcode = '22023';
  end if;
  if v_year_text !~ '^[0-9]{4}$' then
    raise exception 'Tahun kendaraan harus 4 digit' using errcode = '22023';
  end if;
  v_year := v_year_text::int;
  if v_year < 1950 or v_year > extract(year from now())::int + 1 then
    raise exception 'Tahun kendaraan tidak valid' using errcode = '22023';
  end if;
  if v_service not in (
    'Perawatan & Servis Berkala',
    'Perbaikan Mesin & Transmisi',
    'Sistem Kelistrikan',
    'Ganti Oli & Pelumas',
    'Lainnya / konsultasi'
  ) then
    raise exception 'Layanan tidak valid' using errcode = '22023';
  end if;
  if v_date is null then
    raise exception 'Tanggal preferensi wajib' using errcode = '22023';
  end if;
  if v_time is null then
    raise exception 'Jam preferensi wajib' using errcode = '22023';
  end if;
  if v_date < (now() at time zone 'Asia/Jakarta')::date then
    raise exception 'Tanggal preferensi tidak boleh lampau' using errcode = '22023';
  end if;
  if v_date > (now() at time zone 'Asia/Jakarta')::date + 90 then
    raise exception 'Tanggal preferensi maksimal 90 hari dari hari ini' using errcode = '22023';
  end if;
  if v_time < '08:00' or v_time > '17:00' then
    raise exception 'Jam layanan antara 08:00 dan 17:00' using errcode = '22023';
  end if;
  if char_length(v_notes) > 1000 then
    raise exception 'Catatan maksimal 1000 karakter' using errcode = '22023';
  end if;
  if v_consent is not true then
    raise exception 'Persetujuan data wajib' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('bengkel:booking:global', 0));
  perform pg_advisory_xact_lock(hashtextextended('bengkel:booking:' || v_phone, 0));

  select count(*) into v_global
  from public.bookings
  where (created_at at time zone 'Asia/Jakarta')::date = (now() at time zone 'Asia/Jakarta')::date;
  if v_global >= 20 then
    raise exception 'Kuota harian sudah penuh' using errcode = 'P0001';
  end if;

  select count(*) into v_bookings
  from public.bookings
  where phone = v_phone
    and (created_at at time zone 'Asia/Jakarta')::date = (now() at time zone 'Asia/Jakarta')::date;
  select count(*) into v_waiting
  from public.waiting_list
  where phone = v_phone
    and (created_at at time zone 'Asia/Jakarta')::date = (now() at time zone 'Asia/Jakarta')::date;

  if v_bookings + v_waiting >= 5 then
    raise exception 'Batas 5 permintaan per nomor telepon per hari' using errcode = 'P0001';
  end if;

  insert into public.bookings (
    customer_name, phone, vehicle_make, vehicle_model, vehicle_year,
    service, preferred_date, preferred_time, notes, consent, source
  ) values (
    v_name, v_phone, v_make, v_model, v_year, v_service, v_date, v_time, v_notes, true, 'form'
  ) returning id into v_id;

  return jsonb_build_object('id', v_id, 'status', 'menunggu');
end;
$$;

grant execute on function public.create_booking(jsonb) to anon, authenticated;