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
