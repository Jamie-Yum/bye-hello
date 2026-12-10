-- 바이,헬로. 홈페이지 DB (Supabase SQL Editor에서 실행, 다시 실행해도 됨)
-- 실행 전: 아래 '여기에_비밀번호'를 관리자 비밀번호로 바꾸세요. 바꾼 파일은 저장소에 올리지 마세요.
-- 테이블은 bh_ 접두어. 브라우저(anon)는 테이블에 직접 접근하지 못하고 아래 함수로만 읽고 씁니다.

select set_config('bh.pw', '여기에_비밀번호', false);

create extension if not exists pgcrypto with schema extensions;

create table if not exists bh_admin (id int primary key default 1 check (id = 1), pw_hash text not null);
insert into bh_admin (id, pw_hash) values (1, extensions.crypt(current_setting('bh.pw'), extensions.gen_salt('bf')))
on conflict (id) do nothing;

create table if not exists bh_events (
  id uuid primary key default gen_random_uuid(),
  no int,                          -- 회차 (밋업 등 번호 없으면 비움)
  title text not null,
  kind text default '',            -- 연말회고 / 신년계획 / 분기회고 / 밋업 …
  starts_on date,
  time_text text default '',       -- 13:00~17:00
  place text default '',
  place_url text default '',
  capacity int default 10,
  fee int default 0,
  deadline date,
  status text not null default 'soon' check (status in ('hidden','soon','open','closed','done')),
  summary text default '',
  program jsonb default '[]'::jsonb,   -- ["돌아보기", "12개월의 시간들", …]
  provides text default '',
  refund text default '',
  notice text default '',              -- 신청 완료 화면에 보여줄 안내 (입금 방법 등)
  photos jsonb default '[]'::jsonb,    -- 대화 사진 주소 목록
  workbooks jsonb default '[]'::jsonb, -- 워크북 이미지 주소 목록
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table if not exists bh_applications (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references bh_events(id) on delete cascade,
  name text not null,
  phone text not null,
  expect text default '',
  status text not null default '신청' check (status in ('신청','입금확인','참석','취소')),
  memo text default '',
  created_at timestamptz default now()
);

alter table bh_events add column if not exists workbooks jsonb default '[]'::jsonb;
alter table bh_events add column if not exists subtitle text default '';
alter table bh_events add column if not exists records jsonb default '[]'::jsonb;

alter table bh_admin enable row level security;
alter table bh_events enable row level security;
alter table bh_applications enable row level security;
revoke all on bh_admin, bh_events, bh_applications from anon, authenticated;

-- ── 인증 ──
create or replace function bh_auth(pw text) returns boolean
language sql security definer set search_path = public, extensions as $$
  select exists (select 1 from bh_admin where pw_hash = extensions.crypt(pw, pw_hash));
$$;

create or replace function bh_set_pw(pw text, new_pw text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not bh_auth(pw) then raise exception 'unauthorized'; end if;
  if length(coalesce(new_pw,'')) < 6 then raise exception '비밀번호는 6자 이상'; end if;
  update bh_admin set pw_hash = extensions.crypt(new_pw, extensions.gen_salt('bf')) where id = 1;
end $$;

-- ── 공개 ──
create or replace function bh_public_events() returns jsonb
language sql security definer set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(e) - 'notice' - 'created_at' - 'updated_at'
    || jsonb_build_object('taken', (select count(*) from bh_applications a where a.event_id = e.id and a.status <> '취소'))
    order by e.starts_on desc nulls first, e.no desc nulls last), '[]'::jsonb)
  from bh_events e where e.status <> 'hidden';
$$;

create or replace function bh_apply(eid uuid, name text, phone text, expect text default '', hp text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e bh_events; n int; p text := regexp_replace(coalesce(phone,''), '[^0-9]', '', 'g');
begin
  if hp is not null and hp <> '' then return jsonb_build_object('ok', true, 'notice', ''); end if;  -- 스팸 봇
  if length(trim(coalesce(name,''))) < 1 or length(p) < 10 then raise exception '이름과 연락처를 확인해 주세요'; end if;
  select * into e from bh_events where id = eid;
  if e.id is null or e.status <> 'open' or (e.deadline is not null and e.deadline < (now() at time zone 'Asia/Seoul')::date) then
    raise exception '모집이 마감되었습니다'; end if;
  if exists (select 1 from bh_applications a where a.event_id = eid and regexp_replace(a.phone,'[^0-9]','','g') = p and a.status <> '취소') then
    raise exception '이미 신청하셨습니다'; end if;
  select count(*) into n from bh_applications a where a.event_id = eid and a.status <> '취소';
  if e.capacity is not null and n >= e.capacity then raise exception '정원이 찼습니다'; end if;
  insert into bh_applications (event_id, name, phone, expect)
    values (eid, left(trim(name), 40), left(p, 20), left(coalesce(expect,''), 1000));
  return jsonb_build_object('ok', true, 'notice', e.notice);
end $$;

-- ── 관리자 ──
create or replace function bh_admin_events(pw text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not bh_auth(pw) then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(to_jsonb(e)
    || jsonb_build_object('taken', (select count(*) from bh_applications a where a.event_id = e.id and a.status <> '취소'))
    order by e.starts_on desc nulls first, e.no desc nulls last) from bh_events e), '[]'::jsonb);
end $$;

create or replace function bh_event_save(pw text, d jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid := nullif(d->>'id','')::uuid;
begin
  if not bh_auth(pw) then raise exception 'unauthorized'; end if;
  if rid is null then insert into bh_events (title) values (coalesce(d->>'title','새 모임')) returning id into rid; end if;
  update bh_events set
    no = nullif(d->>'no','')::int, title = coalesce(d->>'title', title), kind = coalesce(d->>'kind',''),
    starts_on = nullif(d->>'starts_on','')::date, time_text = coalesce(d->>'time_text',''),
    place = coalesce(d->>'place',''), place_url = coalesce(d->>'place_url',''),
    capacity = nullif(d->>'capacity','')::int, fee = coalesce(nullif(d->>'fee','')::int, 0),
    deadline = nullif(d->>'deadline','')::date, status = coalesce(d->>'status','soon'),
    summary = coalesce(d->>'summary',''), program = coalesce(d->'program','[]'::jsonb),
    provides = coalesce(d->>'provides',''), refund = coalesce(d->>'refund',''), notice = coalesce(d->>'notice',''),
    photos = coalesce(d->'photos','[]'::jsonb), workbooks = coalesce(d->'workbooks','[]'::jsonb),
    subtitle = coalesce(d->>'subtitle',''), records = coalesce(d->'records','[]'::jsonb), updated_at = now()
  where id = rid;
  return rid;
end $$;

create or replace function bh_event_delete(pw text, rid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not bh_auth(pw) then raise exception 'unauthorized'; end if;
  delete from bh_events where id = rid;
end $$;

create or replace function bh_app_list(pw text, eid uuid) returns setof bh_applications
language plpgsql security definer set search_path = public as $$
begin
  if not bh_auth(pw) then raise exception 'unauthorized'; end if;
  return query select * from bh_applications where event_id = eid order by created_at;
end $$;

create or replace function bh_app_update(pw text, rid uuid, new_status text default null, new_memo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not bh_auth(pw) then raise exception 'unauthorized'; end if;
  update bh_applications set status = coalesce(new_status, status), memo = coalesce(new_memo, memo) where id = rid;
end $$;

create or replace function bh_app_delete(pw text, rid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not bh_auth(pw) then raise exception 'unauthorized'; end if;
  delete from bh_applications where id = rid;
end $$;

revoke all on function bh_auth(text) from public, anon, authenticated;
grant execute on function bh_public_events(), bh_apply(uuid,text,text,text,text), bh_admin_events(text), bh_event_save(text,jsonb),
  bh_event_delete(text,uuid), bh_app_list(text,uuid), bh_app_update(text,uuid,text,text), bh_app_delete(text,uuid), bh_set_pw(text,text)
  to anon;

-- ── 지난 모임 기록 (처음 한 번만 들어감) ──
insert into bh_events (no, title, kind, starts_on, time_text, place, status, summary)
select * from (values
  (1, '2022 연말회고', '연말회고', date '2022-12-28', '3개 반 · 2시간 30분', '파이키(서순라길) · 폴루이트(종각)', 'done', '바이,헬로.의 첫 모임. 한 해를 돌아보는 대화로 시작했습니다.'),
  (2, '2023 새해계획', '신년계획', date '2023-01-15', '3개 반 · 2시간 30분', '파이키(서순라길)', 'done', '돌아본 다음에는 계획을. 목표 세우기 고민을 함께 나눴습니다.'),
  (3, '바이,헬로. 밋업', '밋업', date '2023-02-25', '19:00~22:00', '아니마 아니무스(건대)', 'done', '그동안 함께한 참여자들이 다시 모인 밤.'),
  (4, '2023 1분기 회고', '분기회고', date '2023-03-30', '13:30~16:30', '서울주얼리지원센터 스페이스42', 'done', '회고를 꾸준히 하면 무엇이 달라질까, 석 달 만에 다시 돌아봤습니다.'),
  (5, '2023 상반기 회고 & 하반기 계획', '반기회고', date '2023-07-01', '13:00~18:00', 'DDP 디자인랩', 'done', '다섯 시간 동안 상반기를 보내고 하반기를 맞이했습니다.'),
  (6, '2023 연말회고', '연말회고', date '2023-12-30', '', 'MOIM(왕십리)', 'done', '두 번째 연말회고.'),
  (7, '2024 새해결심', '신년계획', date '2024-02-23', '', '피어스(성수)', 'done', '새해의 결심을 말로 꺼내고 서로 응원했습니다.'),
  (8, '2025 연말회고', '연말회고', date '2025-12-20', '13:00~17:00', '벤슨크리머리 본점(압구정로데오)', 'done', '12개월의 시간을 비유로 점검하고, 올해의 키워드와 상을 나눴습니다.'),
  (9, '2026 연말회고', '연말회고', null, '', '', 'soon', '아홉 번째 바이,헬로. 준비 중입니다.')
) v(no, title, kind, starts_on, time_text, place, status, summary)
where not exists (select 1 from bh_events);
