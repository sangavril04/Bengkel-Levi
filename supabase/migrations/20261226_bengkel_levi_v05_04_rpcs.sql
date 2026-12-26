-- Bengkel Levi — Draft migration v0.5 RPCs (v2, expand/contract)
-- TARGET: staging only. THIS FILE HAS NOT BEEN APPLIED.
-- Depends on v2 core tables and RLS/grants. Does not touch public.bookings.
-- Old production RPCs are left in place for expand/contract rollback.
--
-- Decisions implemented:
-- - Every booking creates a new customer.
-- - Quota: global 20/day; per phone 5/day, counted through
--   booking_events_v2.customer_id -> customers_v2.phone_normalized.
-- - Cancel/complete/no-show: record cancellation/service history + event,
--   then delete the booking immediately. Retries idempotent.
-- - No booking_terminal_v2 / booking_history_v2: cancellation and service
--   history rows carry idempotency_key_hash/token_hash and are the terminal
--   state.
-- - Customer can cancel pending/confirmed with token; staff can cancel too.
-- - staff_phone_history_v2 gives staff per-phone history.
-- - Retention: cancellations 3 months, service_history/customers/vehicles
--   2 years since last service per phone, booking_events 2 years,
--   notification_outbox 30 days after sent/failed.
-- - notification_outbox/cancellation_contact_tasks are storage only; there is
--   no send/email/SMS worker.
-- - No booking_archive, no legacy table, no follow-up/vehicle-picker RPCs,
--   no old 1-month booking purge.

begin;

create or replace function public.create_booking_v2(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_name text;
  v_phone text;
  v_service text;
  v_service_date date;
  v_time time;
  v_notes text;
  v_notice_version text;
  v_privacy_ack boolean;
  v_idempotency text;
  v_idem_hash text;
  v_token text;
  v_token_hash text;
  v_token_expires timestamptz;
  v_customer_id uuid;
  v_vehicle_id uuid;
  v_booking_id uuid;
  v_make text;
  v_model text;
  v_year integer;
  v_plate text;
  v_scheduled_at timestamptz;
  v_existing_id uuid;
  v_existing_status text;
  v_terminal_id uuid;
  v_terminal_outcome text;
  v_terminal_reason text;
  v_quota_customer int;
  v_quota_global int;
begin
  v_name := btrim(coalesce(p->>'customer_name', ''));
  v_phone := regexp_replace(coalesce(p->>'phone', ''), '[^0-9]', '', 'g');
  if left(v_phone, 1) = '0' then
    v_phone := '62' || substr(v_phone, 2);
  elsif left(v_phone, 2) <> '62' then
    v_phone := '62' || v_phone;
  end if;
  v_service := btrim(coalesce(p->>'service', ''));
  v_service_date := nullif(p->>'service_date', '')::date;
  v_time := nullif(p->>'preferred_time', '')::time;
  v_notes := nullif(btrim(coalesce(p->>'notes', '')), '');
  v_notice_version := nullif(btrim(coalesce(p->>'privacy_notice_version', '')), '');
  v_privacy_ack := coalesce((p->>'privacy_acknowledged')::boolean, false);
  v_idempotency := nullif(btrim(coalesce(p->>'idempotency_key', '')), '');
  v_make := nullif(btrim(coalesce(p->>'vehicle_make', '')), '');
  v_model := nullif(btrim(coalesce(p->>'vehicle_model', '')), '');
  v_year := nullif(p->>'vehicle_year', '')::integer;
  v_plate := nullif(btrim(coalesce(p->>'vehicle_plate', '')), '');

  if char_length(v_name) < 2 or char_length(v_name) > 120 then
    raise exception 'Nama harus 2-120 karakter' using errcode = '22023';
  end if;
  if v_phone !~ '^[0-9]{8,20}$' then
    raise exception 'Nomor telepon tidak valid' using errcode = '22023';
  end if;
  if v_service_date is null then
    raise exception 'Tanggal servis wajib' using errcode = '22023';
  end if;
  if v_time is null then
    raise exception 'Jam layanan wajib' using errcode = '22023';
  end if;
  if v_service_date < (now() at time zone 'Asia/Jakarta')::date then
    raise exception 'Tanggal servis tidak boleh lampau' using errcode = '22023';
  end if;
  if v_service_date > (now() at time zone 'Asia/Jakarta')::date + 90 then
    raise exception 'Tanggal servis maksimal 90 hari dari hari ini' using errcode = '22023';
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
  if v_make is null or char_length(v_make) > 60 then
    raise exception 'Merek kendaraan wajib, maksimal 60 karakter' using errcode = '22023';
  end if;
  if v_model is null or char_length(v_model) > 60 then
    raise exception 'Model kendaraan wajib, maksimal 60 karakter' using errcode = '22023';
  end if;
  if v_year is null or v_year < 1950 or v_year > extract(year from now())::int + 1 then
    raise exception 'Tahun kendaraan tidak valid' using errcode = '22023';
  end if;
  if v_notice_version is null or v_notice_version = '' then
    raise exception 'Versi privacy notice wajib' using errcode = '22023';
  end if;
  if v_privacy_ack is not true then
    raise exception 'Persetujuan privacy notice wajib' using errcode = '22023';
  end if;
  if v_idempotency is null then
    raise exception 'Idempotency key wajib' using errcode = '22023';
  end if;
  if char_length(coalesce(v_notes, '')) > 1000 then
    raise exception 'Catatan maksimal 1000 karakter' using errcode = '22023';
  end if;

  v_idem_hash := encode(digest(v_idempotency, 'sha256'), 'hex');
  v_scheduled_at := (v_service_date + v_time) at time zone 'Asia/Jakarta';
  v_token := encode(gen_random_bytes(32), 'hex');
  v_token_hash := encode(digest(v_token, 'sha256'), 'hex');
  v_token_expires := now() + interval '24 hours';

  perform pg_advisory_xact_lock(hashtextextended('idem:' || v_idem_hash, 0));

  select b.id, b.booking_status
    into v_existing_id, v_existing_status
  from public.bookings_v2 b
  where b.idempotency_key_hash = v_idem_hash
  for update;

  if found then
    update public.bookings_v2
       set token_hash = v_token_hash,
           token_expires_at = v_token_expires,
           updated_at = now()
     where id = v_existing_id;

    return jsonb_build_object(
      'booking_id', v_existing_id,
      'token', v_token,
      'status', v_existing_status,
      'recovered', true
    );
  end if;

  select c.booking_id, c.outcome, c.reason_code
    into v_terminal_id, v_terminal_outcome, v_terminal_reason
  from public.booking_cancellations_v2 c
  where c.idempotency_key_hash = v_idem_hash
  limit 1;

  if found then
    return jsonb_build_object(
      'booking_id', v_terminal_id,
      'status', v_terminal_outcome,
      'reason_code', v_terminal_reason,
      'recovered', true,
      'terminal', true
    );
  end if;

  select sh.booking_id
    into v_terminal_id
  from public.service_history_v2 sh
  where sh.idempotency_key_hash = v_idem_hash
  limit 1;

  if found then
    return jsonb_build_object(
      'booking_id', v_terminal_id,
      'status', 'completed',
      'recovered', true,
      'terminal', true
    );
  end if;

  perform pg_advisory_xact_lock(hashtextextended('quota:phone:' || v_phone, 0));
  perform pg_advisory_xact_lock(hashtextextended('quota:global:' || v_service_date::text, 0));

  select count(*) into v_quota_global
  from public.booking_events_v2 e
  where e.event_type = 'quota_consumed'
    and e.metadata->>'service_date' = v_service_date::text;

  if v_quota_global >= 20 then
    raise exception 'Kuota harian sudah penuh' using errcode = 'P0001';
  end if;

  select count(*) into v_quota_customer
  from public.booking_events_v2 e
  join public.customers_v2 c on c.id = (e.metadata->>'customer_id')::uuid
  where e.event_type = 'quota_consumed'
    and c.phone_normalized = v_phone
    and e.metadata->>'service_date' = v_service_date::text;

  if v_quota_customer >= 5 then
    raise exception 'Batas 5 permintaan per nomor telepon per tanggal servis' using errcode = 'P0001';
  end if;

  insert into public.customers_v2 (full_name, phone_raw, phone_normalized, status)
  values (v_name, v_phone, v_phone, 'active')
  returning id into v_customer_id;

  insert into public.vehicles_v2 (customer_id, make, model, year, plate_normalized)
  values (v_customer_id, v_make, v_model, v_year, v_plate)
  returning id into v_vehicle_id;

  insert into public.bookings_v2 (
    customer_id, vehicle_id, service, booking_status, phone_snapshot,
    service_date, scheduled_at, notes, source, idempotency_key_hash,
    token_hash, token_expires_at
  )
  values (
    v_customer_id, v_vehicle_id, v_service, 'pending', v_phone,
    v_service_date, v_scheduled_at, v_notes,
    coalesce(nullif(p->>'source', ''), 'form'),
    v_idem_hash, v_token_hash, v_token_expires
  )
  returning id into v_booking_id;

  insert into public.booking_events_v2 (booking_id, event_type, actor_type, metadata)
  values (
    v_booking_id, 'quota_consumed', 'system',
    jsonb_build_object(
      'customer_id', v_customer_id,
      'service_date', v_service_date,
      'booking_id', v_booking_id
    )
  );

  insert into public.booking_events_v2 (booking_id, event_type, actor_type, metadata)
  values (
    v_booking_id, 'privacy_notice_acknowledged', 'customer',
    jsonb_build_object('version', v_notice_version)
  );

  return jsonb_build_object(
    'booking_id', v_booking_id,
    'token', v_token,
    'status', 'pending',
    'recovered', false
  );
end;
$$;

create or replace function public.get_booking_status_v2(p_ref uuid, p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_status text;
  v_cancellation_id uuid;
  v_cancellation_outcome text;
  v_cancellation_reason text;
  v_history_id uuid;
  v_history_service_date date;
  v_history_service_type text;
begin
  if p_token is null or p_token = '' then
    raise exception 'Token wajib' using errcode = '22023';
  end if;

  select b.booking_status into v_status
  from public.bookings_v2 b
  where b.id = p_ref
    and b.token_hash = encode(digest(p_token, 'sha256'), 'hex')
    and b.token_expires_at > now();

  if found then
    return jsonb_build_object(
      'found', true,
      'status', v_status,
      'status_label',
      case v_status
        when 'pending' then 'Menunggu'
        when 'confirmed' then 'Sudah dikonfirmasi'
        else v_status
      end
    );
  end if;

  select c.id, c.outcome, c.reason_code
    into v_cancellation_id, v_cancellation_outcome, v_cancellation_reason
  from public.booking_cancellations_v2 c
  where c.booking_id = p_ref
    and c.token_hash = encode(digest(p_token, 'sha256'), 'hex')
  limit 1;

  if found then
    return jsonb_build_object(
      'found', true,
      'terminal', true,
      'status', v_cancellation_outcome,
      'status_label',
      case v_cancellation_outcome
        when 'cancelled' then 'Dibatalkan'
        when 'no_show' then 'Tidak datang'
        else v_cancellation_outcome
      end,
      'reason_code', v_cancellation_reason
    );
  end if;

  select sh.id, sh.service_date, sh.service_type
    into v_history_id, v_history_service_date, v_history_service_type
  from public.service_history_v2 sh
  where sh.booking_id = p_ref
    and sh.token_hash = encode(digest(p_token, 'sha256'), 'hex')
  limit 1;

  if found then
    return jsonb_build_object(
      'found', true,
      'terminal', true,
      'status', 'completed',
      'status_label', 'Selesai',
      'service_date', v_history_service_date,
      'service_type', v_history_service_type
    );
  end if;

  return jsonb_build_object('found', false);
end;
$$;

create or replace function public.cancel_booking_v2(
  p_booking_id uuid,
  p_token text,
  p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_customer_id uuid;
  v_status text;
  v_service_date date;
  v_idem_hash text;
  v_input_token_hash text;
  v_cancellation_id uuid;
  v_outcome text;
  v_reason text;
  v_phone text;
begin
  if p_token is null or p_reason is null or btrim(p_reason) = '' then
    raise exception 'Token dan alasan batal wajib' using errcode = '22023';
  end if;

  v_input_token_hash := encode(digest(p_token, 'sha256'), 'hex');

  select b.customer_id, b.booking_status, b.service_date,
         b.idempotency_key_hash
    into v_customer_id, v_status, v_service_date,
         v_idem_hash
  from public.bookings_v2 b
  where b.id = p_booking_id
    and b.token_hash = v_input_token_hash
  for update;

  if found then
    insert into public.booking_cancellations_v2 (
      booking_id, customer_id, service_date, canceled_by_type,
      reason_code, outcome, idempotency_key_hash, token_hash
    )
    values (
      p_booking_id, v_customer_id, v_service_date, 'customer',
      btrim(p_reason), 'cancelled', v_idem_hash, v_input_token_hash
    )
    returning id into v_cancellation_id;

    insert into public.booking_events_v2 (booking_id, event_type, actor_type, metadata)
    values (
      p_booking_id, 'booking_cancelled', 'customer',
      jsonb_build_object('reason_code', btrim(p_reason))
    );

    select c.phone_normalized into v_phone
    from public.customers_v2 c
    where c.id = v_customer_id;

    insert into public.cancellation_contact_tasks (
      booking_id, customer_id, cancellation_id, channel, status, due_at
    )
    values (
      p_booking_id, v_customer_id, v_cancellation_id, 'sms', 'open',
      now() + interval '1 day'
    );

    insert into public.notification_outbox (
      channel, recipient, payload, status
    )
    values (
      'sms', v_phone,
      jsonb_build_object(
        'booking_id', p_booking_id,
        'cancellation_id', v_cancellation_id,
        'reason_code', btrim(p_reason)
      ),
      'pending'
    );

    delete from public.bookings_v2 where id = p_booking_id;

    return jsonb_build_object('cancellation_id', v_cancellation_id);
  end if;

  select c.id, c.outcome, c.reason_code
    into v_cancellation_id, v_outcome, v_reason
  from public.booking_cancellations_v2 c
  where c.booking_id = p_booking_id
    and c.token_hash = v_input_token_hash
  limit 1;

  if found then
    return jsonb_build_object(
      'cancellation_id', v_cancellation_id,
      'idempotent', true,
      'outcome', v_outcome,
      'reason_code', v_reason
    );
  end if;

  if exists (
    select 1 from public.service_history_v2 sh
    where sh.booking_id = p_booking_id
      and sh.token_hash = v_input_token_hash
  ) then
    raise exception 'Booking sudah selesai/tidak bisa dibatalkan' using errcode = '22023';
  end if;

  raise exception 'Token tidak valid' using errcode = '22023';
end;
$$;

create or replace function public.cancel_booking_staff_v2(
  p_booking_id uuid,
  p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_customer_id uuid;
  v_service_date date;
  v_idem_hash text;
  v_token_hash text;
  v_cancellation_id uuid;
  v_outcome text;
  v_reason text;
  v_phone text;
begin
  if not public.is_staff() then
    raise exception 'Forbidden' using errcode = '42501';
  end if;

  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'Alasan batal staf wajib' using errcode = '22023';
  end if;

  select b.customer_id, b.service_date, b.idempotency_key_hash, b.token_hash
    into v_customer_id, v_service_date, v_idem_hash, v_token_hash
  from public.bookings_v2 b
  where b.id = p_booking_id
  for update;

  if found then
    insert into public.booking_cancellations_v2 (
      booking_id, customer_id, service_date, canceled_by_type,
      reason_code, outcome, idempotency_key_hash, token_hash
    )
    values (
      p_booking_id, v_customer_id, v_service_date, 'staff',
      btrim(p_reason), 'cancelled', v_idem_hash, v_token_hash
    )
    returning id into v_cancellation_id;

    insert into public.booking_events_v2 (booking_id, event_type, actor_type, metadata)
    values (
      p_booking_id, 'booking_cancelled', 'staff',
      jsonb_build_object('reason_code', btrim(p_reason))
    );

    select c.phone_normalized into v_phone
    from public.customers_v2 c
    where c.id = v_customer_id;

    insert into public.cancellation_contact_tasks (
      booking_id, customer_id, cancellation_id, channel, status, due_at
    )
    values (
      p_booking_id, v_customer_id, v_cancellation_id, 'sms', 'open',
      now() + interval '1 day'
    );

    insert into public.notification_outbox (
      channel, recipient, payload, status
    )
    values (
      'sms', v_phone,
      jsonb_build_object(
        'booking_id', p_booking_id,
        'cancellation_id', v_cancellation_id,
        'reason_code', btrim(p_reason)
      ),
      'pending'
    );

    delete from public.bookings_v2 where id = p_booking_id;

    return jsonb_build_object('cancellation_id', v_cancellation_id);
  end if;

  select c.id, c.outcome, c.reason_code
    into v_cancellation_id, v_outcome, v_reason
  from public.booking_cancellations_v2 c
  where c.booking_id = p_booking_id
  limit 1;

  if found then
    return jsonb_build_object(
      'cancellation_id', v_cancellation_id,
      'idempotent', true,
      'outcome', v_outcome,
      'reason_code', v_reason
    );
  end if;

  if exists (
    select 1 from public.service_history_v2 sh
    where sh.booking_id = p_booking_id
  ) then
    raise exception 'Booking sudah selesai/tidak bisa dibatalkan' using errcode = '22023';
  end if;

  raise exception 'Booking tidak ditemukan' using errcode = 'P0001';
end;
$$;

create or replace function public.service_completion_v2(
  p_booking_id uuid,
  p_vehicle_id uuid,
  p_service_date date,
  p_service_type text,
  p_description text,
  p_odometer integer,
  p_cost numeric
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_customer_id uuid;
  v_status text;
  v_service_date date;
  v_idem_hash text;
  v_token_hash text;
  v_booking_vehicle uuid;
  v_history_id uuid;
  v_terminal_history_id uuid;
begin
  if not public.is_staff() then
    raise exception 'Forbidden' using errcode = '42501';
  end if;

  if p_service_date is null or p_service_type is null or btrim(p_service_type) = '' then
    raise exception 'Tanggal dan jenis layanan wajib' using errcode = '22023';
  end if;
  if p_odometer is not null and p_odometer < 0 then
    raise exception 'Odometer tidak valid' using errcode = '22023';
  end if;
  if p_cost is not null and p_cost < 0 then
    raise exception 'Biaya tidak valid' using errcode = '22023';
  end if;

  select b.customer_id, b.booking_status, b.service_date,
         b.idempotency_key_hash, b.token_hash, b.vehicle_id
    into v_customer_id, v_status, v_service_date,
         v_idem_hash, v_token_hash, v_booking_vehicle
  from public.bookings_v2 b
  where b.id = p_booking_id
  for update;

  if found then
    if v_status <> 'confirmed' then
      raise exception 'Booking belum dikonfirmasi' using errcode = '22023';
    end if;
    if p_vehicle_id is not null and p_vehicle_id <> v_booking_vehicle then
      raise exception 'Vehicle tidak cocok dengan booking' using errcode = '22023';
    end if;
    if v_booking_vehicle is null then
      raise exception 'Booking tidak punya vehicle' using errcode = '22023';
    end if;

    insert into public.service_history_v2 (
      booking_id, customer_id, vehicle_id, service_date,
      service_type, description, odometer, cost,
      idempotency_key_hash, token_hash
    )
    values (
      p_booking_id, v_customer_id, v_booking_vehicle, p_service_date,
      btrim(p_service_type), p_description, p_odometer, p_cost,
      v_idem_hash, v_token_hash
    )
    returning id into v_history_id;

    insert into public.booking_events_v2 (booking_id, event_type, actor_type, metadata)
    values (
      p_booking_id, 'service_completed', 'staff',
      jsonb_build_object('history_id', v_history_id)
    );

    delete from public.bookings_v2 where id = p_booking_id;

    return jsonb_build_object('service_history_id', v_history_id);
  end if;

  select sh.id
    into v_terminal_history_id
  from public.service_history_v2 sh
  where sh.booking_id = p_booking_id
  limit 1;

  if found then
    return jsonb_build_object(
      'service_history_id', v_terminal_history_id,
      'idempotent', true
    );
  end if;

  if exists (
    select 1 from public.booking_cancellations_v2 c
    where c.booking_id = p_booking_id
  ) then
    raise exception 'Booking sudah dibatalkan/tidak ada' using errcode = '22023';
  end if;

  raise exception 'Booking tidak ditemukan' using errcode = 'P0001';
end;
$$;

create or replace function public.confirm_booking_v2(p_booking_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_status text;
begin
  if not public.is_staff() then
    raise exception 'Forbidden' using errcode = '42501';
  end if;

  select b.booking_status into v_status
  from public.bookings_v2 b
  where b.id = p_booking_id
  for update;

  if found then
    if v_status = 'confirmed' then
      return jsonb_build_object('booking_id', p_booking_id, 'status', 'confirmed', 'idempotent', true);
    end if;
    if v_status <> 'pending' then
      raise exception 'Booking tidak bisa dikonfirmasi' using errcode = '22023';
    end if;
    update public.bookings_v2
       set booking_status = 'confirmed', updated_at = now()
     where id = p_booking_id;
    return jsonb_build_object('booking_id', p_booking_id, 'status', 'confirmed');
  end if;

  if exists (
    select 1 from public.booking_cancellations_v2 c
    where c.booking_id = p_booking_id
  ) then
    raise exception 'Booking sudah dibatalkan/tidak ada' using errcode = '22023';
  end if;

  if exists (
    select 1 from public.service_history_v2 sh
    where sh.booking_id = p_booking_id
  ) then
    raise exception 'Booking sudah selesai/tidak ada' using errcode = '22023';
  end if;

  raise exception 'Booking tidak ditemukan' using errcode = 'P0001';
end;
$$;

create or replace function public.admin_bookings_v2()
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  if not public.is_staff() then
    raise exception 'Forbidden' using errcode = '42501';
  end if;

  return coalesce(
    (
      select jsonb_agg(to_jsonb(t) order by t.created_at desc)
      from (
        select
          b.id, b.booking_status, b.service, b.service_date, b.scheduled_at,
          b.notes, b.created_at, b.source, b.vehicle_id, b.customer_id,
          c.full_name, c.phone_raw, c.phone_normalized,
          v.make, v.model, v.year, v.plate_normalized
        from public.bookings_v2 b
        join public.customers_v2 c on c.id = b.customer_id
        left join public.vehicles_v2 v on v.id = b.vehicle_id
      ) t
    ),
    '[]'::jsonb
  );
end;
$$;

create or replace function public.purge_no_shows_v2()
returns integer
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_count integer := 0;
  v_booking_id uuid;
  v_customer_id uuid;
  v_service_date date;
  v_idem_hash text;
  v_token_hash text;
  v_cancellation_id uuid;
  v_current_status text;
begin
  for v_booking_id in
    select b.id
    from public.bookings_v2 b
    where b.booking_status = 'confirmed'
      and b.scheduled_at < now() - interval '7 days'
      and not exists (
        select 1 from public.service_history_v2 sh where sh.booking_id = b.id
      )
  loop
    select b.customer_id, b.service_date, b.idempotency_key_hash, b.token_hash,
           b.booking_status
      into v_customer_id, v_service_date, v_idem_hash, v_token_hash,
           v_current_status
    from public.bookings_v2 b
    where b.id = v_booking_id
    for update;

    if not found or v_current_status <> 'confirmed' then
      continue;
    end if;

    insert into public.booking_cancellations_v2 (
      booking_id, customer_id, service_date, canceled_by_type,
      reason_code, outcome, idempotency_key_hash, token_hash
    )
    values (
      v_booking_id, v_customer_id, v_service_date, 'system',
      'no_show_7_days', 'no_show', v_idem_hash, v_token_hash
    )
    returning id into v_cancellation_id;

    insert into public.booking_events_v2 (booking_id, event_type, actor_type, metadata)
    values (
      v_booking_id, 'booking_no_show_purged', 'system',
      jsonb_build_object('reason_code', 'no_show_7_days')
    );

    delete from public.bookings_v2 where id = v_booking_id;
    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;

create or replace function public.purge_retention_v2()
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_outbox integer;
  v_cancellations integer;
  v_events integer;
  v_history integer;
  v_customers integer;
begin
  delete from public.notification_outbox
  where status in ('sent','failed')
    and updated_at < now() - interval '30 days';
  get diagnostics v_outbox = row_count;

  delete from public.booking_cancellations_v2
  where canceled_at < now() - interval '3 months';
  get diagnostics v_cancellations = row_count;

  delete from public.booking_events_v2
  where created_at < now() - interval '2 years';
  get diagnostics v_events = row_count;

  drop table if exists pg_temp.retention_customers;
  create temp table retention_customers on commit drop as
  select c.id
  from public.customers_v2 c
  where exists (
    select 1 from public.service_history_v2 sh
    where sh.customer_id = c.id
  )
  and not exists (
    select 1 from public.service_history_v2 sh
    where sh.customer_id = c.id
      and sh.service_date >= now() - interval '2 years'
  )
  and not exists (
    select 1 from public.booking_events_v2 e
    where e.event_type = 'quota_consumed'
      and e.metadata->>'customer_id' = c.id::text
      and coalesce((e.metadata->>'service_date')::date, date '1900-01-01') >= current_date
  );

  delete from public.customers_v2 c
  using retention_customers r
  where c.id = r.id;
  get diagnostics v_customers = row_count;

  delete from public.service_history_v2 sh
  using retention_customers r
  where sh.customer_id = r.id;
  get diagnostics v_history = row_count;

  return jsonb_build_object(
    'notification_outbox_deleted', v_outbox,
    'cancellations_deleted', v_cancellations,
    'booking_events_deleted', v_events,
    'customers_deleted', v_customers,
    'service_history_deleted', v_history
  );
end;
$$;

create or replace function public.staff_phone_history_v2(p_phone text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_norm text;
begin
  if not public.is_staff() then
    raise exception 'Forbidden' using errcode = '42501';
  end if;

  v_norm := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  if left(v_norm, 1) = '0' then
    v_norm := '62' || substr(v_norm, 2);
  elsif left(v_norm, 2) <> '62' then
    v_norm := '62' || v_norm;
  end if;

  return coalesce(
    (
      select jsonb_build_object(
        'phone', v_norm,
        'customer',
          (select to_jsonb(c)
           from public.customers_v2 c
           where c.phone_normalized = v_norm
           order by c.created_at desc
           limit 1),
        'vehicles',
          (select coalesce(jsonb_agg(to_jsonb(v) order by v.created_at), '[]'::jsonb)
           from public.vehicles_v2 v
           join public.customers_v2 c on c.id = v.customer_id
           where c.phone_normalized = v_norm),
        'bookings',
          (select coalesce(jsonb_agg(to_jsonb(b) order by b.created_at desc), '[]'::jsonb)
           from public.bookings_v2 b
           join public.customers_v2 c on c.id = b.customer_id
           where c.phone_normalized = v_norm),
        'service_history',
          (select coalesce(jsonb_agg(to_jsonb(sh) order by sh.service_date desc, sh.created_at desc), '[]'::jsonb)
           from public.service_history_v2 sh
           join public.customers_v2 c on c.id = sh.customer_id
           where c.phone_normalized = v_norm),
        'cancellations',
          (select coalesce(jsonb_agg(to_jsonb(c) order by c.canceled_at desc), '[]'::jsonb)
           from public.booking_cancellations_v2 c
           join public.customers_v2 cu on cu.id = c.customer_id
           where cu.phone_normalized = v_norm)
      )
    ),
    '{}'::jsonb
  );
end;
$$;

revoke all on function public.create_booking_v2(jsonb) from public, anon, authenticated;
grant execute on function public.create_booking_v2(jsonb) to anon, authenticated, service_role;

revoke all on function public.get_booking_status_v2(uuid, text) from public, anon, authenticated;
grant execute on function public.get_booking_status_v2(uuid, text) to anon, authenticated, service_role;

revoke all on function public.cancel_booking_v2(uuid, text, text) from public, anon, authenticated;
grant execute on function public.cancel_booking_v2(uuid, text, text) to anon, authenticated, service_role;

revoke all on function public.cancel_booking_staff_v2(uuid, text) from public, anon, authenticated;
grant execute on function public.cancel_booking_staff_v2(uuid, text) to authenticated, service_role;

revoke all on function public.service_completion_v2(uuid, uuid, date, text, text, integer, numeric)
  from public, anon, authenticated;
grant execute on function public.service_completion_v2(uuid, uuid, date, text, text, integer, numeric)
  to authenticated, service_role;

revoke all on function public.confirm_booking_v2(uuid) from public, anon, authenticated;
grant execute on function public.confirm_booking_v2(uuid) to authenticated, service_role;

revoke all on function public.admin_bookings_v2() from public, anon, authenticated;
grant execute on function public.admin_bookings_v2() to authenticated, service_role;

revoke all on function public.purge_no_shows_v2() from public, anon, authenticated;
grant execute on function public.purge_no_shows_v2() to service_role;

revoke all on function public.purge_retention_v2() from public, anon, authenticated;
grant execute on function public.purge_retention_v2() to service_role;

revoke all on function public.staff_phone_history_v2(text) from public, anon, authenticated;
grant execute on function public.staff_phone_history_v2(text) to authenticated, service_role;

-- Retention: no-show 7 days and approved retention windows.
do $$
begin
  if to_regclass('cron.job') is not null then
    perform cron.schedule(
      'bengkel-purge-no-shows-v2',
      '0 19 * * *',
      'select public.purge_no_shows_v2()'
    );
    perform cron.schedule(
      'bengkel-retention-v2',
      '0 20 * * *',
      'select public.purge_retention_v2()'
    );
  else
    raise notice 'pg_cron/cron.job not installed; schedule bengkel-purge-no-shows-v2 and bengkel-retention-v2 manually at 0 19 and 0 20 * * *';
  end if;
end;
$$;

commit;