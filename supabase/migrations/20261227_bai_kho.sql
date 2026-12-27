-- Kho bài kiến thức xây dựng cho cổng nối trợ lý (công cụ tim_bai, doc_bai của hàm tro-ly).
-- Chỉ người trong tro_ly_nguoi_dung đọc được (web hay cổng nối đều vậy); không ai ghi được trừ máy chủ (service_role).
-- Cần chạy SAU 20261224_tro_ly_cong_noi_chi_doc.sql. Chạy lại được.
-- LƯU Ý: nếu chạy lại file 20261224 đó thì nó viết đè chot_ket_noi và chính sách ketnoi_doc → phải chạy lại file này ngay sau.
-- Hoàn tác (khi anh đồng ý): drop table public.bai_kho; rồi bỏ '/bai_kho' khỏi chot_ket_noi.

begin;
set local lock_timeout = '5s';

create table if not exists public.bai_kho (
  duong_dan text primary key,
  tieu_de text not null,
  noi_dung text not null,
  ma_bam text not null,
  cap_nhat timestamptz not null default now(),
  -- chữ thường bỏ dấu để gõ "dao mong" cũng ra "đào móng"
  tim_tieu_de text generated always as (translate(lower(tieu_de),
    'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ',
    'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd')) stored,
  tim text generated always as (translate(lower(tieu_de || E'\n' || noi_dung),
    'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ',
    'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd')) stored
);
comment on table public.bai_kho is 'Bài kiến thức đã lọc từ kho, đẩy bằng dong_bo.py. Chỉ đọc.';

-- RLS mặc định khoá; chỉ mở đọc cho người trong danh sách cổng nối.
alter table public.bai_kho enable row level security;
revoke all on public.bai_kho from public, anon, authenticated;
grant select on public.bai_kho to authenticated;
grant select, insert, update, delete on public.bai_kho to service_role;
drop policy if exists bai_kho_doc on public.bai_kho;
create policy bai_kho_doc on public.bai_kho for select to authenticated using ((select public.ket_noi_duoc()));

-- Phần chặn ghi của cổng nối, chỉ cho bảng mới (không đụng bảng đang có).
drop policy if exists ketnoi_doc on public.bai_kho;
drop policy if exists ketnoi_them on public.bai_kho;
drop policy if exists ketnoi_sua on public.bai_kho;
drop policy if exists ketnoi_xoa on public.bai_kho;
create policy ketnoi_doc on public.bai_kho as restrictive for select to public
  using ((select not public.la_ket_noi()) or (select public.ket_noi_duoc()));
create policy ketnoi_them on public.bai_kho as restrictive for insert to public with check ((select not public.la_ket_noi()));
create policy ketnoi_sua on public.bai_kho as restrictive for update to public
  using ((select not public.la_ket_noi())) with check ((select not public.la_ket_noi()));
create policy ketnoi_xoa on public.bai_kho as restrictive for delete to public using ((select not public.la_ket_noi()));
drop trigger if exists aaa_chan_ghi_ket_noi on public.bai_kho;
create trigger aaa_chan_ghi_ket_noi before insert or update or delete or truncate on public.bai_kho
  for each statement execute function public.chan_ghi_ket_noi();

-- Chặn ghi của agent đấu thầu (event trigger agent_bang_moi thường đã gắn; gắn lại cho chắc).
do $$
begin
  if to_regprocedure('public.agent_gan_chan(regclass)') is not null then
    perform public.agent_gan_chan('public.bai_kho'::regclass);
  end if;
end $$;

-- Cho cổng nối GET /bai_kho: lấy đúng bản hàm đang chạy, chỉ chèn thêm một đường dẫn.
do $$
declare d text := pg_get_functiondef('public.chot_ket_noi()'::regprocedure);
begin
  if position('''/bai_kho''' in d) = 0 then
    if position('''/kb_docs''' in d) = 0 then
      raise exception 'chot_ket_noi đã khác bản 20261224, không tự sửa được';
    end if;
    execute replace(d, '''/kb_docs''', '''/kb_docs'', ''/bai_kho''');
  end if;
end $$;

notify pgrst, 'reload schema';
commit;

-- Kiểm sau khi chạy (mong: 401/permission denied với anon; 6 chính sách; 2 trigger):
--   select polname from pg_policy where polrelid = 'public.bai_kho'::regclass order by 1;
--   select tgname from pg_trigger where tgrelid = 'public.bai_kho'::regclass and not tgisinternal;
