-- Gỡ cổng nối trợ lý. TẮT OAuth server trước, rồi mới chạy file này (gỡ chốt khi còn token là mở đường ghi).
begin;
set local lock_timeout = '5s';
alter role authenticator reset pgrst.db_pre_request;
notify pgrst, 'reload config';
do $$
declare b record;
begin
  for b in select c.relname as t from pg_catalog.pg_class c
           where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') loop
    execute format('drop policy if exists ketnoi_doc on public.%I', b.t);
    execute format('drop policy if exists ketnoi_them on public.%I', b.t);
    execute format('drop policy if exists ketnoi_sua on public.%I', b.t);
    execute format('drop policy if exists ketnoi_xoa on public.%I', b.t);
    execute format('drop trigger if exists aaa_chan_ghi_ket_noi on public.%I', b.t);
  end loop;
end $$;
drop policy if exists ketnoi_kho_tep on storage.objects;
drop function if exists public.chot_ket_noi();
drop function if exists public.chan_ghi_ket_noi();
drop table if exists public.tro_ly_nguoi_dung;
drop function if exists public.ket_noi_duoc();
drop function if exists public.la_ket_noi();
commit;
