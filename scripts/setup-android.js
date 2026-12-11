#!/usr/bin/env node
/* ══════════════════════════════════════════════════════════════════
 *  🤖 `npx cap add android` 뒤에 한 번 돌려 Android 프로젝트를 손본다
 *
 *   1) android/variables.gradle — compileSdk / targetSdk (기본 35 · Play 요구)
 *   2) android/app/build.gradle — versionCode / versionName
 *   3) 서명
 *        · secrets.ANDROID_KEYSTORE_BASE64 가 있으면 → 업로드 키로 릴리스 서명
 *        · 없으면 → 디버그 키로 서명 (설치·테스트용. Play 업로드에는 업로드 키 필요)
 *
 *  환경변수
 *    VERSION_CODE            정수 (기본: package.json 의 version + 런 번호)
 *    VERSION_NAME            예: 1.0.0
 *    COMPILE_SDK / TARGET_SDK 기본 35
 *    ANDROID_KEYSTORE_BASE64 base64 로 인코딩한 .jks
 *    ANDROID_KEYSTORE_PASSWORD / ANDROID_KEY_ALIAS / ANDROID_KEY_PASSWORD
 * ══════════════════════════════════════════════════════════════════ */
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const android = path.join(root, 'android');
const pkg = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));

if (!fs.existsSync(android)) {
  console.error('✗ android/ 가 없습니다 — 먼저 npx cap add android 를 실행하세요.');
  process.exit(1);
}

const versionName = (process.env.VERSION_NAME || pkg.version || '1.0.0').trim();
const versionCode = String(parseInt(process.env.VERSION_CODE || '1', 10) || 1);
const compileSdk = String(parseInt(process.env.COMPILE_SDK || '35', 10) || 35);
const targetSdk = String(parseInt(process.env.TARGET_SDK || compileSdk, 10) || 35);

// ── 1) SDK 버전 ───────────────────────────────────────────────
const varsPath = path.join(android, 'variables.gradle');
if (fs.existsSync(varsPath)) {
  let v = fs.readFileSync(varsPath, 'utf8');
  v = v.replace(/compileSdkVersion\s*=\s*\d+/, 'compileSdkVersion = ' + compileSdk);
  v = v.replace(/targetSdkVersion\s*=\s*\d+/, 'targetSdkVersion = ' + targetSdk);
  fs.writeFileSync(varsPath, v);
  console.log('✓ variables.gradle — compileSdk', compileSdk, '· targetSdk', targetSdk);
}

// ── 2) 버전 · 3) 서명 ─────────────────────────────────────────
const gradlePath = path.join(android, 'app', 'build.gradle');
let g = fs.readFileSync(gradlePath, 'utf8');

g = g.replace(/versionCode\s+\d+/, 'versionCode ' + versionCode);
g = g.replace(/versionName\s+"[^"]*"/, 'versionName "' + versionName + '"');

const ksB64 = process.env.ANDROID_KEYSTORE_BASE64 || '';
const ksPass = process.env.ANDROID_KEYSTORE_PASSWORD || '';
const keyAlias = process.env.ANDROID_KEY_ALIAS || '';
const keyPass = process.env.ANDROID_KEY_PASSWORD || ksPass;
const haveKey = !!(ksB64 && ksPass && keyAlias);

const marker = '// === CHEONHA CI SIGNING (자동 생성) ===';
if (!g.includes(marker)) {
  let block = '\n' + marker + '\nandroid {\n';
  block += '    defaultConfig {\n        versionCode ' + versionCode + '\n        versionName "' + versionName + '"\n    }\n';
  if (haveKey) {
    const ksPath = path.join(android, 'cheonha-upload.jks');
    fs.writeFileSync(ksPath, Buffer.from(ksB64, 'base64'));
    block += '    signingConfigs {\n        release {\n';
    block += '            storeFile file("' + ksPath.replace(/\\/g, '/') + '")\n';
    block += '            storePassword System.getenv("ANDROID_KEYSTORE_PASSWORD")\n';
    block += '            keyAlias System.getenv("ANDROID_KEY_ALIAS")\n';
    block += '            keyPassword System.getenv("ANDROID_KEY_PASSWORD") ?: System.getenv("ANDROID_KEYSTORE_PASSWORD")\n';
    block += '        }\n    }\n';
    block += '    buildTypes {\n        release {\n            signingConfig signingConfigs.release\n        }\n    }\n';
  } else {
    block += '    buildTypes {\n        release {\n            // 업로드 키가 없으면 디버그 키로 서명한다(설치·테스트용)\n            signingConfig signingConfigs.debug\n        }\n    }\n';
  }
  block += '}\n// === /CHEONHA CI SIGNING ===\n';
  g += block;
}
fs.writeFileSync(gradlePath, g);
console.log('✓ app/build.gradle — versionCode', versionCode, '· versionName', versionName,
  '· 서명', haveKey ? '업로드 키' : '디버그 키(테스트용)');

// ── 4) applicationId 확인 ────────────────────────────────────
if (!g.includes('com.reako.cheonha')) {
  console.warn('! applicationId 가 com.reako.cheonha 가 아닙니다 — capacitor.config.json 의 appId 를 확인하세요');
}
