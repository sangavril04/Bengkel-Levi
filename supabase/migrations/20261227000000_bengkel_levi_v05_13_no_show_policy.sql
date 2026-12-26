-- Bengkel Levi — no-show policy v0.5.13
-- pending past 7 days: purge automatically (record cancellation + event).
-- confirmed past 7 days: never purge; shown in admin as "Perlu diperiksa".
-- Staff can mark Selesai (service_history) or Tidak datang (no_show + delete).
-- Both actions are idempotent and require active staff.

begin;

-- 1) Purge only pending bookings past 7 days (no confirmed purging).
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
begin
  for v_booking_id in
    select b.id
    from public.bookings_v2 b
    where b.booking_status = 'pending'
      and coalesce(b.scheduled_at, (b.service_date::timestamp at time zone 'Asia/Jakarta')) < now() - interval '7 days'
      and not exists (
        select 1 from public.service_history_v2 sh where sh.booking_id = b.id
      )
  loop
    select b.customer_id, b.service_date, b.idempotency_key_hash, b.token_hash
      into v_customer_id, v_service_date, v_idem_hash, v_token_hash
    from public.bookings_v2 b
    where b.id = v_booking_id
    for update;

    if not found then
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

-- 2) Admin list: add computed "Perlu diperiksa" for confirmed past 7 days.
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
          v.make, v.model, v.year, v.plate_normalized,
          case
            when b.booking_status = 'confirmed'
             and coalesce(b.scheduled_at, (b.service_date::timestamp at time zone 'Asia/Jakarta')) < now() - interval '7 days'
            then true else false
          end as needs_review,
          case
            when b.booking_status = 'confirmed'
             and coalesce(b.scheduled_at, (b.service_date::timestamp at time zone 'Asia/Jakarta')) < now() - interval '7 days'
            then 'Perlu diperiksa' else null
          end as review_label
        from public.bookings_v2 b
        join public.customers_v2 c on c.id = b.customer_id
        left join public.vehicles_v2 v on v.id = b.vehicle_id
      ) t
    ),
    '[]'::jsonb
  );
end;
$$;

-- 3) Staff no-show action: record no_show, then delete. Idempotent, staff only.
create or replace function public.no_show_booking_staff_v2(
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
  v_current_status text;
  v_outcome text;
  v_reason text;
begin
  if not public.is_staff() then
    raise exception 'Forbidden' using errcode = '42501';
  end if;

  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'Alasan tidak datang wajib' using errcode = '22023';
  end if;

  select b.customer_id, b.service_date, b.idempotency_key_hash, b.token_hash, b.booking_status
    into v_customer_id, v_service_date, v_idem_hash, v_token_hash, v_current_status
  from public.bookings_v2 b
  where b.id = p_booking_id
  for update;

  if found then
    if v_current_status <> 'confirmed' then
      raise exception 'Booking belum dikonfirmasi' using errcode = '22023';
    end if;

    insert into public.booking_cancellations_v2 (
      booking_id, customer_id, service_date, canceled_by_type,
      reason_code, outcome, idempotency_key_hash, token_hash
    )
    values (
      p_booking_id, v_customer_id, v_service_date, 'staff',
      btrim(p_reason), 'no_show', v_idem_hash, v_token_hash
    )
    returning id into v_cancellation_id;

    insert into public.booking_events_v2 (booking_id, event_type, actor_type, metadata)
    values (
      p_booking_id, 'booking_no_show_reported', 'staff',
      jsonb_build_object('reason_code', btrim(p_reason))
    );

    delete from public.bookings_v2 where id = p_booking_id;

    return jsonb_build_object('cancellation_id', v_cancellation_id, 'idempotent', false);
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

  if exists (select 1 from public.service_history_v2 sh where sh.booking_id = p_booking_id) then
    raise exception 'Booking sudah selesai/tidak bisa ditandai tidak datang' using errcode = '22023';
  end if;

  raise exception 'Booking tidak ditemukan' using errcode = 'P0001';
end;
$$;

-- 4) Privileges: no public/anon execute for staff actions.
revoke all on function public.no_show_booking_staff_v2(uuid, text) from public, anon;
grant execute on function public.no_show_booking_staff_v2(uuid, text) to authenticated;

commit;
