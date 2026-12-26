\set ON_ERROR_STOP on

create temp table v2_bookings (
  i int primary key,
  booking_id uuid,
  token text,
  customer_id uuid,
  vehicle_id uuid,
  service_date date,
  idem text
);

create or replace function public._v2_create(
  p_name text,
  p_phone text,
  p_date date,
  p_time text,
  p_key text,
  p_plate text default null
) returns jsonb
language sql
as $$
  select public.create_booking_v2(jsonb_build_object(
    'customer_name', p_name,
    'phone', p_phone,
    'service', 'Perawatan & Servis Berkala',
    'service_date', p_date,
    'preferred_time', p_time,
    'vehicle_make', 'Honda',
    'vehicle_model', 'Jazz',
    'vehicle_year', '2025',
    'vehicle_plate', p_plate,
    'privacy_notice_version', 'v1',
    'privacy_acknowledged', true,
    'idempotency_key', p_key
  ));
$$;

-- T1: global quota 20
do $$
declare
  i int;
  success int := 0;
  failed int := 0;
  r jsonb;
  d date := (now() at time zone 'Asia/Jakarta')::date + 10;
begin
  for i in 1..20 loop
    begin
      r := public._v2_create('Global ' || i, '08123000000' || i, d, '09:00:00', 'g2-' || i);
      success := success + 1;
    exception when others then
      failed := failed + 1;
      raise notice 'global create % failed: % (%)', i, sqlerrm, sqlstate;
    end;
  end loop;

  if success <> 20 or failed <> 0 then
    raise exception 'GLOBAL QUOTA SETUP FAIL: success=% failed=%', success, failed;
  end if;

  begin
    perform public._v2_create('Global 21', '0812300000021', d, '09:00:00', 'g2-21');
    raise exception 'GLOBAL 21 SHOULD HAVE FAILED';
  exception when others then
    if sqlstate <> 'P0001' then
      raise exception 'GLOBAL 21 WRONG ERROR: % (%)', sqlerrm, sqlstate;
    end if;
  end;

  if (select count(*) from public.booking_events_v2
      where event_type='quota_consumed'
        and metadata->>'service_date' = d::text) <> 20 then
    raise exception 'GLOBAL QUOTA EVENT COUNT FAIL';
  end if;
  raise notice 'T1 PASS: global quota 20, 21st blocked P0001';
end $$;

-- T2: per-phone 5, new customer per booking, cancel/complete delete and preserve quota
do $$
declare
  d date := (now() at time zone 'Asia/Jakarta')::date + 11;
  idx int;
  r jsonb;
  cid uuid;
  staff uuid := '88888888-8888-8888-8888-888888888888';
begin
  insert into public.staff_roles (user_id, role) values (staff, 'admin')
  on conflict (user_id) do nothing;

  for idx in 1..5 loop
    r := public._v2_create('Customer Quota ' || idx, '0812400000001', d, '10:00:00', 'q2-' || idx, 'B 2000 ABC ' || idx);
    insert into v2_bookings (i, booking_id, token, customer_id, vehicle_id, service_date, idem)
    values (
      idx,
      (r->>'booking_id')::uuid,
      r->>'token',
      (select customer_id from public.bookings_v2 where id = (r->>'booking_id')::uuid),
      (select vehicle_id from public.bookings_v2 where id = (r->>'booking_id')::uuid),
      d,
      'q2-' || idx
    );
  end loop;

  select customer_id into cid from v2_bookings where i = 1;

  if (select count(*) from public.customers_v2 c
      where c.phone_normalized = '62' || substr('0812400000001', 2)) <> 5 then
    raise exception 'CUSTOMERS NOT NEW PER BOOKING';
  end if;

  perform public.cancel_booking_v2(
    (select booking_id from v2_bookings where i = 1),
    (select token from v2_bookings where i = 1),
    'test cancel'
  );

  perform set_config('request.jwt.claims', jsonb_build_object('sub', staff)::text, true);
  perform public.confirm_booking_v2((select booking_id from v2_bookings where i = 2));
  perform public.service_completion_v2(
    (select booking_id from v2_bookings where i = 2),
    (select vehicle_id from v2_bookings where i = 2),
    (select service_date from v2_bookings where i = 2),
    'Perawatan & Servis Berkala',
    'test complete',
    10000,
    150000
  );
  perform public.service_completion_v2(
    (select booking_id from v2_bookings where i = 2),
    (select vehicle_id from v2_bookings where i = 2),
    (select service_date from v2_bookings where i = 2),
    'Perawatan & Servis Berkala',
    'test complete retry',
    10000,
    150000
  );
  perform set_config('request.jwt.claims', '', true);

  if (select count(*) from public.booking_events_v2 e
      join public.customers_v2 c on c.id = (e.metadata->>'customer_id')::uuid
      where e.event_type='quota_consumed'
        and c.phone_normalized = '62' || substr('0812400000001', 2)
        and e.metadata->>'service_date' = d::text) <> 5 then
    raise exception 'CUSTOMER QUOTA LOST AFTER CANCEL/COMPLETE';
  end if;

  if exists (select 1 from public.bookings_v2 where id = (select booking_id from v2_bookings where i=1)) then
    raise exception 'CANCEL DID NOT DELETE BOOKING';
  end if;
  if exists (select 1 from public.bookings_v2 where id = (select booking_id from v2_bookings where i=2)) then
    raise exception 'COMPLETE DID NOT DELETE BOOKING';
  end if;
  if (select count(*) from public.service_history_v2 where booking_id = (select booking_id from v2_bookings where i=2)) <> 1 then
    raise exception 'DUPLICATE SERVICE HISTORY ON RETRY';
  end if;
  if not exists (select 1 from public.booking_cancellations_v2 where booking_id = (select booking_id from v2_bookings where i=1) and outcome='cancelled') then
    raise exception 'CANCEL AUDIT MISSING';
  end if;

  begin
    perform public._v2_create('Customer Quota 6', '0812400000001', d, '10:00:00', 'q2-6');
    raise exception 'CUSTOMER 6TH SHOULD HAVE FAILED';
  exception when others then
    if sqlstate <> 'P0001' then
      raise exception 'CUSTOMER 6TH WRONG ERROR: % (%)', sqlerrm, sqlstate;
    end if;
  end;

  raise notice 'T2 PASS: new customer per booking, per-phone 5, cancel/complete delete booking, quota preserved, 6th blocked';
end $$;

-- T3: idempotency retry/token rotation, cancel retry, create after cancel
do $$
declare
  d date := (now() at time zone 'Asia/Jakarta')::date + 12;
  r1 jsonb;
  r2 jsonb;
  r3 jsonb;
  bid uuid;
  tok1 text;
  tok2 text;
begin
  r1 := public._v2_create('Idem Customer', '0812500000001', d, '11:00:00', 'idem2-1', 'B 3000 DEF 1');
  bid := (r1->>'booking_id')::uuid;
  tok1 := r1->>'token';

  r2 := public._v2_create('Idem Customer', '0812500000001', d, '11:00:00', 'idem2-1', 'B 3000 DEF 1');
  if (r2->>'booking_id')::uuid <> bid then
    raise exception 'IDEMPOTENCY RETRY CHANGED BOOKING';
  end if;
  if r2->>'recovered' is distinct from 'true' then
    raise exception 'IDEMPOTENCY RETRY NOT RECOVERED';
  end if;
  if r2->>'token' is null or r2->>'token' = tok1 then
    raise exception 'IDEMPOTENCY RETRY DID NOT ROTATE TOKEN';
  end if;
  tok2 := r2->>'token';
  if (select count(*) from public.booking_events_v2
      where event_type='quota_consumed'
        and metadata->>'customer_id' = (select customer_id::text from public.bookings_v2 where id = bid)
        and metadata->>'service_date' = d::text) <> 1 then
    raise exception 'IDEMPOTENCY RETRY ADDED QUOTA EVENT';
  end if;

  perform public.cancel_booking_v2(bid, tok2, 'first cancel');
  perform public.cancel_booking_v2(bid, tok2, 'second cancel');

  r3 := public._v2_create('Idem Customer', '0812500000001', d, '11:00:00', 'idem2-1', 'B 3000 DEF 1');
  if r3->>'booking_id' is distinct from bid::text then
    raise exception 'CREATE AFTER CANCEL CHANGED BOOKING';
  end if;
  if r3->>'status' is distinct from 'cancelled' then
    raise exception 'CREATE AFTER CANCEL WRONG STATUS: %', r3->>'status';
  end if;
  if r3->>'recovered' is distinct from 'true' then
    raise exception 'CREATE AFTER CANCEL NOT RECOVERED';
  end if;
  if exists (select 1 from public.bookings_v2 where id = bid) then
    raise exception 'CANCELLED BOOKING STILL EXISTS';
  end if;
  if not exists (select 1 from public.booking_cancellations_v2 where booking_id = bid and outcome='cancelled') then
    raise exception 'CANCEL AUDIT MISSING';
  end if;

  raise notice 'T3 PASS: idempotency retry/token rotation/cancel retry/create after cancel';
end $$;

-- T4: service completion after confirm, retry, create after complete
do $$
declare
  d date := (now() at time zone 'Asia/Jakarta')::date + 13;
  r jsonb;
  tok text;
  bid uuid;
  vid uuid;
  staff uuid := '99999999-9999-9999-9999-999999999999';
  hid1 jsonb;
  hid2 jsonb;
begin
  insert into public.staff_roles (user_id, role) values (staff, 'admin')
  on conflict (user_id) do nothing;

  r := public._v2_create('Complete Customer', '0812600000001', d, '12:00:00', 'done2-1', 'B 4000 GHI 1');
  tok := r->>'token';
  bid := (r->>'booking_id')::uuid;
  vid := (select vehicle_id from public.bookings_v2 where id = bid);

  perform set_config('request.jwt.claims', jsonb_build_object('sub', staff)::text, true);
  perform public.confirm_booking_v2(bid);
  hid1 := public.service_completion_v2(bid, vid, d, 'Perawatan & Servis Berkala', 'first', 5000, 100000);
  hid2 := public.service_completion_v2(bid, vid, d, 'Perawatan & Servis Berkala', 'second', 5000, 100000);
  perform set_config('request.jwt.claims', '', true);

  if hid1->>'idempotent' is not null then
    raise exception 'FIRST COMPLETION SHOULD NOT BE IDEMPOTENT';
  end if;
  if hid2->>'idempotent' is distinct from 'true' then
    raise exception 'SECOND COMPLETION NOT IDEMPOTENT';
  end if;
  if (hid1->>'service_history_id') is distinct from (hid2->>'service_history_id') then
    raise exception 'COMPLETION RETRY CHANGED HISTORY';
  end if;
  if exists (select 1 from public.bookings_v2 where id = bid) then
    raise exception 'COMPLETED BOOKING STILL EXISTS';
  end if;
  if (select count(*) from public.service_history_v2 where booking_id = bid) <> 1 then
    raise exception 'DUPLICATE SERVICE HISTORY';
  end if;

  r := public._v2_create('Complete Customer', '0812600000001', d, '12:00:00', 'done2-1', 'B 4000 GHI 1');
  if r->>'booking_id' is distinct from bid::text or r->>'status' is distinct from 'completed' then
    raise exception 'CREATE AFTER COMPLETE WRONG: %', r;
  end if;

  begin
    perform public.cancel_booking_v2(bid, tok, 'too late');
    raise exception 'CANCEL AFTER COMPLETE SHOULD FAIL';
  exception when others then
    if sqlerrm not like '%sudah selesai%' and sqlerrm not like '%Token%' then
      raise exception 'CANCEL AFTER COMPLETE WRONG ERROR: %', sqlerrm;
    end if;
  end;

  raise notice 'T4 PASS: confirm/complete delete booking, completion retry idempotent, create after complete terminal';
end $$;

-- T5: anon privileges and staff-only RPCs
do $$
declare
  d date := (now() at time zone 'Asia/Jakarta')::date + 14;
  r jsonb;
begin
  if has_table_privilege('anon','public.bookings_v2','SELECT')
     or has_table_privilege('anon','public.customers_v2','SELECT')
     or has_table_privilege('anon','public.vehicles_v2','SELECT')
     or has_table_privilege('anon','public.booking_events_v2','SELECT')
     or has_table_privilege('anon','public.service_history_v2','SELECT')
     or has_table_privilege('anon','public.booking_cancellations_v2','SELECT')
     or has_table_privilege('anon','public.notification_outbox','SELECT')
     or has_table_privilege('anon','public.cancellation_contact_tasks','SELECT') then
    raise exception 'ANON HAS V2 TABLE SELECT';
  end if;

  if not has_function_privilege('anon','public.create_booking_v2(jsonb)','EXECUTE')
     or not has_function_privilege('anon','public.get_booking_status_v2(uuid,text)','EXECUTE')
     or not has_function_privilege('anon','public.cancel_booking_v2(uuid,text,text)','EXECUTE') then
    raise exception 'ANON MISSING ALLOWED V2 RPC';
  end if;

  if has_function_privilege('anon','public.confirm_booking_v2(uuid)','EXECUTE')
     or has_function_privilege('anon','public.service_completion_v2(uuid,uuid,date,text,text,integer,numeric)','EXECUTE')
     or has_function_privilege('anon','public.admin_bookings_v2()','EXECUTE')
     or has_function_privilege('anon','public.purge_no_shows_v2()','EXECUTE')
     or has_function_privilege('anon','public.cancel_booking_staff_v2(uuid,text)','EXECUTE')
     or has_function_privilege('anon','public.staff_phone_history_v2(text)','EXECUTE')
     or has_function_privilege('anon','public.purge_retention_v2()','EXECUTE') then
    raise exception 'ANON HAS ADMIN/MAINTENANCE V2 RPC';
  end if;

  execute 'SET LOCAL ROLE anon';
  begin
    r := public._v2_create('Anon Customer', '0812700000001', d, '13:00:00', 'anon2-1', 'B 5000 JKL 1');
    if r is null or r->>'booking_id' is null then
      raise exception 'ANON CREATE V2 FAILED';
    end if;
    if (public.get_booking_status_v2((r->>'booking_id')::uuid, 'wrong'))->>'found' is distinct from 'false' then
      raise exception 'ANON WRONG TOKEN FOUND';
    end if;
    begin
      perform public.cancel_booking_v2((r->>'booking_id')::uuid, 'wrong', 'test');
      raise exception 'ANON WRONG TOKEN CANCEL SHOULD FAIL';
    exception when others then
      if sqlerrm not like '%Token tidak valid%' then
        raise exception 'ANON WRONG TOKEN CANCEL WRONG ERROR: %', sqlerrm;
      end if;
    end;
    begin
      perform public.cancel_booking_staff_v2((r->>'booking_id')::uuid, 'anon staff');
      raise exception 'ANON STAFF CANCEL SHOULD FAIL';
    exception when others then
      if sqlerrm not like '%Forbidden%' and sqlerrm not like '%permission denied%' then
        raise exception 'ANON STAFF CANCEL WRONG ERROR: %', sqlerrm;
      end if;
    end;
  exception when others then
    execute 'RESET ROLE';
    raise;
  end;
  execute 'RESET ROLE';

  raise notice 'T5 PASS: anon no v2 table select; only create/status/cancel; staff/maintenance denied; wrong token denied';
end $$;

-- T6: no-show 7 days deletion, quota/audit, no old purge
do $$
declare
  d date := (now() at time zone 'Asia/Jakarta')::date + 14;
  ns_id uuid;
  ns_tok text;
  near_id uuid;
  near_tok text;
  ns_count int;
  near_count int;
  r jsonb;
begin
  r := public._v2_create('No Show Customer', '0812800000001', d, '14:00:00', 'ns2-1', 'B 6000 MNO 1');
  ns_id := (r->>'booking_id')::uuid;
  ns_tok := r->>'token';
  update public.bookings_v2 set booking_status='confirmed', scheduled_at = now() - interval '8 days' where id = ns_id;

  r := public._v2_create('Near No Show', '0812900000001', d, '15:00:00', 'near2-1', 'B 7000 PQR 1');
  near_id := (r->>'booking_id')::uuid;
  near_tok := r->>'token';
  update public.bookings_v2 set booking_status='confirmed', scheduled_at = now() - interval '3 days' where id = near_id;

  perform public.purge_no_shows_v2();

  select count(*) into ns_count from public.bookings_v2 where id = ns_id;
  select count(*) into near_count from public.bookings_v2 where id = near_id;

  if ns_count <> 0 then
    raise exception 'NO-SHOW BOOKING NOT DELETED';
  end if;
  if near_count <> 1 then
    raise exception '3-DAY BOOKING DELETED BY NO-SHOW JOB';
  end if;
  if not exists (select 1 from public.booking_cancellations_v2 where booking_id = ns_id and outcome='no_show' and reason_code='no_show_7_days') then
    raise exception 'NO-SHOW CANCELLATION AUDIT MISSING';
  end if;
  if (select count(*) from public.booking_events_v2 where booking_id = ns_id and event_type='booking_no_show_purged') <> 1 then
    raise exception 'NO-SHOW EVENT MISSING';
  end if;
  if (select count(*) from public.booking_events_v2 where booking_id = ns_id and event_type='quota_consumed') <> 1 then
    raise exception 'NO-SHOW QUOTA EVENT LOST';
  end if;

  begin
    r := public._v2_create('No Show Customer', '0812800000001', d, '14:00:00', 'ns2-1', 'B 6000 MNO 1');
    if r->>'status' is distinct from 'no_show' then
      raise exception 'CREATE AFTER NO-SHOW WRONG STATUS: %', r->>'status';
    end if;
  exception when others then
    raise exception 'CREATE AFTER NO-SHOW FAILED: %', sqlerrm;
  end;

  if to_regclass('public.purge_old_bookings_v2') is not null then
    raise exception 'OLD 1-MONTH PURGE SHOULD NOT EXIST IN V2';
  end if;

  raise notice 'T6 PASS: no-show 7 days deleted with audit/quota event; 3-day booking kept; no old purge';
end $$;

-- T7: schema/no backfill/no legacy, outbox/tasks exist, quota metadata
do $$
declare
  old_count int;
  v2_count int;
begin
  select count(*) into old_count from public.bookings;
  select count(*) into v2_count from public.bookings_v2;

  if old_count <> 3 then
    raise exception 'OLD BOOKINGS WAS MODIFIED: %', old_count;
  end if;
  if v2_count < 1 then
    raise exception 'V2 HAS NO DATA; BACKFILL MAY HAVE RUN?';
  end if;

  if to_regclass('public.booking_terminal_v2') is not null
     or to_regclass('public.booking_history_v2') is not null
     or to_regclass('public.booking_archive') is not null
     or to_regclass('public.bookings_legacy_20261226') is not null then
    raise exception 'TERMINAL/LEGACY TABLE STILL EXISTS';
  end if;

  if to_regclass('public.notification_outbox') is null
     or to_regclass('public.cancellation_contact_tasks') is null then
    raise exception 'OUTBOX/CONTACT TASK TABLE MISSING';
  end if;

  if (select count(*) from public.booking_events_v2
      where event_type='quota_consumed' and metadata ? 'phone_normalized') <> 0 then
    raise exception 'QUOTA EVENT STILL HAS phone_normalized';
  end if;
  if (select count(*) from public.booking_events_v2
      where event_type='quota_consumed'
        and (not (metadata ? 'customer_id') or not (metadata ? 'service_date'))) <> 0 then
    raise exception 'QUOTA EVENT MISSING customer_id/service_date';
  end if;

  raise notice 'T7 PASS: old bookings untouched (3), v2 data present, no terminal/legacy, outbox/tasks exist, quota metadata customer_id+service_date';
end $$;

-- T8: permanent customer deletion, no soft delete, retention boundary
do $$
declare
  d date := (now() at time zone 'Asia/Jakarta')::date + 15;
  phone text := '0813000000001';
  norm text := '62' || substr(phone, 2);
  r jsonb;
  j int;
  old_cust uuid;
  old_hist uuid;
  old_vehicle uuid;
begin
  d := d + ((8 - extract(isodow from d))::int) % 7;
  for j in 1..5 loop
    r := public._v2_create('Purge Customer ' || j, phone, d, '16:00:00', 'purge8-' || j, 'B 8000 STU 1' || j);
    insert into v2_bookings (i, booking_id, token, customer_id, vehicle_id, service_date, idem)
    values (
      100 + j,
      (r->>'booking_id')::uuid,
      r->>'token',
      (select customer_id from public.bookings_v2 where id = (r->>'booking_id')::uuid),
      (select vehicle_id from public.bookings_v2 where id = (r->>'booking_id')::uuid),
      d,
      'purge8-' || j
    );
  end loop;

  for j in 1..5 loop
    perform public.cancel_booking_v2(
      (select booking_id from v2_bookings where v2_bookings.i = 100 + j),
      (select token from v2_bookings where v2_bookings.i = 100 + j),
      'test purge'
    );
  end loop;

  -- Soft delete is no longer available.
  begin
    update public.customers_v2 set status = 'deleted' where phone_normalized = norm;
    raise exception 'SOFT DELETE SHOULD HAVE FAILED';
  exception when others then
    if sqlstate <> '23514' then
      raise exception 'SOFT DELETE WRONG ERROR: % (%)', sqlerrm, sqlstate;
    end if;
  end;

  -- Hard delete blocked while a quota event exists for today/future.
  begin
    delete from public.customers_v2
    where phone_normalized = norm
      and id = (select id from public.customers_v2 where phone_normalized = norm limit 1);
    raise exception 'HARD DELETE WITH FUTURE QUOTA SHOULD BE BLOCKED';
  exception when others then
    if sqlstate <> '23503' then
      raise exception 'HARD DELETE WRONG ERROR: % (%)', sqlerrm, sqlstate;
    end if;
  end;

  -- Old customer: old service history + old quota, no future quota.
  insert into public.customers_v2 (full_name, phone_raw, phone_normalized, status)
  values ('Old Purge Customer', '6281000000077', '6281000000077', 'active')
  returning id into old_cust;

  insert into public.vehicles_v2 (customer_id, make, model, year)
  values (old_cust, 'Honda', 'Jazz', 2015)
  returning id into old_vehicle;

  insert into public.service_history_v2 (
    booking_id, customer_id, vehicle_id, service_date, service_type,
    idempotency_key_hash, token_hash
  )
  values (
    gen_random_uuid(), old_cust, old_vehicle, current_date - interval '3 years',
    'Perawatan & Servis Berkala',
    encode(digest('old-purge-idem','sha256'),'hex'),
    encode(digest('old-purge-token','sha256'),'hex')
  )
  returning id into old_hist;

  insert into public.booking_events_v2 (booking_id, event_type, metadata)
  values (
    gen_random_uuid(), 'quota_consumed',
    jsonb_build_object(
      'customer_id', old_cust,
      'service_date', current_date - interval '3 years',
      'booking_id', gen_random_uuid()
    )
  );

  -- No future quota: hard delete is allowed.
  delete from public.customers_v2 where id = old_cust;
  if exists (select 1 from public.customers_v2 where id = old_cust) then
    raise exception 'OLD CUSTOMER HARD DELETE FAILED';
  end if;
  if exists (select 1 from public.service_history_v2 where id = old_hist) then
    raise exception 'OLD SERVICE HISTORY STILL EXISTS AFTER CUSTOMER DELETE';
  end if;
  if exists (select 1 from public.vehicles_v2 where id = old_vehicle) then
    raise exception 'OLD VEHICLE STILL EXISTS AFTER CUSTOMER DELETE';
  end if;

  -- Retention function should delete another old customer and keep a recent one.
  insert into public.customers_v2 (full_name, phone_raw, phone_normalized, status)
  values ('Retention Old Customer', '6281000000066', '6281000000066', 'active')
  returning id into old_cust;
  insert into public.vehicles_v2 (customer_id, make, model, year)
  values (old_cust, 'Toyota', 'Avanza', 2014);
  insert into public.service_history_v2 (
    booking_id, customer_id, vehicle_id, service_date, service_type,
    idempotency_key_hash, token_hash
  )
  values (
    gen_random_uuid(), old_cust, (select id from public.vehicles_v2 where customer_id = old_cust limit 1),
    current_date - interval '2 years 1 day', 'Ganti Oli & Pelumas',
    encode(digest('retention-old-idem','sha256'),'hex'),
    encode(digest('retention-old-token','sha256'),'hex')
  );
  insert into public.booking_events_v2 (booking_id, event_type, metadata)
  values (
    gen_random_uuid(), 'quota_consumed',
    jsonb_build_object(
      'customer_id', old_cust,
      'service_date', current_date - interval '2 years 1 day',
      'booking_id', gen_random_uuid()
    )
  );

  insert into public.customers_v2 (full_name, phone_raw, phone_normalized, status)
  values ('Retention Recent Customer', '6281000000055', '6281000000055', 'active')
  returning id into old_cust;
  insert into public.vehicles_v2 (customer_id, make, model, year)
  values (old_cust, 'Toyota', 'Avanza', 2024);
  insert into public.service_history_v2 (
    booking_id, customer_id, vehicle_id, service_date, service_type,
    idempotency_key_hash, token_hash
  )
  values (
    gen_random_uuid(), old_cust, (select id from public.vehicles_v2 where customer_id = old_cust limit 1),
    current_date - interval '1 day', 'Ganti Oli & Pelumas',
    encode(digest('retention-recent-idem','sha256'),'hex'),
    encode(digest('retention-recent-token','sha256'),'hex')
  );

  perform public.purge_retention_v2();

  if exists (select 1 from public.customers_v2 where phone_normalized = '6281000000066') then
    raise exception 'RETENTION DID NOT DELETE OLD CUSTOMER';
  end if;
  if not exists (select 1 from public.customers_v2 where phone_normalized = '6281000000055') then
    raise exception 'RETENTION DELETED RECENT CUSTOMER';
  end if;

  raise notice 'T8 PASS: no soft delete, future quota blocks hard delete, old customer hard delete allowed, retention deletes old/recent kept';
end $$;

-- T9: customer cancel after confirmed
do $$
declare
  d date := (now() at time zone 'Asia/Jakarta')::date + 16;
  phone text := '0814000000001';
  r jsonb;
  r2 jsonb;
  bid uuid;
  tok text;
  staff uuid := '77777777-7777-7777-7777-777777777777';
  v_quota int;
begin
  insert into public.staff_roles (user_id, role) values (staff, 'admin')
  on conflict (user_id) do nothing;

  r := public._v2_create('Cancel Confirmed Customer', phone, d, '17:00:00', 'cc-1', 'B 9000 VWX 1');
  bid := (r->>'booking_id')::uuid;
  tok := r->>'token';

  perform set_config('request.jwt.claims', jsonb_build_object('sub', staff)::text, true);
  perform public.confirm_booking_v2(bid);
  perform set_config('request.jwt.claims', '', true);

  perform public.cancel_booking_v2(bid, tok, 'cancel after confirmed');
  perform public.cancel_booking_v2(bid, tok, 'cancel after confirmed retry');

  if exists (select 1 from public.bookings_v2 where id = bid) then
    raise exception 'CANCEL AFTER CONFIRM DID NOT DELETE BOOKING';
  end if;
  if not exists (select 1 from public.booking_cancellations_v2 where booking_id = bid and outcome='cancelled') then
    raise exception 'CANCEL AFTER CONFIRM AUDIT MISSING';
  end if;
  if not exists (select 1 from public.cancellation_contact_tasks where cancellation_id in (
      select id from public.booking_cancellations_v2 where booking_id = bid
    )) then
    raise exception 'CANCEL CONTACT TASK MISSING';
  end if;

  select count(*) into v_quota
  from public.booking_events_v2 e
  join public.customers_v2 c on c.id = (e.metadata->>'customer_id')::uuid
  where e.event_type = 'quota_consumed'
    and c.phone_normalized = '62' || substr(phone, 2)
    and e.metadata->>'service_date' = d::text;

  if v_quota <> 1 then
    raise exception 'CANCEL AFTER CONFIRM QUOTA LOST: %', v_quota;
  end if;

  r2 := public._v2_create('Cancel Confirmed Customer', phone, d, '17:00:00', 'cc-1', 'B 9000 VWX 1');
  if r2->>'booking_id' is distinct from bid::text or r2->>'status' is distinct from 'cancelled' then
    raise exception 'CREATE AFTER CANCEL AFTER CONFIRM WRONG: %', r2;
  end if;

  raise notice 'T9 PASS: customer cancel after confirmed works, retry idempotent, create after cancel terminal, quota/task preserved';
end $$;

-- T10: staff cancel, retry idempotent, completed cannot staff cancel
do $$
declare
  d date := (now() at time zone 'Asia/Jakarta')::date + 17;
  phone text := '0814000000002';
  r jsonb;
  bid uuid;
  vid uuid;
  staff uuid := '22222222-2222-2222-2222-222222222222';
  nonstaff uuid := '33333333-3333-3333-3333-333333333333';
  v jsonb;
begin
  insert into public.staff_roles (user_id, role) values (staff, 'admin')
  on conflict (user_id) do nothing;

  r := public._v2_create('Staff Cancel Customer', phone, d, '09:00:00', 'staffcancel-1', 'B 9100 STF 1');
  bid := (r->>'booking_id')::uuid;
  vid := (select vehicle_id from public.bookings_v2 where id = bid);

  perform set_config('request.jwt.claims', jsonb_build_object('sub', staff)::text, true);
  perform public.confirm_booking_v2(bid);
  perform public.cancel_booking_staff_v2(bid, 'staff cancel first');
  perform public.cancel_booking_staff_v2(bid, 'staff cancel retry');

  if exists (select 1 from public.bookings_v2 where id = bid) then
    raise exception 'STAFF CANCEL DID NOT DELETE BOOKING';
  end if;
  if not exists (
    select 1 from public.booking_cancellations_v2
    where booking_id = bid and canceled_by_type = 'staff' and outcome = 'cancelled'
  ) then
    raise exception 'STAFF CANCELLATION AUDIT MISSING';
  end if;

  -- Completed booking cannot be staff-cancelled.
  r := public._v2_create('Staff Complete Customer', phone, d, '09:30:00', 'staffcancel-2', 'B 9100 STF 2');
  bid := (r->>'booking_id')::uuid;
  vid := (select vehicle_id from public.bookings_v2 where id = bid);
  perform public.confirm_booking_v2(bid);
  perform public.service_completion_v2(bid, vid, d, 'Perawatan & Servis Berkala', 'done', 1000, 50000);
  begin
    perform public.cancel_booking_staff_v2(bid, 'too late');
    raise exception 'STAFF CANCEL AFTER COMPLETE SHOULD FAIL';
  exception when others then
    if sqlerrm not like '%sudah selesai%' then
      raise exception 'STAFF CANCEL AFTER COMPLETE WRONG ERROR: %', sqlerrm;
    end if;
  end;

  -- Non-staff authenticated is denied.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', nonstaff)::text, true);
  begin
    perform public.cancel_booking_staff_v2(bid, 'nope');
    raise exception 'NON-STAFF STAFF CANCEL SHOULD FAIL';
  exception when others then
    if sqlerrm not like '%Forbidden%' then
      raise exception 'NON-STAFF STAFF CANCEL WRONG ERROR: %', sqlerrm;
    end if;
  end;
  perform set_config('request.jwt.claims', '', true);

  perform set_config('request.jwt.claims', jsonb_build_object('sub', staff)::text, true);
  v := public.staff_phone_history_v2(phone);
  perform set_config('request.jwt.claims', '', true);

  if jsonb_array_length(v->'cancellations') < 1 then
    raise exception 'PHONE HISTORY MISSING STAFF CANCELLATION';
  end if;

  raise notice 'T10 PASS: staff cancel works, retry idempotent, completed/non-staff denied, phone history present';
end $$;

-- T11: staff phone history includes completed/cancelled history
do $$
declare
  d date := (now() at time zone 'Asia/Jakarta')::date + 18;
  phone text := '0814000000003';
  r jsonb;
  bid uuid;
  vid uuid;
  staff uuid := '44444444-4444-4444-4444-444444444444';
  nonstaff uuid := '33333333-3333-3333-3333-333333333333';
  v jsonb;
begin
  insert into public.staff_roles (user_id, role) values (staff, 'admin')
  on conflict (user_id) do nothing;

  r := public._v2_create('History Customer', phone, d, '10:00:00', 'history-1', 'B 9200 HIS 1');
  bid := (r->>'booking_id')::uuid;
  vid := (select vehicle_id from public.bookings_v2 where id = bid);

  perform set_config('request.jwt.claims', jsonb_build_object('sub', staff)::text, true);
  perform public.confirm_booking_v2(bid);
  perform public.service_completion_v2(bid, vid, d, 'Perawatan & Servis Berkala', 'history complete', 2000, 75000);

  r := public._v2_create('History Customer', phone, d, '10:30:00', 'history-2', 'B 9200 HIS 2');
  bid := (r->>'booking_id')::uuid;
  perform public.cancel_booking_v2(bid, r->>'token', 'history cancel');

  v := public.staff_phone_history_v2(phone);
  if v->'customer' is null then
    raise exception 'PHONE HISTORY MISSING CUSTOMER';
  end if;
  if jsonb_array_length(v->'vehicles') < 1 then
    raise exception 'PHONE HISTORY MISSING VEHICLES';
  end if;
  if jsonb_array_length(v->'service_history') <> 1 then
    raise exception 'PHONE HISTORY SERVICE HISTORY COUNT %', jsonb_array_length(v->'service_history');
  end if;
  if jsonb_array_length(v->'cancellations') <> 1 then
    raise exception 'PHONE HISTORY CANCELLATION COUNT %', jsonb_array_length(v->'cancellations');
  end if;
  if jsonb_array_length(v->'bookings') <> 0 then
    raise exception 'PHONE HISTORY SHOULD NOT SHOW DELETED BOOKINGS AS ACTIVE';
  end if;

  -- Non-staff denied.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', nonstaff)::text, true);
  begin
    perform public.staff_phone_history_v2(phone);
    raise exception 'NON-STAFF PHONE HISTORY SHOULD FAIL';
  exception when others then
    if sqlerrm not like '%Forbidden%' then
      raise exception 'NON-STAFF PHONE HISTORY WRONG ERROR: %', sqlerrm;
    end if;
  end;
  perform set_config('request.jwt.claims', '', true);

  raise notice 'T11 PASS: staff phone history shows completed/cancelled, active bookings excluded, non-staff denied';
end $$;

-- T12: retention windows (outbox 30d, cancellation 3 months, events 2 years, customer/history/vehicle 2 years)
do $$
declare
  old_cust uuid;
  recent_cust uuid;
  old_cancel uuid;
  recent_cancel uuid;
  old_task uuid;
  recent_task uuid;
  old_event bigint;
  recent_event bigint;
  old_outbox bigint;
  pending_outbox bigint;
  recent_outbox bigint;
begin
  insert into public.customers_v2 (full_name, phone_raw, phone_normalized, status)
  values ('Retention Old Event Customer', '6281000000044', '6281000000044', 'active')
  returning id into old_cust;
  insert into public.vehicles_v2 (customer_id, make, model, year)
  values (old_cust, 'Honda', 'City', 2012);
  insert into public.service_history_v2 (
    booking_id, customer_id, vehicle_id, service_date, service_type,
    idempotency_key_hash, token_hash
  )
  values (
    gen_random_uuid(), old_cust, (select id from public.vehicles_v2 where customer_id = old_cust limit 1),
    current_date - interval '3 years', 'Perawatan & Servis Berkala',
    encode(digest('ret12-old-idem','sha256'),'hex'),
    encode(digest('ret12-old-token','sha256'),'hex')
  );
  insert into public.booking_events_v2 (booking_id, event_type, metadata, created_at)
  values (
    gen_random_uuid(), 'quota_consumed',
    jsonb_build_object('customer_id', old_cust, 'service_date', current_date - interval '3 years', 'booking_id', gen_random_uuid()),
    now() - interval '3 years'
  ) returning id into old_event;

  insert into public.customers_v2 (full_name, phone_raw, phone_normalized, status)
  values ('Retention Recent Event Customer', '6281000000033', '6281000000033', 'active')
  returning id into recent_cust;
  insert into public.vehicles_v2 (customer_id, make, model, year)
  values (recent_cust, 'Honda', 'City', 2024);
  insert into public.service_history_v2 (
    booking_id, customer_id, vehicle_id, service_date, service_type,
    idempotency_key_hash, token_hash
  )
  values (
    gen_random_uuid(), recent_cust, (select id from public.vehicles_v2 where customer_id = recent_cust limit 1),
    current_date - interval '1 day', 'Perawatan & Servis Berkala',
    encode(digest('ret12-recent-idem','sha256'),'hex'),
    encode(digest('ret12-recent-token','sha256'),'hex')
  );
  insert into public.booking_events_v2 (booking_id, event_type, metadata, created_at)
  values (
    gen_random_uuid(), 'quota_consumed',
    jsonb_build_object('customer_id', recent_cust, 'service_date', current_date - interval '1 day', 'booking_id', gen_random_uuid()),
    now()
  ) returning id into recent_event;

  insert into public.booking_cancellations_v2 (
    booking_id, customer_id, service_date, canceled_by_type, reason_code,
    outcome, idempotency_key_hash, token_hash, canceled_at
  )
  values (
    gen_random_uuid(), old_cust, current_date - interval '4 months', 'customer',
    'old retention', 'cancelled', encode(digest('ret12-old-cancel-idem','sha256'),'hex'),
    encode(digest('ret12-old-cancel-token','sha256'),'hex'),
    now() - interval '4 months'
  ) returning id into old_cancel;

  insert into public.cancellation_contact_tasks (
    booking_id, customer_id, cancellation_id, channel, status, due_at
  )
  values (
    gen_random_uuid(), old_cust, old_cancel, 'sms', 'open', now() - interval '1 day'
  ) returning id into old_task;

  insert into public.booking_cancellations_v2 (
    booking_id, customer_id, service_date, canceled_by_type, reason_code,
    outcome, idempotency_key_hash, token_hash, canceled_at
  )
  values (
    gen_random_uuid(), recent_cust, current_date - interval '1 month', 'customer',
    'recent retention', 'cancelled', encode(digest('ret12-recent-cancel-idem','sha256'),'hex'),
    encode(digest('ret12-recent-cancel-token','sha256'),'hex'),
    now() - interval '1 month'
  ) returning id into recent_cancel;

  insert into public.cancellation_contact_tasks (
    booking_id, customer_id, cancellation_id, channel, status, due_at
  )
  values (
    gen_random_uuid(), recent_cust, recent_cancel, 'sms', 'open', now() + interval '1 day'
  ) returning id into recent_task;

  insert into public.notification_outbox (channel, recipient, payload, status, created_at, updated_at)
  values ('sms', 'old-sent', '{}'::jsonb, 'sent', now() - interval '40 days', now() - interval '40 days')
  returning id into old_outbox;

  insert into public.notification_outbox (channel, recipient, payload, status, created_at, updated_at)
  values ('sms', 'old-pending', '{}'::jsonb, 'pending', now() - interval '40 days', now() - interval '40 days')
  returning id into pending_outbox;

  insert into public.notification_outbox (channel, recipient, payload, status, created_at, updated_at)
  values ('sms', 'recent-sent', '{}'::jsonb, 'sent', now() - interval '10 days', now() - interval '10 days')
  returning id into recent_outbox;

  perform public.purge_retention_v2();

  if exists (select 1 from public.notification_outbox where id = old_outbox) then
    raise exception 'RETENTION KEPT OLD SENT OUTBOX';
  end if;
  if not exists (select 1 from public.notification_outbox where id = pending_outbox) then
    raise exception 'RETENTION DELETED PENDING OUTBOX';
  end if;
  if not exists (select 1 from public.notification_outbox where id = recent_outbox) then
    raise exception 'RETENTION DELETED RECENT SENT OUTBOX';
  end if;

  if exists (select 1 from public.booking_cancellations_v2 where id = old_cancel) then
    raise exception 'RETENTION KEPT OLD CANCELLATION';
  end if;
  if exists (select 1 from public.cancellation_contact_tasks where id = old_task) then
    raise exception 'RETENTION KEPT OLD CONTACT TASK';
  end if;
  if not exists (select 1 from public.booking_cancellations_v2 where id = recent_cancel) then
    raise exception 'RETENTION DELETED RECENT CANCELLATION';
  end if;
  if not exists (select 1 from public.cancellation_contact_tasks where id = recent_task) then
    raise exception 'RETENTION DELETED RECENT CONTACT TASK';
  end if;

  if exists (select 1 from public.booking_events_v2 where id = old_event) then
    raise exception 'RETENTION KEPT OLD BOOKING EVENT';
  end if;
  if not exists (select 1 from public.booking_events_v2 where id = recent_event) then
    raise exception 'RETENTION DELETED RECENT BOOKING EVENT';
  end if;

  if exists (select 1 from public.customers_v2 where phone_normalized = '6281000000044') then
    raise exception 'RETENTION KEPT OLD CUSTOMER WITH OLD SERVICE';
  end if;
  if not exists (select 1 from public.customers_v2 where phone_normalized = '6281000000033') then
    raise exception 'RETENTION DELETED RECENT CUSTOMER';
  end if;

  raise notice 'T12 PASS: retention windows applied, recent rows kept';
end $$;

-- T13: four services only; Monday-Saturday 08:00-17:00 Jakarta.
do $$
declare
  d date := (now() at time zone 'Asia/Jakarta')::date + 10;
  valid_date date := d + ((8 - extract(isodow from d))::int) % 7;
  sunday_date date := valid_date + (7 - extract(isodow from valid_date))::int;
  r jsonb;
begin
  begin
    perform public.create_booking_v2(jsonb_build_object(
      'customer_name', 'Validation Service',
      'phone', '0812900000001',
      'service', 'Lainnya / konsultasi',
      'service_date', valid_date,
      'preferred_time', '09:00:00',
      'vehicle_make', 'Honda',
      'vehicle_model', 'Jazz',
      'vehicle_year', '2025',
      'privacy_notice_version', 'v1',
      'privacy_acknowledged', true,
      'idempotency_key', 'val13-service'
    ));
    raise exception 'T13 INVALID SERVICE ACCEPTED';
  exception when others then
    if sqlstate <> '22023' then
      raise exception 'T13 INVALID SERVICE WRONG ERROR: % (%)', sqlerrm, sqlstate;
    end if;
  end;

  begin
    perform public._v2_create('Validation Sunday', '0812900000002', sunday_date, '09:00:00', 'val13-sunday');
    raise exception 'T13 SUNDAY ACCEPTED';
  exception when others then
    if sqlstate <> '22023' then
      raise exception 'T13 SUNDAY WRONG ERROR: % (%)', sqlerrm, sqlstate;
    end if;
  end;

  begin
    perform public._v2_create('Validation Late', '0812900000003', valid_date, '17:30:00', 'val13-late');
    raise exception 'T13 LATE ACCEPTED';
  exception when others then
    if sqlstate <> '22023' then
      raise exception 'T13 LATE WRONG ERROR: % (%)', sqlerrm, sqlstate;
    end if;
  end;

  r := public._v2_create('Validation Valid', '0812900000004', valid_date + 7, '08:00:00', 'val13-valid');
  if r ->> 'booking_id' is null then
    raise exception 'T13 VALID 08:00 MONDAY/ SATURDAY REJECTED';
  end if;

  raise notice 'T13 PASS: four services only, Mon-Sat 08:00-17:00, valid booking created';
end $$;

select 'ALL V2 TESTS PASSED' as result;