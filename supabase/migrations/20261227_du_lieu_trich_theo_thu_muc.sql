-- Dữ liệu trích từ file (kb_facts) theo đúng quyền của file (anh Chung duyệt 27/12/2026). Dòng không gắn file giữ như cũ.
-- exists(...) chạy theo RLS của project_files (files_read = can_folder) của người đang đọc.
alter policy kb_facts_read on public.kb_facts using (
  public.has_role(project_id, array['gd','qs','kt','cht','ktvt','hcns'])
  and (file_id is null or exists (select 1 from public.project_files f where f.id = kb_facts.file_id)));

-- kb_fact_set chạy quyền chủ và trả lại cả dòng: chặn sửa dòng của file mà người gọi không mở được
do $do$
declare d text := pg_get_functiondef('public.kb_fact_set(text,text,text,text,boolean,text)'::regprocedure);
  a text := 'if found and r.status = ''ok''';
begin
  if d ~ 'can_folder' then return; end if;
  if position(a in d) = 0 then raise exception 'khong thay cho chen'; end if;
  execute replace(d, a, 'if r.file_id is not null and exists (select 1 from public.project_files f where f.id = r.file_id and not public.can_folder(f.project_id, f.folder)) then raise exception ''khong_quyen''; end if;
  ' || a);
end $do$;
