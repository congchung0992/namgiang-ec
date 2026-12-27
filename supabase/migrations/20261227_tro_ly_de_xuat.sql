-- Áp dụng sau 20261224_tro_ly_cong_noi_chi_doc. Chưa chạy trên Postgres.
begin;
create function public.de_xuat_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select not public.la_ket_noi() and exists (
    select 1 from public.profiles where id = auth.uid() and role = 'admin')
$$;
revoke all on function public.de_xuat_admin() from public, anon;
grant execute on function public.de_xuat_admin() to authenticated;

create table public.tro_ly_de_xuat (
  id uuid primary key default gen_random_uuid(),
  nguoi_gui uuid not null default auth.uid(),
  tao_luc timestamptz not null default now(),
  loai text not null check (loai in ('skill','bai')),
  muc text not null check (length(btrim(muc)) between 1 and 200 and length(muc)<=200),
  cu text not null check (length(cu)<=12000 and cu ~ '[^[:space:]]'),
  moi text not null check (length(moi)<=12000 and moi ~ '[^[:space:]]' and moi<>cu),
  trang_thai text not null default 'cho' check (trang_thai in ('cho','duyet','bac')),
  nguoi_duyet uuid,
  duyet_luc timestamptz,
  check ((trang_thai='cho' and nguoi_duyet is null and duyet_luc is null)
      or (trang_thai<>'cho' and nguoi_duyet is not null and duyet_luc is not null))
);
create index on public.tro_ly_de_xuat (nguoi_gui, tao_luc desc);
create index on public.tro_ly_de_xuat (trang_thai, duyet_luc, id);
alter table public.tro_ly_de_xuat enable row level security;
revoke all on public.tro_ly_de_xuat from public, anon, authenticated, service_role;
grant select on public.tro_ly_de_xuat to authenticated, service_role;
grant insert (loai,muc,cu,moi), update (trang_thai) on public.tro_ly_de_xuat to authenticated;
create policy ketnoi_doc on public.tro_ly_de_xuat as restrictive for all
  using (not public.la_ket_noi()) with check (not public.la_ket_noi());
create trigger aaa_chan_ghi_ket_noi before insert or update or delete or truncate
  on public.tro_ly_de_xuat for each statement execute function public.chan_ghi_ket_noi();
create policy doc on public.tro_ly_de_xuat for select to authenticated
  using (nguoi_gui = (select auth.uid()) or (select public.de_xuat_admin()));
create policy gui on public.tro_ly_de_xuat for insert to authenticated
  with check ((select public.ket_noi_duoc()) and nguoi_gui = auth.uid() and trang_thai='cho');
create policy duyet on public.tro_ly_de_xuat for update to authenticated
  using (trang_thai='cho' and (select public.de_xuat_admin()))
  with check (trang_thai in ('duyet','bac') and nguoi_duyet=auth.uid() and public.de_xuat_admin());

create function public.ghi_nguoi_duyet_de_xuat() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.nguoi_duyet := auth.uid();
  new.duyet_luc := now();
  return new;
end $$;
revoke all on function public.ghi_nguoi_duyet_de_xuat() from public, anon, authenticated;
create trigger ghi_duyet before update on public.tro_ly_de_xuat
  for each row execute function public.ghi_nguoi_duyet_de_xuat();
commit;
