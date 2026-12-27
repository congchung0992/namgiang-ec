-- Nam Giang, sau 20261224_tro_ly_cong_noi_chi_doc.sql.
begin;
set local lock_timeout = '5s';
create table public.vp_agent (
  agent text primary key check (agent in ('tro-ly-nam-giang','dau-thau','bptc')),
  bat boolean not null default true
);
insert into public.vp_agent(agent) values ('tro-ly-nam-giang'),('dau-thau'),('bptc');

create table public.vp_viec (
  id uuid primary key default gen_random_uuid(),
  agent text not null references public.vp_agent(agent),
  goi text check (length(goi) between 1 and 40),
  noi_dung text not null check (length(noi_dung) between 1 and 2000 and noi_dung ~ '[^[:space:]]'),
  nguoi_giao uuid not null default auth.uid(),
  luc_giao timestamptz not null default now(),
  trang_thai text not null default 'Chờ máy' check (trang_thai in ('Chờ máy','Đang làm','Xong')),
  ket_qua text,
  check (agent='tro-ly-nam-giang' or goi is not null)
);
create index vp_cua_toi on public.vp_viec(nguoi_giao,luc_giao desc);
create index vp_hang_cho on public.vp_viec(agent,luc_giao) where trang_thai='Chờ máy';
alter table public.vp_agent enable row level security;
alter table public.vp_viec enable row level security;
revoke all on public.vp_agent,public.vp_viec from public,anon,authenticated;
grant select on public.vp_agent,public.vp_viec to authenticated;
grant update(bat) on public.vp_agent to authenticated;
grant insert(agent,goi,noi_dung) on public.vp_viec to authenticated;
grant select on public.vp_agent,public.vp_viec to service_role;
grant update(trang_thai,ket_qua) on public.vp_viec to service_role;

create policy vp_xem on public.vp_agent for select to authenticated
  using (not public.la_ket_noi() and not public.la_agent()
    and exists (select from public.profiles where id=auth.uid()));
create policy vp_quan_tri on public.vp_agent for update to authenticated
  using (not public.la_ket_noi() and not public.la_agent()
    and exists (select from public.profiles where id=auth.uid() and role='admin'));
create policy vp_ca_nhan on public.vp_viec for select to authenticated
  using (nguoi_giao=auth.uid() and exists (select from public.vp_agent a where a.agent=vp_viec.agent)
    and (goi is null or exists (select from public.dau_thau d where d.id=vp_viec.goi)));
create policy vp_giao on public.vp_viec for insert to authenticated
  with check (nguoi_giao=auth.uid() and trang_thai='Chờ máy' and ket_qua is null
    and exists (select from public.vp_agent a where a.agent=vp_viec.agent and a.bat)
    and (goi is null or exists (select from public.dau_thau d where d.id=vp_viec.goi)));

-- Giữ khoá chia sẻ đến khi ghi xong để tránh giao đồng thời với thao tác tắt.
create function public.vp_kiem_bat() returns trigger language plpgsql security definer
set search_path='' as $$
begin
  perform 1 from public.vp_agent where agent=new.agent and bat for share;
  if not found then raise exception 'Agent đã tắt'; end if;
  return new;
end $$;
revoke all on function public.vp_kiem_bat() from public,anon,authenticated;
create trigger vp_kiem_bat before insert on public.vp_viec
  for each row execute function public.vp_kiem_bat();
commit;
