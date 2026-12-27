-- Hàm tro-ly hỏi la_agent() trước khi phục vụ; cổng nối bị chặn câu hỏi này nên mọi lần gọi đều 403.
-- Chỉ thêm một đường đọc (GET) trả đúng/sai về chính người gọi. Chạy lại được.
-- Chạy lại file 20261224_tro_ly_cong_noi_chi_doc.sql thì phải chạy lại 20261227_bai_kho.sql rồi file này.
do $$
declare d text := pg_get_functiondef('public.chot_ket_noi()'::regprocedure);
begin
  if position('''/rpc/la_agent''' in d) = 0 then
    if position('''/bai_kho''' in d) = 0 then
      raise exception 'chot_ket_noi khác bản mong đợi, không tự sửa';
    end if;
    execute replace(d, '''/bai_kho''', '''/bai_kho'', ''/rpc/la_agent''');
  end if;
end $$;
