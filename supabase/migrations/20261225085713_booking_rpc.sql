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
  v_count int;
  v_global int;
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
  v_notes := nullif(btrim(coalesce(p->>'notes', '')), '');
  v_consent := coalesce((p->>'consent')::boolean, false);
  v_date := nullif(p->>'preferred_date', '')::date;
  v_time := nullif(p->>'preferred_time', '')::time;

  if char_length(v_name) < 2 or char_length(v_name) > 120 then
    raise exception 'Nama harus 2-120 karakter' using errcode = '22023';
  end if;
  if v_phone !~ '^[0-9]{8,20}$' then
    raise exception 'Nomor telepon tidak valid' using errcode = '22023';
  end if;
  if char_length(v_service) < 2 or char_length(v_service) > 120 then
    raise exception 'Layanan wajib dipilih' using errcode = '22023';
  end if;
  if v_consent is not true then
    raise exception 'Persetujuan data wajib' using errcode = '22023';
  end if;

  select count(*) into v_global
  from public.bookings
  where (created_at at time zone 'Asia/Jakarta')::date = (now() at time zone 'Asia/Jakarta')::date;
  if v_global >= 20 then
    raise exception 'Kuota harian sudah penuh' using errcode = 'P0001';
  end if;

  select count(*) into v_count
  from public.bookings
  where phone = v_phone
    and (created_at at time zone 'Asia/Jakarta')::date = (now() at time zone 'Asia/Jakarta')::date;
  select count(*) into v_count
  from public.waiting_list
  where phone = v_phone
    and (created_at at time zone 'Asia/Jakarta')::date = (now() at time zone 'Asia/Jakarta')::date;
  if v_count >= 5 then
    raise exception 'Batas 5 permintaan per nomor telepon per hari' using errcode = 'P0001';
  end if;

  insert into public.bookings (
    customer_name, phone, vehicle_make, vehicle_model, vehicle_year,
    service, preferred_date, preferred_time, notes, consent, source
  ) values (
    v_name, v_phone, nullif(p->>'vehicle_make',''), nullif(p->>'vehicle_model',''),
    nullif(p->>'vehicle_year','')::integer, v_service, v_date, v_time, v_notes, true, 'form'
  ) returning id into v_id;

  return jsonb_build_object('id', v_id, 'status', 'menunggu');
end;
$$;

revoke all on function public.create_booking(jsonb) from public;
grant execute on function public.create_booking(jsonb) to anon, authenticated;

create or replace function public.create_waiting_list(p jsonb)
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
  v_notes text;
  v_consent boolean;
  v_count int;
  v_id uuid;
begin
  v_name := btrim(coalesce(p->>'customer_name', ''));
  v_service := nullif(btrim(coalesce(p->>'service', '')), '');
  v_phone := regexp_replace(coalesce(p->>'phone', ''), '[^0-9]', '', 'g');
  if left(v_phone, 1) = '0' then
    v_phone := '62' || substr(v_phone, 2);
  elsif left(v_phone, 2) <> '62' then
    v_phone := '62' || v_phone;
  end if;
  v_notes := nullif(btrim(coalesce(p->>'notes', '')), '');
  v_consent := coalesce((p->>'consent')::boolean, false);
  v_date := nullif(p->>'preferred_date', '')::date;

  if char_length(v_name) < 2 or char_length(v_name) > 120 then
    raise exception 'Nama harus 2-120 karakter' using errcode = '22023';
  end if;
  if v_phone !~ '^[0-9]{8,20}$' then
    raise exception 'Nomor telepon tidak valid' using errcode = '22023';
  end if;
  if v_consent is not true then
    raise exception 'Persetujuan data wajib' using errcode = '22023';
  end if;

  select count(*) into v_count
  from public.bookings
  where phone = v_phone
    and (created_at at time zone 'Asia/Jakarta')::date = (now() at time zone 'Asia/Jakarta')::date;
  select count(*) into v_count
  from public.waiting_list
  where phone = v_phone
    and (created_at at time zone 'Asia/Jakarta')::date = (now() at time zone 'Asia/Jakarta')::date;
  if v_count >= 5 then
    raise exception 'Batas 5 permintaan per nomor telepon per hari' using errcode = 'P0001';
  end if;

  insert into public.waiting_list (
    customer_name, phone, service, preferred_date, notes, consent
  ) values (
    v_name, v_phone, v_service, v_date, v_notes, true
  ) returning id into v_id;

  return jsonb_build_object('id', v_id, 'status', 'menunggu');
end;
$$;

revoke all on function public.create_waiting_list(jsonb) from public;
grant execute on function public.create_waiting_list(jsonb) to anon, authenticated;