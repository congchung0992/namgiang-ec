-- Thêm bảng public sau này: chặn ghi của agent tự gắn bằng event trigger agent_bang_moi (có cảnh báo nếu máy chủ không cho);
-- file cổng nối 20261224_tro_ly_cong_noi_chi_doc.sql thì vẫn phải chạy lại.
-- Sau khi chạy file này, chạy lại file cổng nối để chặn token cổng nối trên cả hai bảng mới.
begin;
set local lock_timeout='5s';

create table if not exists public.agent_tai_khoan (
  user_id uuid primary key references auth.users(id) on delete cascade,
  ten text not null default 'Agent đấu thầu',
  tao_luc timestamptz not null default now()
);
create table if not exists public.agent_nhat_ky (
  id bigserial primary key, goi text not null, ai uuid not null, ten text not null,
  luc timestamptz not null default now(), cu jsonb, moi jsonb not null,
  hoan_luc timestamptz, hoan_boi uuid
);
create index if not exists agent_goi_id on public.agent_nhat_ky(goi,id desc);
create index if not exists agent_chua_hoan on public.agent_nhat_ky(luc desc) where hoan_luc is null;
alter table public.agent_tai_khoan enable row level security;
alter table public.agent_nhat_ky enable row level security;
revoke all on public.agent_tai_khoan, public.agent_nhat_ky from public, anon, authenticated;
revoke all on sequence public.agent_nhat_ky_id_seq from public, anon, authenticated;
grant select on public.agent_nhat_ky to authenticated;
drop policy if exists agent_doc on public.agent_nhat_ky;
create policy agent_doc on public.agent_nhat_ky for select to authenticated using ((select public.dm_can_edit()));

create or replace function public.la_agent() returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select from public.agent_tai_khoan where user_id=auth.uid())
$$;

create or replace function public.agent_chan_ghi() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if public.la_agent() then
    -- Chỉ trigger ghi sổ được ghi lồng. Quyền bảng và RLS vẫn chặn ghi trực tiếp.
    if tg_table_name='agent_nhat_ky' and tg_op in ('INSERT','UPDATE') and pg_trigger_depth()=2 then
      return null;
    end if;
    raise exception 'Agent chỉ được lập gói thầu';
  end if;
  return null;
end $$;

create or replace function public.agent_gan_chan(b regclass) returns void
language plpgsql set search_path='' as $$
begin
  execute format('drop trigger if exists agent_chan_ghi on %s',b);
  execute format('create trigger agent_chan_ghi before %s on %s
    for each statement execute function public.agent_chan_ghi()',
    case when b='public.dau_thau'::regclass then 'delete or truncate' else 'insert or update or delete or truncate' end,b);
end $$;
select public.agent_gan_chan(oid::regclass) from pg_catalog.pg_class
  where relnamespace='public'::regnamespace and relkind in ('r','p');

-- Bảng public tạo sau này tự được gắn chặn ghi. Gắn lỗi thì chỉ cảnh báo, không cản việc tạo bảng.
create or replace function public.agent_bang_moi() returns event_trigger
language plpgsql set search_path='' as $$
declare c record;
begin
  for c in select objid from pg_catalog.pg_event_trigger_ddl_commands()
    where object_type='table' and schema_name='public' loop
    begin
      if exists(select from pg_catalog.pg_class where oid=c.objid and relkind in ('r','p')) then
        perform public.agent_gan_chan(c.objid::regclass);
      end if;
    exception when others then
      raise warning 'Chưa gắn chặn ghi của agent cho %: %, phải chạy lại 20261224_agent_nhat_ky.sql',c.objid::regclass,sqlerrm;
    end;
  end loop;
end $$;
do $$
begin
  drop event trigger if exists agent_bang_moi;
  create event trigger agent_bang_moi on ddl_command_end
    when tag in ('CREATE TABLE','CREATE TABLE AS','SELECT INTO') execute function public.agent_bang_moi();
exception when insufficient_privilege then
  raise warning 'Máy chủ không cho tạo event trigger: thêm bảng public sau này phải chạy lại 20261224_agent_nhat_ky.sql';
end $$;

drop policy if exists agent_them on storage.objects;
drop policy if exists agent_sua on storage.objects;
drop policy if exists agent_xoa on storage.objects;
create policy agent_them on storage.objects as restrictive for insert with check ((select not public.la_agent()));
create policy agent_sua on storage.objects as restrictive for update using ((select not public.la_agent())) with check ((select not public.la_agent()));
create policy agent_xoa on storage.objects as restrictive for delete using ((select not public.la_agent()));

-- Người ghi: ép theo phiên đăng nhập khi là agent.
create or replace function public.agent_dau_ghi() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if public.la_agent() then
    new.by:=auth.uid();
    new.at:=clock_timestamp();
  end if;
  return new;
end $$;
revoke execute on function public.agent_dau_ghi() from public,anon,authenticated,service_role;
drop trigger if exists agent_dau_ghi on public.dau_thau;
create trigger agent_dau_ghi before insert or update on public.dau_thau
  for each row execute function public.agent_dau_ghi();

-- Luật gói do agent ghi. Trả câu báo lỗi, null là đạt. Phải trùng hoặc chặt hơn dtHopLe trong index.html:
-- sửa một bên thì sửa cả hai rồi chạy lại _thu_tam/so_luat.mjs (so ngẫu nhiên hai bên).
create or replace function public.agent_goi_loi(moi jsonb, cu jsonb) returns text
language plpgsql immutable set search_path='' as $$
declare
  -- Ký tự mở được thẻ, thoát được thuộc tính hoặc chuỗi mã; riêng & chỉ chặn khi thành mã ký tự HTML ("M&E" vẫn được).
  xau constant text:='[<>"''`\\\x01-\x08\x0b\x0c\x0e-\x1f]|&(#|[a-z][a-z0-9]*;|lt|gt|quot|amp)';
  cam constant text[]:=array['constructor','toString','toLocaleString','valueOf','hasOwnProperty','isPrototypeOf',
    'propertyIsEnumerable','__proto__','__defineGetter__','__defineSetter__','__lookupGetter__','__lookupSetter__'];
  x text;
begin
  if jsonb_typeof(moi) is distinct from 'object'
     or jsonb_typeof(moi->'id') is distinct from 'string'
     or jsonb_typeof(moi->'heso') is distinct from 'number'
     or jsonb_typeof(moi->'st') is distinct from 'string'
     or jsonb_typeof(moi->'hms') is distinct from 'array'
     or jsonb_typeof(moi->'gia') is distinct from 'object'
     or coalesce(moi->'lib','false')<>'false'
     or coalesce(jsonb_typeof(moi->'dg'),'null') not in ('object','null')
     or jsonb_typeof(moi->'dg')='object' and (jsonb_typeof(moi#>'{dg,pt}') is distinct from 'object'
                                           or jsonb_typeof(moi#>'{dg,tn}') is distinct from 'object') then
    return 'Sai cấu trúc gói thầu';
  end if;
  if exists(select from jsonb_array_elements(moi->'hms') h
            where jsonb_typeof(h) is distinct from 'object' or jsonb_typeof(h->'lines') is distinct from 'array')
     or exists(select from jsonb_each(moi->'gia') where jsonb_typeof(value)<>'object') then
    return 'Sai hạng mục hoặc đơn giá';
  end if;
  if jsonb_typeof(moi->'dg')='object' and (
     exists(select from jsonb_each(moi#>'{dg,tn}') where jsonb_typeof(value)<>'object')
     or exists(select from jsonb_each(moi#>'{dg,pt}')
               where jsonb_typeof(value)<>'object' or jsonb_typeof(value->'l') is distinct from 'array')) then
    return 'Sai hạng mục hoặc đơn giá';
  end if;
  if exists(select from jsonb_array_elements(moi->'hms') h, jsonb_array_elements(h->'lines') l
            where jsonb_typeof(l) is distinct from 'object') then
    return 'Sai dòng công việc hoặc tài nguyên';
  end if;
  -- Trường chữ chỉ nhận chuỗi hoặc null, trường số chỉ nhận số hoặc null.
  select v.noi||'.'||v.key into x from (
    select 'gói' noi,key,value,key=any(array['code','name','han','cdt','loc','file','pid','qcode','date','created']) chu,false so
      from jsonb_each(moi)
    union all
    select 'hạng mục',e.key,e.value,e.key=any(array['code','name']),e.key='total'
      from jsonb_array_elements(moi->'hms') h, jsonb_each(h) e
    union all
    select 'dòng',e.key,e.value,e.key=any(array['code','name','spec','unit','g1','g2']),e.key='qty'
      from jsonb_array_elements(moi->'hms') h, jsonb_array_elements(h->'lines') l, jsonb_each(l) e
    union all
    select 'giá',e.key,e.value,e.key='c',e.key=any(array['h','q','g','nc','vl','tv','tn'])
      from jsonb_each(moi->'gia') g, jsonb_each(g.value) e
  ) v where v.chu and jsonb_typeof(v.value) not in ('string','null')
         or v.so and jsonb_typeof(v.value) not in ('number','null') limit 1;
  if x is null and jsonb_typeof(moi->'dg')='object' then
    if exists(select from jsonb_each(moi#>'{dg,pt}') p, jsonb_array_elements(p.value->'l') t
              where jsonb_typeof(t) is distinct from 'object' or jsonb_typeof(t->'ma') is distinct from 'string') then
      return 'Sai dòng công việc hoặc tài nguyên';
    end if;
    select v.noi||'.'||v.key into x from (
      select 'đơn giá gốc' noi,key,value,key=any(array['nguon','at']) chu,false so from jsonb_each(moi->'dg')
      union all
      select 'tài nguyên',e.key,e.value,e.key=any(array['t','u','loai','ai','ngay']),e.key='g'
        from jsonb_each(moi#>'{dg,tn}') t, jsonb_each(t.value) e
      union all
      select 'phân tích',e.key,e.value,e.key=any(array['t','u']),false
        from jsonb_each(moi#>'{dg,pt}') p, jsonb_each(p.value) e
      union all
      select 'định mức',e.key,e.value,false,e.key='dm'
        from jsonb_each(moi#>'{dg,pt}') p, jsonb_array_elements(p.value->'l') t, jsonb_each(t) e
    ) v where v.chu and jsonb_typeof(v.value) not in ('string','null')
           or v.so and jsonb_typeof(v.value) not in ('number','null') limit 1;
  end if;
  if x is not null then return 'Sai dòng công việc hoặc tài nguyên: sai kiểu ở '||x; end if;
  if exists(select from jsonb_array_elements(moi->'hms') h, jsonb_array_elements(h->'lines') l
            where jsonb_typeof(l->'code') is distinct from 'string') then
    return 'Sai dòng công việc hoặc tài nguyên: dòng thiếu mã';
  end if;
  -- Số quá lớn thành vô cực khi web đọc.
  if exists(select from jsonb_path_query(moi,'strict $.** ? (@.type()=="number")') n where abs((n#>>'{}')::numeric)>1e15) then
    return 'Số quá lớn trong gói thầu';
  end if;
  -- Mã hoặc khoá trùng tên có sẵn của JavaScript làm web đọc nhầm.
  select k into x from (
    select jsonb_object_keys(o) k from jsonb_path_query(moi,'strict $.** ? (@.type()=="object")') o
    union all select moi->>'id'
    union all select l->>'code' from jsonb_array_elements(moi->'hms') h, jsonb_array_elements(h->'lines') l
    union all select value->>'c' from jsonb_each(moi->'gia')
    union all select v#>>'{}' from jsonb_path_query(moi,'lax $.dg.pt.*.l[*].ma') v
  ) t where k=any(cam) limit 1;
  if x is not null then return 'Mã không dùng được: '||x; end if;
  -- Ký tự nguy hiểm ở mọi chuỗi và mọi khoá, trừ chuỗi / khoá người dùng đã có sẵn trong bản cũ.
  select s into x from (
    (select v#>>'{}' s from jsonb_path_query(moi,'strict $.** ? (@.type()=="string")') v
     union select jsonb_object_keys(o) from jsonb_path_query(moi,'strict $.** ? (@.type()=="object")') o)
    except
    (select v#>>'{}' from jsonb_path_query(cu,'strict $.** ? (@.type()=="string")') v
     union select jsonb_object_keys(o) from jsonb_path_query(cu,'strict $.** ? (@.type()=="object")') o)
  ) t where s ~* xau limit 1;
  if x is not null then
    return 'Chuỗi có ký tự không dùng được (thay < > bằng ≤ ≥ hoặc chữ, " bằng ”, '' bằng ’): '||left(x,80);
  end if;
  return null;
end $$;

-- Kiểm mã, hệ số và trạng thái. Web cũ được chuẩn hoá riêng trước khi kiểm.
create or replace function public.agent_goi_dau_sai(ma text, g jsonb) returns boolean
language sql immutable set search_path='' as $$
  select g->>'id' is distinct from ma
    or jsonb_typeof(g->'id') is distinct from 'string'
    or ma !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,39}$' and ma<>'__dg'
    or coalesce(jsonb_typeof(g->'heso'),'null') not in ('number','null')
    or coalesce(g->>'st','') not in ('lap','nop','trung','truot')
$$;

-- Kiểm bản thực lưu sau các trigger BEFORE. Lỗi sẽ huỷ cả câu lệnh.
create or replace function public.agent_ghi_dot() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  u uuid:=auth.uid();
  d public.agent_nhat_ky%rowtype;
  t timestamptz:=clock_timestamp();
  loi text;
  kiem jsonb;
begin
  if not public.la_agent() then
    -- Web cũ có thể thiếu st, lưu hệ số dạng chuỗi hoặc ghi thư viện __dg.
    -- Vẫn chặn mã không khớp và trạng thái lạ. Không sửa JSON của người dùng.
    kiem:='{"st":"lap"}'::jsonb || new.data;
    if jsonb_typeof(kiem->'heso')='string'
       and btrim(kiem->>'heso') ~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$' then
      kiem:=kiem-'heso';
    end if;
    if public.agent_goi_dau_sai(new.id,kiem)
       and (tg_op='INSERT' or not public.agent_goi_dau_sai(old.id,old.data)
            and not exists(select from public.agent_nhat_ky where goi=new.id and cu=new.data)) then
      raise exception 'Sai mã, hệ số hoặc trạng thái gói thầu';
    end if;
    return null;
  end if;
  if public.agent_goi_dau_sai(new.id,new.data) then
    raise exception 'Sai mã, hệ số hoặc trạng thái gói thầu';
  end if;
  loi:=public.agent_goi_loi(new.data,case when tg_op='UPDATE' then old.data end);
  if loi is not null then raise exception '%',loi; end if;
  if new.id='__dg' or new.data->>'id'='__dg' or new.data->>'st' is distinct from 'lap'
     or (tg_op='UPDATE' and (old.id<>new.id or old.data->>'st' is distinct from 'lap')) then
    raise exception 'Agent chỉ được sửa gói đang lập';
  end if;
  if tg_op='UPDATE' then
    if old.data=new.data then return null; end if;
    -- EXCEPT ALL giữ cả số lần xuất hiện nếu BOQ có mã trùng.
    if exists (
      select l->>'code' from jsonb_array_elements(old.data->'hms') h, jsonb_array_elements(h->'lines') l
      except all
      select l->>'code' from jsonb_array_elements(new.data->'hms') h, jsonb_array_elements(h->'lines') l
    ) then raise exception 'Agent không được làm mất dòng BOQ'; end if;
    select * into d from public.agent_nhat_ky where goi=new.id order by id desc limit 1 for update;
    if d.ai=u and d.hoan_luc is null and d.luc>t-interval '30 minutes' and d.moi=old.data then
      update public.agent_nhat_ky set moi=new.data,luc=t where id=d.id;
      return null;
    end if;
  end if;
  insert into public.agent_nhat_ky(goi,ai,ten,luc,cu,moi)
    select new.id,u,a.ten,t,old.data,new.data from public.agent_tai_khoan a where a.user_id=u;
  return null;
end $$;
drop trigger if exists agent_ghi_dot on public.dau_thau;
create trigger agent_ghi_dot after insert or update on public.dau_thau
  for each row execute function public.agent_ghi_dot();

create or replace function public.agent_hoan(p_id bigint) returns void
language plpgsql security definer set search_path='' as $$
declare d public.agent_nhat_ky%rowtype; g jsonb;
begin
  if public.dm_can_edit() is not true or public.la_agent() or auth.uid() is null then
    raise exception 'Không có quyền hoàn lại đợt này';
  end if;
  -- Cùng thứ tự khoá với trigger ghi sổ để tránh khoá chéo.
  select data into g from public.dau_thau where id=(select goi from public.agent_nhat_ky where id=p_id) for update;
  select * into d from public.agent_nhat_ky where id=p_id for update;
  if not found then raise exception 'Không tìm thấy đợt này'; end if;
  if d.hoan_luc is not null then raise exception 'Đợt này đã hoàn lại'; end if;
  if g is distinct from d.moi then raise exception 'Gói đã được sửa sau đợt này'; end if;
  if d.cu is null then
    delete from public.dau_thau where id=d.goi;
  else
    update public.dau_thau set data=d.cu,by=auth.uid(),at=now() where id=d.goi;
  end if;
  update public.agent_nhat_ky set hoan_luc=now(),hoan_boi=auth.uid() where id=p_id;
end $$;

revoke execute on function public.agent_chan_ghi(),public.agent_gan_chan(regclass),public.agent_bang_moi(),public.agent_ghi_dot(),public.agent_goi_loi(jsonb,jsonb),public.agent_goi_dau_sai(text,jsonb),public.agent_hoan(bigint),public.la_agent()
  from public,anon,authenticated,service_role;
grant execute on function public.la_agent() to public,anon,authenticated,service_role;
grant execute on function public.agent_hoan(bigint) to authenticated;
notify pgrst,'reload schema';
commit;
