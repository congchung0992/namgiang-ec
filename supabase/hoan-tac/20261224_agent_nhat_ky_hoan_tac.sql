-- Trước khi gỡ phải vô hiệu hoá tài khoản agent có quyền gd và sao lưu nhật ký.
begin;
set local lock_timeout='5s';
drop event trigger if exists agent_bang_moi;
drop policy if exists agent_them on storage.objects;
drop policy if exists agent_sua on storage.objects;
drop policy if exists agent_xoa on storage.objects;
do $$
declare b record;
begin
  for b in select relname from pg_catalog.pg_class
    where relnamespace='public'::regnamespace and relkind in ('r','p') loop
    execute format('drop trigger if exists agent_chan_ghi on public.%I',b.relname);
  end loop;
end $$;
drop trigger if exists agent_dau_ghi on public.dau_thau;
drop function if exists public.agent_dau_ghi();
drop trigger if exists agent_ghi_dot on public.dau_thau;
drop function if exists public.agent_ghi_dot(),public.agent_chan_ghi(),public.agent_hoan(bigint),public.la_agent(),
  public.agent_goi_loi(jsonb,jsonb),public.agent_goi_dau_sai(text,jsonb),public.agent_bang_moi(),public.agent_gan_chan(regclass);
drop table if exists public.agent_nhat_ky,public.agent_tai_khoan;
notify pgrst,'reload schema';
commit;
