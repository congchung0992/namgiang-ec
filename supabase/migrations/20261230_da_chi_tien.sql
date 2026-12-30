-- Nút "Đã chi tiền" ở Kế toán - Vật tư (anh Chung duyệt 30/12/2026).
-- payouts: các lần đã chi của phiếu thanh toán đã duyệt [{k, d dd/mm/yyyy, amt, n, by, name, at}]; xoá thì giữ dòng, thêm x (lúc xoá), xby.
-- Chỉ ghi qua mr_pay; quyền như ô Ghi tiền về (kế toán tổng hợp của dự án, Admin). Chạy lại được. Chạy TRƯỚC khi đẩy web.
-- Hoàn tác: drop function public.mr_pay(text, text, numeric, date, text, boolean); alter table public.material_requests drop column payouts;
alter table public.material_requests add column if not exists payouts jsonb not null default '[]'::jsonb;

create or replace function public.mr_pay(p_id text, p_key text, p_amt numeric default null, p_date date default null, p_note text default '', p_del boolean default false)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare r public.material_requests; i int;
begin
  select * into r from public.material_requests where id = p_id for update;
  if not found or not coalesce(public.can_claim(r.project_id), false) then raise exception 'khong_quyen'; end if;
  if coalesce(p_key, '') = '' or length(p_key) > 60 then raise exception 'thieu_ma'; end if;
  select o.n - 1 into i from jsonb_array_elements(r.payouts) with ordinality o(v, n) where o.v->>'k' = p_key;
  if p_del then
    if i is null then raise exception 'khong_thay'; end if;
    if r.payouts->i ? 'x' then return r.payouts; end if;
    r.payouts := jsonb_set(r.payouts, array[i::text], (r.payouts->i) || jsonb_build_object('x', now(), 'xby', auth.uid()));
  else
    if i is not null then return r.payouts; end if; -- bấm lại sau khi mất phản hồi: không ghi hai lần
    if r.kind <> 'tt' or r.status <> 'approved' then raise exception 'chua_duyet'; end if;
    if p_amt is null or not (p_amt > 0 and p_amt < 1e13) then raise exception 'sai_so_tien'; end if;
    if p_date is null or p_date < date '2020-01-01' or p_date > (now() at time zone 'Asia/Ho_Chi_Minh')::date then raise exception 'sai_ngay'; end if;
    r.payouts := r.payouts || jsonb_build_array(jsonb_build_object('k', p_key, 'd', to_char(p_date, 'DD/MM/YYYY'), 'amt', round(p_amt), 'n', left(coalesce(p_note, ''), 200), 'by', auth.uid(), 'name', public.my_name(), 'at', now()));
  end if;
  update public.material_requests set payouts = r.payouts, updated_at = now() where id = p_id;
  return r.payouts;
end $$;
revoke all on function public.mr_pay(text, text, numeric, date, text, boolean) from public, anon;
grant execute on function public.mr_pay(text, text, numeric, date, text, boolean) to authenticated;
