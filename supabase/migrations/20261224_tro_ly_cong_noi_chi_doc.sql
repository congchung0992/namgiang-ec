-- Cổng nối Trợ lý Nam Giang (Claude Code) – CHỈ ĐỌC.
-- Token do Supabase OAuth server cấp có claim "client_id"; phiên đăng nhập web thường KHÔNG có.
-- Mọi chốt dưới đây chỉ chạm vào token có client_id, web thường giữ nguyên.
--   Lớp 1: hàm chạy trước mỗi yêu cầu REST: chỉ GET/HEAD, chỉ bảng trong danh sách, không gọi hàm.
--   Lớp 2: chính sách RESTRICTIVE: bảng ngoài danh sách, kho tệp và Realtime đều đóng.
--   Lớp 3: trigger báo lỗi khi ghi, chặn cả hàm SECURITY DEFINER (mr_act, mr_save…) vốn bỏ qua chính sách.
-- Thứ tự: chạy file này và thử bằng claim giả TRƯỚC, rồi mới bật OAuth server.
-- Thêm bảng mới sau này: CHẠY LẠI file này (chạy lại được). Kiểm bảng còn sót (phải ra 0 dòng):
--   select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r','p')
--     and not exists (select 1 from pg_policy p where p.polrelid = c.oid and p.polname = 'ketnoi_doc');
-- Hoàn tác: supabase/hoan-tac/20261224_tro_ly_cong_noi_chi_doc.sql

begin;
set local lock_timeout = '5s';

create table if not exists public.tro_ly_nguoi_dung (
  user_id uuid primary key references auth.users(id) on delete cascade,
  tao_luc timestamptz not null default now()
);
comment on table public.tro_ly_nguoi_dung is
  'Người được dùng cổng nối trợ lý. Không có chính sách: chỉ quản trị máy chủ thêm hoặc bớt.';
alter table public.tro_ly_nguoi_dung enable row level security;
revoke all on public.tro_ly_nguoi_dung from anon, authenticated;

create or replace function public.la_ket_noi() returns boolean
language sql stable set search_path = '' as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ? 'client_id', false)
$$;

create or replace function public.ket_noi_duoc() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.tro_ly_nguoi_dung t
    where t.user_id::text = nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
$$;

create or replace function public.chot_ket_noi() returns void
language plpgsql stable set search_path = '' as $$
begin
  if not public.la_ket_noi() then return; end if;
  if coalesce(current_setting('request.method', true), '') not in ('GET', 'HEAD') then
    raise sqlstate 'PT403' using message = 'Cổng nối trợ lý chỉ được đọc';
  end if;
  if coalesce(current_setting('request.path', true), '') not in (
    '/projects', '/dau_thau', '/don_gia_goc', '/project_gia_goc',
    '/material_requests', '/project_schedule', '/project_files', '/kb_docs') then
    raise sqlstate 'PT403' using message = 'Cổng nối trợ lý không được mở phần này';
  end if;
  if not public.ket_noi_duoc() then
    raise sqlstate 'PT403' using message = 'Tài khoản chưa được mở cổng nối trợ lý';
  end if;
end $$;

create or replace function public.chan_ghi_ket_noi() returns trigger
language plpgsql set search_path = '' as $$
begin
  if public.la_ket_noi() then
    raise sqlstate 'PT403' using message = 'Cổng nối trợ lý chỉ được đọc';
  end if;
  return null;
end $$;

-- 20261117_tang_bao_mat thu quyền chạy hàm; thiếu dòng này thì MỌI yêu cầu của web đều hỏng.
grant execute on function public.la_ket_noi(), public.ket_noi_duoc(), public.chot_ket_noi() to public, anon, authenticated, service_role;

do $$
declare
  b record;
  doc constant text[] := array['projects','dau_thau','don_gia_goc','project_gia_goc',
    'material_requests','project_schedule','project_files','kb_docs'];
  web constant text := '(select not public.la_ket_noi())';
  thieu text;
begin
  select string_agg(t, ', ') into thieu from unnest(doc) t where to_regclass('public.' || t) is null;
  if thieu is not null then raise exception 'Thiếu bảng: %', thieu; end if;

  for b in select c.relname as t from pg_catalog.pg_class c
           where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') loop
    execute format('drop policy if exists ketnoi_doc on public.%I', b.t);
    execute format('drop policy if exists ketnoi_them on public.%I', b.t);
    execute format('drop policy if exists ketnoi_sua on public.%I', b.t);
    execute format('drop policy if exists ketnoi_xoa on public.%I', b.t);
    execute format('create policy ketnoi_doc on public.%I as restrictive for select to public using (%s)', b.t,
      case when b.t = any(doc) then web || ' or (select public.ket_noi_duoc())' else web end);
    execute format('create policy ketnoi_them on public.%I as restrictive for insert to public with check (%s)', b.t, web);
    execute format('create policy ketnoi_sua on public.%I as restrictive for update to public using (%s) with check (%s)', b.t, web, web);
    execute format('create policy ketnoi_xoa on public.%I as restrictive for delete to public using (%s)', b.t, web);
    execute format('drop trigger if exists aaa_chan_ghi_ket_noi on public.%I', b.t);
    execute format('create trigger aaa_chan_ghi_ket_noi before insert or update or delete or truncate on public.%I
      for each statement execute function public.chan_ghi_ket_noi()', b.t);
  end loop;
end $$;

drop policy if exists ketnoi_kho_tep on storage.objects;
create policy ketnoi_kho_tep on storage.objects as restrictive for all to public
  using ((select not public.la_ket_noi())) with check ((select not public.la_ket_noi()));

alter role authenticator set pgrst.db_pre_request = 'public.chot_ket_noi';
notify pgrst, 'reload config';
commit;
