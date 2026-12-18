-- ═══════════════════════════════════════════════════════════════════════════
--  ☁️ 아시아 제왕전 — Supabase (PostgreSQL) 스키마
--  app.py(Flask + SQLite) 의 모든 기능을 '같은 응답 모양' 으로 제공한다.
--    · 계정 가입 / 로그인 (bcrypt 해시 + 세션 토큰)
--    · 계정별 meta_json (금화 · 은화 · 영구 소장 영웅 · 진화/초월 · 아레나 기록)
--    · 🎟️ 쿠폰 (계정 당 1회)
--    · 💬 전체/세력 채팅 (도배 방지 · 최근 4000줄 유지)
--    · 🤝 팀플레이 30턴 방 (방 코드 · 참가자 · 턴 · 전황 스냅샷)
--
--  사용법
--    1) Supabase 프로젝트 → SQL Editor 에 이 파일 전체를 붙여넣고 RUN
--    2) Project Settings → API 의 Project URL 과 anon public key 를 복사해
--       mini-apps/three-kingdoms/index.html 의
--         window.CHEONHA_SUPABASE_CONFIG = { url: 'https://xxxx.supabase.co', anonKey: 'eyJ...' };
--       를 채운다 (또는 localStorage 'east_asia_supabase_v1' = {"url":...,"anonKey":...})
--    3) url·anonKey 가 비어 있으면 게임은 기존 app.py / 게스트 모드로 100% 동일하게 동작한다.
--
--  응답 규약
--    모든 RPC 는 {"status":<HTTP 코드>, "data":{...}} 봉투를 돌려준다.
--    (PostgREST 는 항상 200 을 주므로, 앱이 아는 상태 코드를 봉투 안에 담는다)
--    data 는 app.py 의 jsonify(...) 와 같은 필드를 쓴다 : ok · token · user · meta · error · message ...
--
--  보안
--    · 모든 테이블은 RLS 를 켜고 '정책을 만들지 않는다' → anon 키로 직접 읽기/쓰기 불가
--    · 접근은 SECURITY DEFINER RPC 로만. 함수는 anon·authenticated 에만 EXECUTE 를 준다.
-- ═══════════════════════════════════════════════════════════════════════════

create extension if not exists pgcrypto;

-- ──────────────────────────────────────────────────────────────
-- 표
-- ──────────────────────────────────────────────────────────────
create table if not exists public.users (
  id           bigint generated always as identity primary key,
  username_key text   not null unique,
  username     text   not null,
  nickname     text   not null,
  pwhash       text   not null,
  google_sub   text,
  meta         jsonb  not null default '{}'::jsonb,
  created_at   bigint not null default (extract(epoch from now())::bigint),
  updated_at   bigint not null default (extract(epoch from now())::bigint)
);

create table if not exists public.sessions (
  token      text   primary key,
  user_id    bigint not null references public.users(id) on delete cascade,
  created_at bigint not null,
  last_seen  bigint not null
);
create index if not exists idx_sessions_user on public.sessions(user_id);

create table if not exists public.coupons (
  code   text primary key,
  gold   integer not null default 0,
  silver integer not null default 0,
  stones integer not null default 0
);
insert into public.coupons (code, gold, silver, stones) values
  ('ASIAOPEN',   100,   0, 0),
  ('WELCOME50',   50,   0, 1),
  ('TEAMPLAY30',  30, 100, 0)
on conflict (code) do update
  set gold = excluded.gold, silver = excluded.silver, stones = excluded.stones;

create table if not exists public.coupon_redemptions (
  user_id     bigint  not null references public.users(id) on delete cascade,
  code        text    not null,
  gold        integer not null default 0,
  silver      integer not null default 0,
  stones      integer not null default 0,
  redeemed_at bigint  not null,
  primary key (user_id, code)
);
create index if not exists idx_coupon_user on public.coupon_redemptions(user_id);

create table if not exists public.chat_messages (
  id         bigint generated always as identity primary key,
  channel    text   not null,
  faction    text   not null default '',
  user_id    bigint not null default 0,
  nickname   text   not null,
  body       text   not null,
  created_at bigint not null
);
create index if not exists idx_chat_channel on public.chat_messages(channel, faction, id);
create index if not exists idx_chat_time on public.chat_messages(created_at);

-- 🛡️ 채팅(UGC) 신고 기록
create table if not exists public.chat_reports (
  id                bigint generated always as identity primary key,
  message_id        bigint not null default 0,
  channel           text   not null default 'all',
  faction           text   not null default '',
  reporter_user_id  bigint not null default 0,
  reported_user_id  bigint not null default 0,
  reported_nickname text   not null default '',
  message_body      text   not null default '',
  reason            text   not null default 'other',
  note              text   not null default '',
  created_at        bigint not null
);
create index if not exists idx_chat_reports_time on public.chat_reports(created_at);
create index if not exists idx_chat_reports_msg  on public.chat_reports(message_id);

alter table public.chat_reports enable row level security;
revoke all on public.chat_reports from anon, authenticated;

create table if not exists public.team_rooms (
  code       text   primary key,
  status     text   not null default 'lobby',
  turn       integer not null default 1,
  rev        integer not null default 1,
  state      jsonb  not null default '{}'::jsonb,
  created_at bigint not null,
  updated_at bigint not null
);
create index if not exists idx_team_updated on public.team_rooms(updated_at);

-- ──────────────────────────────────────────────────────────────
-- 🔒 RLS : 정책 없이 잠근다. 접근은 아래 RPC(SECURITY DEFINER) 로만.
-- ──────────────────────────────────────────────────────────────
alter table public.users              enable row level security;
alter table public.sessions           enable row level security;
alter table public.coupons            enable row level security;
alter table public.coupon_redemptions enable row level security;
alter table public.chat_messages      enable row level security;
alter table public.chat_reports       enable row level security;
alter table public.team_rooms         enable row level security;

revoke all on public.users              from anon, authenticated;
revoke all on public.sessions           from anon, authenticated;
revoke all on public.coupons            from anon, authenticated;
revoke all on public.coupon_redemptions from anon, authenticated;
revoke all on public.chat_messages      from anon, authenticated;
revoke all on public.chat_reports       from anon, authenticated;
revoke all on public.team_rooms         from anon, authenticated;

-- ──────────────────────────────────────────────────────────────
-- 도우미 함수
-- ──────────────────────────────────────────────────────────────
create or replace function public.cheonha_now() returns bigint
language sql stable as $$ select extract(epoch from now())::bigint $$;

-- 앱이 아는 상태 코드를 담은 오류 봉투 (app.py 의 err() 와 같은 모양)
create or replace function public.cheonha_err(p_status integer, p_code text, p_message text)
returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'status', p_status,
    'data', jsonb_build_object('ok', false, 'error', p_code, 'message', p_message))
$$;

-- 제어문자 제거 + 앞뒤 공백 제거 + 길이 제한 (app.py 의 _clean_text)
create or replace function public.cheonha_clean(p_value text, p_limit integer)
returns text language sql immutable as $$
  select left(btrim(regexp_replace(coalesce(p_value, ''), '[[:cntrl:]]', '', 'g')), greatest(0, p_limit))
$$;

-- 안전한 정수 변환 + 범위 제한 (app.py 의 _clamp_int)
create or replace function public.cheonha_int(p_value jsonb, p_lo bigint, p_hi bigint)
returns bigint language plpgsql immutable as $$
declare t text; n bigint;
begin
  if p_value is null or jsonb_typeof(p_value) not in ('number', 'string') then
    return p_lo;
  end if;
  t := btrim(trim(both '"' from (p_value)::text));
  begin
    n := t::bigint;
  exception when others then
    return p_lo;
  end;
  if n < p_lo then return p_lo; end if;
  if n > p_hi then return p_hi; end if;
  return n;
end $$;

-- 🎟️ 쿠폰 코드 정리 : 공백 · 대소문자 무시
create or replace function public.cheonha_coupon_code(p_value text)
returns text language sql immutable as $$
  select upper(left(btrim(regexp_replace(coalesce(p_value, ''), '[[:cntrl:]]', '', 'g')), 24))
$$;

-- 🧾 계정 공개 정보 (app.py 의 public_user)
create or replace function public.cheonha_public_user(p_id bigint, p_username text, p_nickname text)
returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'id', p_id,
    'username', p_username,
    'nickname', coalesce(nullif(p_nickname, ''), p_username))
$$;

-- 🎫 세션 발급 : 90일 만료 · 오래된 세션 정리 (app.py 의 issue_token)
create or replace function public.cheonha_issue_token(p_user_id bigint)
returns text language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare t text; ts bigint := public.cheonha_now();
begin
  t := encode(gen_random_bytes(24), 'hex');
  insert into public.sessions (token, user_id, created_at, last_seen)
  values (t, p_user_id, ts, ts);
  delete from public.sessions where created_at < ts - 60 * 60 * 24 * 90;
  return t;
end $$;

-- 🎫 토큰 → 사용자 행 (없으면 id 가 null 인 빈 행)
create or replace function public.cheonha_session_user(p_token text)
returns public.users language plpgsql security definer set search_path = public, pg_temp as $$
declare u public.users;
begin
  if p_token is null or btrim(p_token) = '' then
    return u;
  end if;
  select us.* into u
    from public.sessions s join public.users us on us.id = s.user_id
   where s.token = left(btrim(p_token), 200);
  if u.id is not null then
    update public.sessions set last_seen = public.cheonha_now() where token = left(btrim(p_token), 200);
  end if;
  return u;
end $$;

-- 🧼 meta 정리 : 서버가 아는 모양만 남긴다 (app.py 의 sanitize_meta)
create or replace function public.cheonha_sanitize_meta(p_raw jsonb)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  out_meta jsonb;
  heroes jsonb := '[]'::jsonb;
  cards jsonb := '{}'::jsonb;
  hmeta jsonb := '{}'::jsonb;
  picks jsonb := '[]'::jsonb;
  used jsonb := '[]'::jsonb;
  v jsonb;
  k text;
  rec record;
  hero text;
  n bigint;
begin
  out_meta := jsonb_build_object(
    'v', 1, 'goldCoins', 0, 'silver', 0, 'stones', 0, 'transcendStones', 0,
    'ownedHeroes', '[]'::jsonb, 'heroCards', '{}'::jsonb, 'heroMeta', '{}'::jsonb,
    'deployPick', '[]'::jsonb,
    'arenaStats', jsonb_build_object('wins', 0, 'losses', 0, 'bestStreak', 0),
    'usedCoupons', '[]'::jsonb,
    'adRewards', jsonb_build_object('date', '', 'count', 0), 'updatedAt', 0);
  if p_raw is null or jsonb_typeof(p_raw) <> 'object' then
    return out_meta;
  end if;

  out_meta := jsonb_set(out_meta, '{v}', to_jsonb(public.cheonha_int(p_raw->'v', 0, 99)));
  out_meta := jsonb_set(out_meta, '{goldCoins}', to_jsonb(public.cheonha_int(p_raw->'goldCoins', 0, 1000000000000)));
  out_meta := jsonb_set(out_meta, '{silver}', to_jsonb(public.cheonha_int(p_raw->'silver', 0, 1000000000000)));
  out_meta := jsonb_set(out_meta, '{stones}', to_jsonb(public.cheonha_int(p_raw->'stones', 0, 1000000000000)));
  out_meta := jsonb_set(out_meta, '{transcendStones}', to_jsonb(public.cheonha_int(p_raw->'transcendStones', 0, 1000000000000)));

  -- ♾️ 영구 소장 영웅 (최대 200 · 중복 없음)
  if jsonb_typeof(p_raw->'ownedHeroes') = 'array' then
    for v in select e from jsonb_array_elements(p_raw->'ownedHeroes') e loop
      if jsonb_typeof(v) = 'string' then
        hero := left(btrim(v #>> '{}'), 40);
        if hero <> '' and not (heroes @> to_jsonb(hero)) then
          heroes := heroes || to_jsonb(hero);
        end if;
      end if;
      exit when jsonb_array_length(heroes) >= 200;
    end loop;
  end if;
  out_meta := jsonb_set(out_meta, '{ownedHeroes}', heroes);

  -- 🃏 진화 재료 카드
  if jsonb_typeof(p_raw->'heroCards') = 'object' then
    for rec in select key, value from jsonb_each(p_raw->'heroCards') loop
      n := public.cheonha_int(rec.value, 0, 9999);
      if n > 0 and length(cards::text) < 60000 then
        k := left(btrim(rec.key), 40);
        if k <> '' then cards := cards || jsonb_build_object(k, n); end if;
      end if;
    end loop;
  end if;
  out_meta := jsonb_set(out_meta, '{heroCards}', cards);

  -- 🌟 영웅별 성급 · 초월
  if jsonb_typeof(p_raw->'heroMeta') = 'object' then
    for rec in select key, value from jsonb_each(p_raw->'heroMeta') loop
      if jsonb_typeof(rec.value) = 'object' and length(hmeta::text) < 60000 then
        k := left(btrim(rec.key), 40);
        if k <> '' then
          hmeta := hmeta || jsonb_build_object(k, jsonb_build_object(
            'star', public.cheonha_int(rec.value->'star', 1, 5),
            'transcend', public.cheonha_int(rec.value->'transcend', 0, 3),
            'transcended', public.cheonha_int(rec.value->'transcend', 0, 3) > 0));
        end if;
      end if;
    end loop;
  end if;
  out_meta := jsonb_set(out_meta, '{heroMeta}', hmeta);

  -- ♾️ 출진에 데려갈 내 영웅 (보유 목록 안에서 최대 3)
  if jsonb_typeof(p_raw->'deployPick') = 'array' then
    for v in select e from jsonb_array_elements(p_raw->'deployPick') e loop
      if jsonb_typeof(v) = 'string' then
        hero := left(btrim(v #>> '{}'), 40);
        if heroes @> to_jsonb(hero) and not (picks @> to_jsonb(hero)) then
          picks := picks || to_jsonb(hero);
        end if;
      end if;
      exit when jsonb_array_length(picks) >= 3;
    end loop;
  end if;
  out_meta := jsonb_set(out_meta, '{deployPick}', picks);

  -- ⚔️ 일기토 아레나 기록
  if jsonb_typeof(p_raw->'arenaStats') = 'object' then
    out_meta := jsonb_set(out_meta, '{arenaStats}', jsonb_build_object(
      'wins', public.cheonha_int(p_raw->'arenaStats'->'wins', 0, 1000000000000),
      'losses', public.cheonha_int(p_raw->'arenaStats'->'losses', 0, 1000000000000),
      'bestStreak', public.cheonha_int(p_raw->'arenaStats'->'bestStreak', 0, 1000000000000)));
  end if;

  -- 📺 오늘 받은 무료 광고 보상 : 날짜(YYYY-MM-DD) + 0~5회
  if jsonb_typeof(p_raw->'adRewards') = 'object' then
    out_meta := jsonb_set(out_meta, '{adRewards}', jsonb_build_object(
      'date', left(coalesce(p_raw->'adRewards'->>'date', ''), 10),
      'count', public.cheonha_int(p_raw->'adRewards'->'count', 0, 5)));
  end if;

  -- 🎟️ 사용한 쿠폰 : 실제로 있는 코드만 · 대문자 · 중복 없이
  if jsonb_typeof(p_raw->'usedCoupons') = 'array' then
    for v in select e from jsonb_array_elements(p_raw->'usedCoupons') e loop
      if jsonb_typeof(v) = 'string' then
        k := public.cheonha_coupon_code(v #>> '{}');
        if k <> '' and exists (select 1 from public.coupons c where c.code = k)
           and not (used @> to_jsonb(k)) then
          used := used || to_jsonb(k);
        end if;
      end if;
      exit when jsonb_array_length(used) >= 50;
    end loop;
  end if;
  out_meta := jsonb_set(out_meta, '{usedCoupons}', used);

  out_meta := jsonb_set(out_meta, '{updatedAt}', to_jsonb(public.cheonha_int(p_raw->'updatedAt', 0, 4611686018427387904)));
  return out_meta;
end $$;

-- 💬 채팅 본문 정리 : 제어문자 · 태그 · 보이지 않는 문자 제거 (app.py 의 _chat_body)
create or replace function public.cheonha_chat_body(p_value text)
returns text language plpgsql immutable as $$
declare t text;
begin
  if p_value is null then return ''; end if;
  t := replace(replace(p_value, E'\r\n', E'\n'), E'\r', E'\n');
  t := regexp_replace(t, '[[:cntrl:]]', '', 'g');
  t := regexp_replace(t, '<\s*/?\s*[A-Za-z][^>]*>', '', 'g');
  t := translate(t, E'\u200b\u200c\u200d\u2060\ufeff', '');
  t := regexp_replace(t, '\s+', ' ', 'g');
  return btrim(t);
end $$;

create or replace function public.cheonha_chat_json(p_row public.chat_messages, p_uid bigint)
returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'id', p_row.id,
    'channel', p_row.channel,
    'faction', coalesce(p_row.faction, ''),
    'uid', coalesce(p_row.user_id, 0),
    'nickname', p_row.nickname,
    'body', p_row.body,
    'created_at', p_row.created_at,
    'mine', p_uid > 0 and p_row.user_id = p_uid)
$$;

-- 🤝 팀 방 상태 → 앱이 아는 모양 (code · status · turn · rev · players · log)
create or replace function public.cheonha_team_json(p_room public.team_rooms)
returns jsonb language sql immutable as $$
  select coalesce(p_room.state, '{}'::jsonb) || jsonb_build_object(
    'code', p_room.code,
    'status', p_room.status,
    'turn', p_room.turn,
    'rev', p_room.rev,
    'players', coalesce(p_room.state->'players', '[]'::jsonb),
    'log', coalesce(p_room.state->'log', '[]'::jsonb))
$$;

-- 🤝 팀 로그 : 최근 60줄만
create or replace function public.cheonha_team_log(p_log jsonb, p_entry jsonb)
returns jsonb language plpgsql immutable as $$
declare out_log jsonb;
begin
  select coalesce(jsonb_agg(x order by ord), '[]'::jsonb) into out_log
    from (select x, ord
            from jsonb_array_elements(coalesce(p_log, '[]'::jsonb) || jsonb_build_array(p_entry))
                 with ordinality as t(x, ord)
           order by ord desc
           limit 60) s;
  return out_log;
end $$;

-- 🤝 참가자 한 명의 값을 바꾼 새 배열
create or replace function public.cheonha_team_patch_player(p_players jsonb, p_pid text, p_patch jsonb)
returns jsonb language sql immutable as $$
  select coalesce(jsonb_agg(case when e->>'pid' = p_pid then e || p_patch else e end), '[]'::jsonb)
    from jsonb_array_elements(coalesce(p_players, '[]'::jsonb)) e
$$;

-- 🤝 6자리 방 코드 발급
create or replace function public.cheonha_team_code()
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_code text;
  attempt integer;
  i integer;
begin
  for attempt in 1..48 loop
    v_code := '';
    for i in 1..6 loop
      v_code := v_code || substr(alphabet, 1 + floor(random() * 32)::int, 1);
    end loop;
    if not exists (select 1 from public.team_rooms r where r.code = v_code) then
      return v_code;
    end if;
  end loop;
  return null;
end $$;

-- 🤝 한 마디 저장 (rev + 1 · 6시간 지난 방 정리)
create or replace function public.cheonha_team_save(p_code text, p_state jsonb, p_status text, p_turn integer)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare ts bigint := public.cheonha_now();
begin
  update public.team_rooms
     set state = p_state, status = p_status, turn = p_turn,
         rev = rev + 1, updated_at = ts
   where code = p_code;
  delete from public.team_rooms where updated_at < ts - 60 * 60 * 6;
end $$;

-- ══════════════════════════════════════════════════════════════
--  RPC — 앱이 부르는 API (app.py 의 /api/... 와 1:1)
-- ══════════════════════════════════════════════════════════════

-- GET /api/load
create or replace function public.cheonha_load()
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare n bigint;
begin
  select count(*) into n from public.users;
  return jsonb_build_object('status', 200, 'data', jsonb_build_object(
    'ok', true, 'server_ready', true, 'total_accounts', n));
end $$;

-- POST /api/register  { username, password, nickname, initial_meta }
create or replace function public.cheonha_register(
  p_username text,
  p_password text,
  p_nickname text default null,
  p_initial_meta jsonb default null)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  uname text;
  nick text;
  m jsonb;
  u public.users;
  t text;
  ts bigint := public.cheonha_now();
begin
  uname := public.cheonha_clean(p_username, 40);
  if uname !~ '^[0-9A-Za-z가-힣ㄱ-ㅎㅏ-ㅣ_]{2,20}$' then
    return public.cheonha_err(400, 'invalid_username', '아이디는 2~20자의 한글·영문·숫자·밑줄만 쓸 수 있습니다.');
  end if;
  if p_password is null or length(p_password) < 4 or length(p_password) > 200 then
    return public.cheonha_err(400, 'invalid_password', '비밀번호는 4자 이상이어야 합니다.');
  end if;
  nick := coalesce(nullif(public.cheonha_clean(p_nickname, 16), ''), uname);
  m := public.cheonha_sanitize_meta(p_initial_meta);
  if length(m::text) > 120000 then
    return public.cheonha_err(413, 'meta_too_large', '이어받을 데이터가 너무 큽니다.');
  end if;

  begin
    insert into public.users (username_key, username, nickname, pwhash, meta, created_at, updated_at)
    values (lower(uname), uname, nick, crypt(p_password, gen_salt('bf', 10)), m, ts, ts)
    returning * into u;
  exception when unique_violation then
    return public.cheonha_err(409, 'username_taken', '이미 쓰고 있는 아이디입니다.');
  end;

  t := public.cheonha_issue_token(u.id);
  return jsonb_build_object('status', 200, 'data', jsonb_build_object(
    'ok', true,
    'token', t,
    'user', public.cheonha_public_user(u.id, u.username, u.nickname),
    'meta', u.meta));
end $$;

-- POST /api/login  { username, password }
create or replace function public.cheonha_login(p_username text, p_password text)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare u public.users; t text;
begin
  select * into u from public.users where username_key = lower(public.cheonha_clean(p_username, 40));
  if u.id is null or p_password is null or u.pwhash <> crypt(p_password, u.pwhash) then
    return public.cheonha_err(401, 'invalid_credentials', '아이디 또는 비밀번호가 맞지 않습니다.');
  end if;
  t := public.cheonha_issue_token(u.id);
  return jsonb_build_object('status', 200, 'data', jsonb_build_object(
    'ok', true,
    'token', t,
    'user', public.cheonha_public_user(u.id, u.username, u.nickname),
    'meta', u.meta));
end $$;

-- GET /api/me
create or replace function public.cheonha_me(p_token text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare u public.users;
begin
  u := public.cheonha_session_user(p_token);
  if u.id is null then
    return public.cheonha_err(401, 'unauthorized', '로그인이 필요합니다.');
  end if;
  return jsonb_build_object('status', 200, 'data', jsonb_build_object(
    'ok', true,
    'user', public.cheonha_public_user(u.id, u.username, u.nickname),
    'meta', u.meta));
end $$;

-- POST /api/meta/save  { meta }
create or replace function public.cheonha_meta_save(p_token text, p_meta jsonb)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare u public.users; m jsonb; ts bigint := public.cheonha_now();
begin
  u := public.cheonha_session_user(p_token);
  if u.id is null then
    return public.cheonha_err(401, 'unauthorized', '로그인이 필요합니다.');
  end if;
  if p_meta is null or jsonb_typeof(p_meta) <> 'object' then
    return public.cheonha_err(400, 'bad_json', '저장할 meta 값이 없습니다.');
  end if;
  m := public.cheonha_sanitize_meta(p_meta);
  if length(m::text) > 120000 then
    return public.cheonha_err(413, 'meta_too_large', '저장할 데이터가 너무 큽니다.');
  end if;
  update public.users set meta = m, updated_at = ts where id = u.id;
  return jsonb_build_object('status', 200, 'data', jsonb_build_object('ok', true, 'saved_at', ts));
end $$;

-- POST /api/logout
create or replace function public.cheonha_logout(p_token text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if p_token is not null and btrim(p_token) <> '' then
    delete from public.sessions where token = left(btrim(p_token), 200);
  end if;
  return jsonb_build_object('status', 200, 'data', jsonb_build_object('ok', true));
end $$;

-- POST /api/coupon/redeem  { code }
create or replace function public.cheonha_coupon_redeem(p_token text, p_code text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  u public.users;
  v_code text;
  cp public.coupons;
  got public.coupon_redemptions;
  ts bigint := public.cheonha_now();
begin
  u := public.cheonha_session_user(p_token);
  if u.id is null then
    return public.cheonha_err(401, 'unauthorized', '로그인이 필요합니다.');
  end if;
  v_code := public.cheonha_coupon_code(p_code);
  if v_code = '' then
    return public.cheonha_err(400, 'bad_code', '쿠폰 코드를 입력해 주세요.');
  end if;
  select * into cp from public.coupons c where c.code = v_code;
  if cp.code is null then
    return public.cheonha_err(404, 'invalid_coupon', '유효하지 않은 쿠폰 코드입니다.');
  end if;
  select * into got from public.coupon_redemptions r where r.user_id = u.id and r.code = v_code;
  if got.user_id is not null then
    return jsonb_build_object('status', 409, 'data', jsonb_build_object(
      'ok', false, 'error', 'already_used', 'message', '이미 사용한 쿠폰입니다.',
      'code', v_code,
      'rewards', jsonb_build_object('gold', got.gold, 'silver', got.silver, 'stones', got.stones)));
  end if;
  insert into public.coupon_redemptions (user_id, code, gold, silver, stones, redeemed_at)
  values (u.id, v_code, cp.gold, cp.silver, cp.stones, ts);
  return jsonb_build_object('status', 200, 'data', jsonb_build_object(
    'ok', true, 'code', v_code,
    'rewards', jsonb_build_object('gold', cp.gold, 'silver', cp.silver, 'stones', cp.stones),
    'redeemed_at', ts));
end $$;

-- GET /api/chat/messages?channel=all|faction&faction=joseon&after_id=12&limit=60
create or replace function public.cheonha_chat_messages(
  p_token text,
  p_channel text default 'all',
  p_faction text default '',
  p_after_id bigint default 0,
  p_limit integer default 60)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  ch text;
  fac text;
  lim integer;
  u public.users;
  uid bigint := 0;
  rows jsonb := '[]'::jsonb;
begin
  ch := lower(public.cheonha_clean(p_channel, 10));
  if ch not in ('all', 'faction') then ch := 'all'; end if;
  fac := '';
  if ch = 'faction' then
    fac := lower(public.cheonha_clean(p_faction, 20));
    if fac not in ('wei', 'shu', 'wu', 'joseon', 'mongol') then
      return public.cheonha_err(400, 'bad_faction', '세력을 골라 주세요.');
    end if;
  end if;
  lim := greatest(1, least(120, coalesce(p_limit, 60)));
  u := public.cheonha_session_user(p_token);
  uid := coalesce(u.id, 0);

  if coalesce(p_after_id, 0) > 0 then
    select coalesce(jsonb_agg(m order by id), '[]'::jsonb) into rows
      from (select c.id, public.cheonha_chat_json(c, uid) as m
              from public.chat_messages c
             where c.channel = ch
               and (ch <> 'faction' or c.faction = fac)
               and c.id > p_after_id
             order by c.id asc
             limit lim) q;
  else
    select coalesce(jsonb_agg(m order by id), '[]'::jsonb) into rows
      from (select c.id, public.cheonha_chat_json(c, uid) as m
              from public.chat_messages c
             where c.channel = ch
               and (ch <> 'faction' or c.faction = fac)
             order by c.id desc
             limit lim) q;
  end if;

  return jsonb_build_object('status', 200, 'data', jsonb_build_object(
    'ok', true, 'channel', ch, 'faction', fac,
    'messages', rows, 'server_time', public.cheonha_now()));
end $$;

-- POST /api/chat/send  { channel, faction, body, nickname }
create or replace function public.cheonha_chat_send(
  p_token text,
  p_channel text default 'all',
  p_faction text default '',
  p_body text default '',
  p_nickname text default '')
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  ch text;
  fac text;
  body text;
  u public.users;
  uid bigint := 0;
  nick text;
  ts bigint := public.cheonha_now();
  recent integer;
  mid bigint;
  top_id bigint;
  saved public.chat_messages;
begin
  ch := lower(public.cheonha_clean(p_channel, 10));
  if ch not in ('all', 'faction') then ch := 'all'; end if;
  fac := lower(public.cheonha_clean(p_faction, 20));
  if fac not in ('wei', 'shu', 'wu', 'joseon', 'mongol') then fac := ''; end if;
  if ch = 'faction' and fac = '' then
    return public.cheonha_err(400, 'bad_faction', '세력을 골라 주세요.');
  end if;
  body := public.cheonha_chat_body(p_body);
  if body = '' then
    return public.cheonha_err(400, 'empty_body', '메시지를 입력해 주세요.');
  end if;
  if length(body) > 200 then
    return public.cheonha_err(400, 'too_long', '메시지는 200자까지 보낼 수 있습니다.');
  end if;

  u := public.cheonha_session_user(p_token);
  if u.id is not null then
    uid := u.id;
    nick := coalesce(nullif(public.cheonha_clean(u.nickname, 16), ''),
                     nullif(public.cheonha_clean(u.username, 16), ''), '용사');
  else
    nick := left(coalesce(nullif(public.cheonha_chat_body(p_nickname), ''), '게스트'), 16);
  end if;

  -- 도배 방지 : 10초 안에 같은 사람이 6개까지
  if uid > 0 then
    select count(*) into recent from public.chat_messages c
     where c.created_at > ts - 10 and (c.user_id = uid or c.nickname = nick);
  else
    select count(*) into recent from public.chat_messages c
     where c.created_at > ts - 10 and c.nickname = nick and c.user_id = 0;
  end if;
  if recent >= 6 then
    return public.cheonha_err(429, 'too_fast', '메시지를 너무 빠르게 보내고 있습니다. 잠시 후 다시 보내 주세요.');
  end if;

  insert into public.chat_messages (channel, faction, user_id, nickname, body, created_at)
  values (ch, fac, uid, nick, body, ts)
  returning id into mid;

  -- 최근 4000줄만 남긴다
  select max(id) into top_id from public.chat_messages;
  if top_id is not null and top_id > 4000 then
    delete from public.chat_messages where id <= top_id - 4000;
  end if;

  select * into saved from public.chat_messages where id = mid;
  return jsonb_build_object('status', 200, 'data', jsonb_build_object(
    'ok', true, 'message', public.cheonha_chat_json(saved, uid)));
end $$;

-- 🛡️ 채팅 신고 접수 RPC (cheonha_chat_report)
-- POST /api/chat/report  { message_id, channel, faction, nickname, body, reason, note }
create or replace function public.cheonha_chat_report(
  p_token text,
  p_message_id bigint default 0,
  p_channel text default 'all',
  p_faction text default '',
  p_nickname text default '',
  p_body text default '',
  p_reason text default 'other',
  p_note text default '')
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  ch text;
  fac text;
  rsn text;
  body text;
  nick text;
  memo text;
  msg public.chat_messages;
  u public.users;
  uid bigint := 0;
  rep_uid bigint := 0;
  ts bigint := public.cheonha_now();
  recent integer;
  rid bigint;
begin
  ch := lower(public.cheonha_clean(p_channel, 10));
  if ch not in ('all', 'faction') then ch := 'all'; end if;
  fac := lower(public.cheonha_clean(p_faction, 20));
  if fac not in ('wei', 'shu', 'wu', 'joseon', 'mongol') then fac := ''; end if;
  rsn := lower(public.cheonha_clean(p_reason, 20));
  if rsn not in ('abuse', 'spam', 'promo', 'other') then rsn := 'other'; end if;
  memo := left(coalesce(public.cheonha_chat_body(p_note), ''), 200);

  u := public.cheonha_session_user(p_token);
  uid := coalesce(u.id, 0);

  -- 원본 메시지가 있으면 그 쪽 정보로 보강한다 (닉네임·본문 위조 방지)
  if coalesce(p_message_id, 0) > 0 then
    select * into msg from public.chat_messages where id = p_message_id;
  end if;
  if msg.id is not null then
    ch := msg.channel;
    fac := coalesce(msg.faction, '');
    nick := left(coalesce(nullif(msg.nickname, ''), '용사'), 32);
    body := left(coalesce(msg.body, ''), 200);
    rep_uid := coalesce(msg.user_id, 0);
  else
    body := public.cheonha_chat_body(p_body);
    if length(body) > 200 then body := left(body, 200); end if;
    nick := left(coalesce(nullif(public.cheonha_chat_body(p_nickname), ''), '용사'), 32);
  end if;

  -- 같은 계정이 10초에 6건 넘게 신고하지 못한다
  if uid > 0 then
    select count(*) into recent from public.chat_reports r
     where r.created_at > ts - 10 and r.reporter_user_id = uid;
    if recent >= 6 then
      return public.cheonha_err(429, 'too_fast', '신고를 너무 빠르게 보내고 있습니다. 잠시 후 다시 시도해 주세요.');
    end if;
  end if;

  insert into public.chat_reports
    (message_id, channel, faction, reporter_user_id, reported_user_id,
     reported_nickname, message_body, reason, note, created_at)
  values
    (greatest(0, coalesce(p_message_id, 0)), ch, fac, uid, rep_uid,
     nick, body, rsn, memo, ts)
  returning id into rid;

  -- 최근 5000건만 보관
  if rid > 5000 then
    delete from public.chat_reports where id <= rid - 5000;
  end if;

  return jsonb_build_object('status', 200, 'data', jsonb_build_object(
    'ok', true, 'report_id', rid, 'reason', rsn, 'reported_at', ts));
end $$;

revoke all on function public.cheonha_chat_report(text, bigint, text, text, text, text, text, text) from public;
grant execute on function public.cheonha_chat_report(text, bigint, text, text, text, text, text, text) to anon, authenticated;

-- GET /api/team/rooms
create or replace function public.cheonha_team_rooms()
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare rooms jsonb := '[]'::jsonb; r public.team_rooms; st jsonb;
begin
  for r in select * from public.team_rooms where status = 'lobby' order by updated_at desc limit 20 loop
    st := public.cheonha_team_json(r);
    rooms := rooms || jsonb_build_array(jsonb_build_object(
      'code', r.code,
      'players', jsonb_array_length(coalesce(st->'players', '[]'::jsonb)),
      'names', coalesce((select jsonb_agg(coalesce(p->>'nickname', ''))
                           from jsonb_array_elements(coalesce(st->'players', '[]'::jsonb)) p), '[]'::jsonb),
      'updated_at', r.updated_at));
  end loop;
  return jsonb_build_object('status', 200, 'data', jsonb_build_object('ok', true, 'rooms', rooms));
end $$;

-- POST /api/team/create  { pid, nickname, faction, team }
create or replace function public.cheonha_team_create(
  p_pid text, p_nickname text default '용사',
  p_faction text default 'joseon', p_team integer default 1)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  pid text; nick text; fac text; tm integer; v_code text; ts bigint := public.cheonha_now();
  st jsonb; r public.team_rooms;
begin
  pid := public.cheonha_clean(p_pid, 40);
  if pid = '' then
    return public.cheonha_err(400, 'bad_pid', '참가자 식별자가 없습니다.');
  end if;
  nick := coalesce(nullif(public.cheonha_clean(p_nickname, 16), ''), '용사');
  fac := lower(public.cheonha_clean(p_faction, 20));
  if fac not in ('joseon', 'mongol', 'shu', 'wei', 'wu') then fac := 'joseon'; end if;
  tm := case when coalesce(p_team, 1) = 2 then 2 else 1 end;

  v_code := public.cheonha_team_code();
  if v_code is null then
    return public.cheonha_err(503, 'no_code', '방 코드를 발급하지 못했습니다. 잠시 후 다시 시도해 주세요.');
  end if;

  st := jsonb_build_object(
    'players', jsonb_build_array(jsonb_build_object(
      'pid', pid, 'nickname', nick, 'faction', fac, 'team', tm,
      'joinedAt', ts, 'snapshot', null, 'endedTurn', 0)),
    'log', jsonb_build_array(jsonb_build_object('at', ts, 'text', nick || '님이 방을 만들었습니다.')),
    'turnLimit', 30);

  insert into public.team_rooms (code, status, turn, rev, state, created_at, updated_at)
  values (v_code, 'lobby', 1, 1, st, ts, ts);
  delete from public.team_rooms where updated_at < ts - 60 * 60 * 6;

  select * into r from public.team_rooms where team_rooms.code = v_code;
  return jsonb_build_object('status', 200, 'data', jsonb_build_object('ok', true, 'room', public.cheonha_team_json(r)));
end $$;

-- POST /api/team/join  { pid, code, nickname, faction, team }
create or replace function public.cheonha_team_join(
  p_pid text, p_code text,
  p_nickname text default '용사',
  p_faction text default 'joseon', p_team integer default 1)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  pid text; v_code text; nick text; fac text; tm integer;
  r public.team_rooms; st jsonb; players jsonb; ts bigint := public.cheonha_now();
  mine jsonb;
begin
  pid := public.cheonha_clean(p_pid, 40);
  if pid = '' then
    return public.cheonha_err(400, 'bad_pid', '참가자 식별자가 없습니다.');
  end if;
  v_code := upper(left(btrim(coalesce(p_code, '')), 8));
  nick := coalesce(nullif(public.cheonha_clean(p_nickname, 16), ''), '용사');
  fac := lower(public.cheonha_clean(p_faction, 20));
  if fac not in ('joseon', 'mongol', 'shu', 'wei', 'wu') then fac := 'joseon'; end if;
  tm := case when coalesce(p_team, 1) = 2 then 2 else 1 end;

  select * into r from public.team_rooms where team_rooms.code = v_code for update;
  if r.code is null then
    return public.cheonha_err(404, 'room_not_found', '그 방 코드를 찾을 수 없습니다.');
  end if;
  st := public.cheonha_team_json(r);
  players := coalesce(st->'players', '[]'::jsonb);
  select e into mine from jsonb_array_elements(players) e where e->>'pid' = pid limit 1;

  if mine is null then
    if r.status <> 'lobby' then
      return public.cheonha_err(409, 'already_started', '이미 전투가 시작된 방입니다.');
    end if;
    if jsonb_array_length(players) >= 4 then
      return public.cheonha_err(409, 'room_full', '방이 가득 찼습니다.');
    end if;
    players := players || jsonb_build_array(jsonb_build_object(
      'pid', pid, 'nickname', nick, 'faction', fac, 'team', tm,
      'joinedAt', ts, 'snapshot', null, 'endedTurn', 0));
    st := jsonb_set(st, '{log}', public.cheonha_team_log(st->'log',
      jsonb_build_object('at', ts, 'text', nick || '님이 팀 ' || tm || '으로 참여했습니다.')));
  else
    players := public.cheonha_team_patch_player(players, pid, jsonb_build_object(
      'team', tm, 'faction', fac, 'nickname', nick));
  end if;
  st := jsonb_set(st, '{players}', players);

  perform public.cheonha_team_save(v_code, st, r.status, r.turn);
  select * into r from public.team_rooms where team_rooms.code = v_code;
  return jsonb_build_object('status', 200, 'data', jsonb_build_object('ok', true, 'room', public.cheonha_team_json(r)));
end $$;

-- GET /api/team/state?code=ABC123
create or replace function public.cheonha_team_state(p_code text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare r public.team_rooms; v_code text;
begin
  v_code := upper(left(btrim(coalesce(p_code, '')), 8));
  select * into r from public.team_rooms where team_rooms.code = v_code;
  if r.code is null then
    return public.cheonha_err(404, 'room_not_found', '그 방 코드를 찾을 수 없습니다.');
  end if;
  return jsonb_build_object('status', 200, 'data', jsonb_build_object('ok', true, 'room', public.cheonha_team_json(r)));
end $$;

-- POST /api/team/action  { pid, code, action: start|endTurn|log|leave, payload }
create or replace function public.cheonha_team_action(
  p_pid text, p_code text, p_action text, p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  pid text; v_code text; act text; payload jsonb;
  r public.team_rooms; st jsonb; players jsonb; me jsonb; snap jsonb;
  status text; turn integer; ts bigint := public.cheonha_now();
  all_done boolean;
  i integer;
begin
  pid := public.cheonha_clean(p_pid, 40);
  act := public.cheonha_clean(p_action, 20);
  payload := case when jsonb_typeof(p_payload) = 'object' then p_payload else '{}'::jsonb end;
  v_code := upper(left(btrim(coalesce(p_code, '')), 8));

  select * into r from public.team_rooms where team_rooms.code = v_code for update;
  if r.code is null then
    return public.cheonha_err(404, 'room_not_found', '그 방 코드를 찾을 수 없습니다.');
  end if;
  st := public.cheonha_team_json(r);
  players := coalesce(st->'players', '[]'::jsonb);
  select e into me from jsonb_array_elements(players) e where e->>'pid' = pid limit 1;
  if me is null then
    return public.cheonha_err(403, 'not_in_room', '이 방의 참가자가 아닙니다.');
  end if;
  status := r.status;
  turn := r.turn;

  if act = 'start' then
    if jsonb_array_length(players) < 2 then
      return public.cheonha_err(409, 'need_player', '상대가 참여해야 전투를 시작할 수 있습니다.');
    end if;
    status := 'battle';
    turn := 1;
    select coalesce(jsonb_agg(e || jsonb_build_object('endedTurn', 0)), '[]'::jsonb)
      into players from jsonb_array_elements(players) e;
    st := jsonb_set(st, '{log}', public.cheonha_team_log(st->'log',
      jsonb_build_object('at', ts, 'text', '⚔️ 팀플레이 30턴 전투를 시작했습니다.')));

  elsif act = 'endTurn' then
    snap := jsonb_build_object(
      'turn', public.cheonha_int(payload->'turn', 0, 999),
      'cities', public.cheonha_int(payload->'cities', 0, 99),
      'troops', public.cheonha_int(payload->'troops', 0, 10000000),
      'scouts', public.cheonha_int(payload->'scouts', 0, 999));
    players := public.cheonha_team_patch_player(players, pid,
      jsonb_build_object('snapshot', snap, 'endedTurn', turn));
    select bool_and(coalesce((e->>'endedTurn')::integer, 0) >= turn)
      into all_done from jsonb_array_elements(players) e;
    if coalesce(all_done, false) then
      turn := turn + 1;
      if turn > 30 then status := 'done'; end if;
      select coalesce(jsonb_agg(e || jsonb_build_object('endedTurn', 0)), '[]'::jsonb)
        into players from jsonb_array_elements(players) e;
    end if;

  elsif act = 'log' then
    if length(public.cheonha_clean(payload->>'text', 120)) > 0 then
      st := jsonb_set(st, '{log}', public.cheonha_team_log(st->'log', jsonb_build_object(
        'at', ts, 'pid', pid, 'text', public.cheonha_clean(payload->>'text', 120))));
    end if;

  elsif act = 'leave' then
    select coalesce(jsonb_agg(e), '[]'::jsonb) into players
      from jsonb_array_elements(players) e where e->>'pid' <> pid;
    if jsonb_array_length(players) = 0 then
      delete from public.team_rooms where team_rooms.code = v_code;
      return jsonb_build_object('status', 200, 'data', jsonb_build_object('ok', true, 'closed', true, 'room', null));
    end if;

  else
    return public.cheonha_err(400, 'bad_action', '알 수 없는 action 입니다.');
  end if;

  st := jsonb_set(st, '{players}', players);
  perform public.cheonha_team_save(v_code, st, status, turn);
  select * into r from public.team_rooms where team_rooms.code = v_code;
  return jsonb_build_object('status', 200, 'data', jsonb_build_object('ok', true, 'room', public.cheonha_team_json(r)));
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
--  🔐 구글 로그인 (Supabase Auth + Google provider)
--  schema.sql 뒤에 한 번 실행한다. 몇 번을 다시 돌려도 안전하다.
--
--  · public.users.google_sub — Supabase auth.users.id (구글 계정 고유 값)
--  · public.cheonha_rpc_google_login() — 클라이언트가 구글 access_token 을 들고
--    호출하면, 이 게임 계정(public.users)을 찾거나 만들고 세션 토큰을 발급한다.
--    기존 cheonha_login / cheonha_register 와 똑같은 응답 모양을 돌려준다.
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.users add column if not exists google_sub text;

do $$
begin
  if not exists (
    select 1 from pg_indexes
     where schemaname = 'public' and indexname = 'idx_users_google_sub'
  ) then
    create unique index idx_users_google_sub on public.users(google_sub);
  end if;
end $$;

-- 🔐 구글 계정으로 게임 계정 찾기/만들기
--    p_initial_meta : 새로 만들 때만 쓰는 이어받기 데이터(금화·은화·영구 소장 영웅 등)
create or replace function public.cheonha_rpc_google_login(p_initial_meta jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_uid   uuid := auth.uid();
  v_email text;
  v_name  text;
  v_base  text;
  v_user  text;
  v_try   integer := 0;
  m       jsonb;
  u       public.users;
  t       text;
  ts      bigint := public.cheonha_now();
  created boolean := false;
  carried boolean := false;
begin
  if v_uid is null then
    return public.cheonha_err(401, 'unauthorized', '구글 로그인 인증이 필요합니다. 다시 시도해 주세요.');
  end if;

  select au.email,
         coalesce(nullif(btrim(au.raw_user_meta_data->>'name'), ''),
                  nullif(btrim(au.raw_user_meta_data->>'full_name'), ''))
    into v_email, v_name
    from auth.users au
   where au.id = v_uid;

  select * into u from public.users where google_sub = v_uid::text limit 1;

  if u.id is null then
    -- 아이디 : 구글 이메일 앞부분 → 2~20자 한글·영문·숫자·밑줄
    v_base := lower(regexp_replace(split_part(coalesce(v_email, ''), '@', 1),
                                   '[^0-9A-Za-z가-힣ㄱ-ㅎㅏ-ㅣ_]', '_', 'g'));
    v_base := left(v_base, 14);
    if length(v_base) < 2 then v_base := 'google_user'; end if;
    v_user := v_base;

    loop
      begin
        insert into public.users (username_key, username, nickname, pwhash, meta, google_sub, created_at, updated_at)
        values (lower(v_user), v_user,
                coalesce(nullif(left(public.cheonha_clean(v_name, 16), 16), ''), v_user),
                -- 구글 계정은 비밀번호 로그인을 쓰지 않는다 — 아무도 모르는 임의 해시
                crypt(encode(gen_random_bytes(18), 'hex'), gen_salt('bf', 10)),
                public.cheonha_sanitize_meta(p_initial_meta), v_uid::text, ts, ts)
        returning * into u;
        created := true;
        exit;
      exception when unique_violation then
        v_try := v_try + 1;
        if v_try > 40 then
          return public.cheonha_err(409, 'username_taken', '계정 아이디를 만들지 못했습니다. 잠시 뒤 다시 시도해 주세요.');
        end if;
        v_user := left(v_base, 12) || '_' || lpad(v_try::text, 2, '0');
      end;
    end loop;
  else
    -- 이미 있는 계정 : 비어 있는 닉네임만 구글 이름으로 채운다
    if coalesce(btrim(u.nickname), '') = '' then
      update public.users
         set nickname = coalesce(nullif(left(public.cheonha_clean(v_name, 16), 16), ''), u.username)
       where id = u.id
       returning * into u;
    end if;
    -- 아직 서버에 진행이 없는 계정이라면 이 기기의 데이터를 이어받는다
    -- (처음 만든 직후 다시 로그인했거나, 계정만 먼저 만들어진 경우)
    if p_initial_meta is not null
       and public.cheonha_int(u.meta->'updatedAt', 0, 9223372036854775807) = 0
       and public.cheonha_int(u.meta->'goldCoins', 0, 9223372036854775807) = 0
       and (jsonb_typeof(u.meta->'ownedHeroes') is distinct from 'array'
            or jsonb_array_length(u.meta->'ownedHeroes') = 0) then
      m := public.cheonha_sanitize_meta(p_initial_meta);
      if length(m::text) <= 120000 then
        update public.users set meta = m where id = u.id returning * into u;
        carried := true;
      end if;
    end if;
    update public.users set updated_at = ts where id = u.id;
  end if;

  t := public.cheonha_issue_token(u.id);
  return jsonb_build_object('status', 200, 'data', jsonb_build_object(
    'ok', true,
    'token', t,
    'user', public.cheonha_public_user(u.id, u.username, u.nickname),
    'meta', u.meta,
    'is_new', created,
    'carried', carried));
end $$;

revoke all on function public.cheonha_rpc_google_login(jsonb) from public;
grant execute on function public.cheonha_rpc_google_login(jsonb) to anon, authenticated;

-- ══════════════════════════════════════════════════════════════
--  실행 권한 : RPC 만 anon · authenticated 에게 열어 준다
-- ══════════════════════════════════════════════════════════════
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text
             from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname like 'cheonha\_%'
  loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated';
    execute 'grant execute on function ' || f || ' to anon, authenticated';
  end loop;
end $$;

-- 확인용
-- select public.cheonha_load();
