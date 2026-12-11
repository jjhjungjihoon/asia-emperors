#!/usr/bin/env node
/* ══════════════════════════════════════════════════════════════════
 *  ☁️ 빌드 시 Supabase 설정 주입 (없으면 그대로 둔다)
 *
 *  환경변수
 *    SUPABASE_URL       https://xxxx.supabase.co
 *    SUPABASE_ANON_KEY  eyJhbGciOi...
 *
 *  www/index.html 의
 *    window.CHEONHA_SUPABASE_CONFIG = window.CHEONHA_SUPABASE_CONFIG || { url: '', anonKey: '' };
 *  를 실제 값으로 바꾼다. 값이 없으면 아무 것도 하지 않는다(게스트 모드 = app.py 폴백).
 * ══════════════════════════════════════════════════════════════════ */
const fs = require('fs');
const path = require('path');

const file = path.join(__dirname, '..', 'www', 'index.html');
const url = (process.env.SUPABASE_URL || '').trim().replace(/\/+$/, '');
const key = (process.env.SUPABASE_ANON_KEY || '').trim();

if (!fs.existsSync(file)) {
  console.error('✗ www/index.html 이 없습니다 — 먼저 npm run sync');
  process.exit(1);
}
if (!url || !key) {
  console.log('· SUPABASE_URL / SUPABASE_ANON_KEY 가 없어 주입을 건너뜁니다 (게스트·자체 서버 모드)');
  process.exit(0);
}
if (!/^https?:\/\//.test(url)) {
  console.error('✗ SUPABASE_URL 은 http(s):// 로 시작해야 합니다:', url);
  process.exit(1);
}

let html = fs.readFileSync(file, 'utf8');
const re = /window\.CHEONHA_SUPABASE_CONFIG\s*=\s*window\.CHEONHA_SUPABASE_CONFIG\s*\|\|\s*\{\s*url:\s*'[^']*'\s*,\s*anonKey:\s*'[^']*'\s*\};/;
const replacement = "window.CHEONHA_SUPABASE_CONFIG = window.CHEONHA_SUPABASE_CONFIG || { url: '" +
  url.replace(/'/g, "\\'") + "', anonKey: '" + key.replace(/'/g, "\\'") + "' };";

if (re.test(html)) {
  html = html.replace(re, replacement);
} else if (html.includes('window.CHEONHA_SUPABASE_CONFIG')) {
  // 이미 값이 채워진 빌드를 다시 주입하는 경우
  html = html.replace(/window\.CHEONHA_SUPABASE_CONFIG\s*=\s*window\.CHEONHA_SUPABASE_CONFIG\s*\|\|\s*\{[\s\S]*?\};/, replacement);
} else {
  console.error('✗ index.html 에서 CHEONHA_SUPABASE_CONFIG 설정 줄을 찾지 못했습니다.');
  process.exit(1);
}

fs.writeFileSync(file, html);
console.log('✓ Supabase 설정 주입 —', url, '· anonKey', key.slice(0, 8) + '…');
