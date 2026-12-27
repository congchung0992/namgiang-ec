-- Phiếu mất người lập (tài khoản đã xoá) thì chỉ Ban giám đốc sửa / huỷ / xoá (rà V1313 lỗi N1, đã chạy 27/12/2026).
do $$ declare sig text; d text; begin
  foreach sig in array array['public.mr_save(text,text,text,text,text,date,jsonb,jsonb,boolean,text)','public.mr_cancel(text,boolean)'] loop
    d := pg_get_functiondef(sig::regprocedure);
    if position('r.created_by = auth.uid() or public.is_board()' in d) = 0 then raise exception 'khong thay %', sig; end if;
    execute replace(d, 'r.created_by = auth.uid() or public.is_board()', 'r.created_by is not distinct from auth.uid() or public.is_board()');
  end loop;
end $$;
