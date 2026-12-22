-- Đấu thầu (anh Chung chốt 22/12/2026): mỗi gói thầu một dòng, data = BOQ mời thầu + giá lập của gói.
-- Giá thầu là số nhạy cảm: quyền đọc như đơn giá gốc, quyền ghi như danh mục giá. Cần chạy 20261222_don_gia_goc.sql trước.
create table if not exists public.dau_thau (
  id text primary key check (length(id) between 1 and 40),
  data jsonb not null default '{}'::jsonb,
  by uuid default auth.uid(),
  at timestamptz not null default now()
);
alter table public.dau_thau enable row level security;
drop policy if exists dau_thau_read on public.dau_thau;
create policy dau_thau_read on public.dau_thau for select to authenticated using ((select public.don_gia_goc_can_read()));
drop policy if exists dau_thau_write on public.dau_thau;
create policy dau_thau_write on public.dau_thau for all to authenticated using ((select public.dm_can_edit())) with check ((select public.dm_can_edit()));
revoke all on public.dau_thau from anon;
grant select, insert, update, delete on public.dau_thau to authenticated;
