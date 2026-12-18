-- ═══════════════════════════════════════════════════════════════════════════
--  🛡️ 아시아 제왕전 — 채팅(UGC) 신고 접수 : cheonha_chat_report
--  schema.sql(또는 google_auth.sql) 뒤에 한 번 실행한다. 몇 번을 다시 돌려도 안전하다.
--
--    · public.chat_reports      : 채팅 신고 기록 (RLS 잠금 · RPC 로만 INSERT)
--    · public.cheonha_chat_json : 신고·차단 판정에 쓰는 작성자 uid 포함
--    · public.cheonha_chat_report : 채팅 신고 접수 RPC
--        사유 reason = abuse(욕설·비방) | spam(스팸·도배) | promo(부적절한 홍보) | other(기타)
-- ═══════════════════════════════════════════════════════════════════════════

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

-- 💬 채팅 메시지 JSON 에 작성자 uid 추가 (차단을 닉네임이 아닌 계정으로 매칭)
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
