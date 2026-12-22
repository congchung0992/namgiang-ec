-- Đơn giá gốc theo mã công việc (anh Chung chọn phương án A ngày 22/12/2026): dùng cho màn Lời lãi theo hạng mục và Đơn giá gốc.
-- don_gia_goc: một dòng = một mã công việc, dùng chung mọi dự án. project_gia_goc: dòng BOQ của dự án gắn mã nào, hệ số, giá riêng, nguồn.
-- Giá là số nhạy cảm: chỉ người xem được giá vốn mới đọc được, quyền như bảng project_cost.
create table if not exists public.don_gia_goc (
  cv text primary key check (length(cv) between 1 and 120),
  data jsonb not null default '{}'::jsonb,
  by uuid default auth.uid(),
  at timestamptz not null default now()
);
create table if not exists public.project_gia_goc (
  project_id text primary key references public.projects(id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  by uuid default auth.uid(),
  at timestamptz not null default now()
);
alter table public.don_gia_goc enable row level security;
alter table public.project_gia_goc enable row level security;

create or replace function public.gia_goc_can_read(pid text) returns boolean language sql stable security definer set search_path = '' as $$
  select public.has_role(pid, array['gd','qs','kt']) or public.perm_can(pid, array['p:boq','p:goi','p:kh','p:bg','p:rev','p:nt','p:cl','p:dc','p:cost','p:tt'], 1)
$$;
create or replace function public.don_gia_goc_can_read() returns boolean language sql stable security definer set search_path = '' as $$
  select public.is_board() or exists(select 1 from public.projects p where public.gia_goc_can_read(p.id))
$$;

drop policy if exists don_gia_goc_read on public.don_gia_goc;
create policy don_gia_goc_read on public.don_gia_goc for select to authenticated using ((select public.don_gia_goc_can_read()));
drop policy if exists don_gia_goc_write on public.don_gia_goc;
create policy don_gia_goc_write on public.don_gia_goc for all to authenticated using ((select public.dm_can_edit())) with check ((select public.dm_can_edit()));
drop policy if exists project_gia_goc_read on public.project_gia_goc;
create policy project_gia_goc_read on public.project_gia_goc for select to authenticated using (public.gia_goc_can_read(project_id));
drop policy if exists project_gia_goc_write on public.project_gia_goc;
create policy project_gia_goc_write on public.project_gia_goc for all to authenticated
  using (public.has_role(project_id, array['gd','qs']) or public.perm_can(project_id, array['p:boq'], 2))
  with check (public.has_role(project_id, array['gd','qs']) or public.perm_can(project_id, array['p:boq'], 2));

revoke all on public.don_gia_goc, public.project_gia_goc from anon;
grant select, insert, update, delete on public.don_gia_goc, public.project_gia_goc to authenticated;
revoke all on function public.gia_goc_can_read(text), public.don_gia_goc_can_read() from public, anon;
grant execute on function public.gia_goc_can_read(text), public.don_gia_goc_can_read() to authenticated;
