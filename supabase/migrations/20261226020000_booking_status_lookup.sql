-- Minimal booking status lookup by UUID. Returns only status, no customer/vehicle data.
-- Applied on production after approval.

create or replace function public.get_booking_status(p_ref uuid)
returns jsonb
language sql
security definer
set search_path = public, pg_temp
as $$
  select case
    when b.id is null then jsonb_build_object('found', false)
    else jsonb_build_object(
      'found', true,
      'status', b.status,
      'status_label',
      case b.status
        when 'menunggu' then 'Menunggu'
        when 'belum_dikonfirmasi' then 'Belum dikonfirmasi'
        when 'sudah_dikonfirmasi' then 'Sudah dikonfirmasi'
        when 'sedang_dikerjakan' then 'Sedang dikerjakan'
        when 'selesai' then 'Selesai'
        when 'dibatalkan' then 'Dibatalkan'
        else b.status
      end
    )
  end
  from public.bookings b
  where b.id = p_ref;
$$;

grant execute on function public.get_booking_status(uuid) to anon, authenticated;