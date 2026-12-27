-- Quyền mở thư mục hồ sơ theo vai (anh Chung duyệt 27/12/2026). Ban giám đốc luôn mở được (has_role).
-- 01.2 (giá gốc): GĐ dự án, QS, kế toán. Hợp đồng, phát sinh, thanh toán, NCC-TP: thêm KT vật tư, chỉ huy trưởng; bỏ HCNS.
-- Mã cũ '01'..'08' theo đúng thư mục mới tương ứng (OLDF trong index.html).
create or replace function public.folder_roles(folder text) returns text[] language sql immutable set search_path = '' as $$
  select case
    when folder in ('01','01.2') then array['gd','qs','kt']
    when folder in ('01.3','01.4','02','04.2','04.3','05','05.1','05.2','05.3','06','07') then array['gd','qs','kt','ktvt','cht']
    when folder in ('01.1','02.1','02.2','02.3','03','03.1','03.2','03.3','04','04.1','05.4','06.1','06.2','06.3','08') then array['gd','qs','kt','cht','ktvt','hcns']
    else array[]::text[] end
$$;
