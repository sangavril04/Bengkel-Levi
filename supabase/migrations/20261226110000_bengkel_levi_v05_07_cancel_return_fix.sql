-- Bengkel Levi — v0.5 cancel/no-show fix (staging only)
-- The first staging apply of 04 predated the returning id into
-- cancellation_id clauses. Without it, cancellation_contact_tasks inserted a
-- NULL cancellation_id. This replaces the three terminal transitions with the
-- audited 04 definitions, including the idempotency/return clauses.
begin;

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

commit;