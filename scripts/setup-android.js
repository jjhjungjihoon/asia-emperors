#!/usr/bin/env node
/* ══════════════════════════════════════════════════════════════════
 *  🤖 `npx cap add android` 뒤에 한 번 돌려 Android 프로젝트를 손본다
 *
 *   1) android/variables.gradle — compileSdk / targetSdk (기본 35 · Play 요구)
 *   2) 앱 아이콘 — android-res/ 의 mipmap-* · values/ic_launcher_background.xml ·
 *      mipmap-anydpi-v26/ 를 android/app/src/main/res/ 에 덮어쓴다(Capacitor 기본 아이콘 교체)
 *   3) android/app/build.gradle — versionCode / versionName
 *   4) 서명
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
const versionCode = String(parseInt(process.env.VERSION_CODE || pkg.androidVersionCode || '1', 10) || 1);
const compileSdk = String(parseInt(process.env.COMPILE_SDK || '35', 10) || 35);
const targetSdk = String(parseInt(process.env.TARGET_SDK || compileSdk, 10) || 35);

// ── 0) 앱 아이콘 ─────────────────────────────────────────────
// store/app_icon_512.png 에서 만든 런처 아이콘 세트(android-res/)를 res/ 에 그대로 덮어쓴다.
//   · mipmap-{m,h,x,xx,xxx}dpi/ic_launcher.png · ic_launcher_round.png · ic_launcher_foreground.png
//   · mipmap-anydpi-v26/ic_launcher.xml · ic_launcher_round.xml  (@color/ic_launcher_background + @mipmap/ic_launcher_foreground)
//   · values/ic_launcher_background.xml
const resDir = path.join(android, 'app', 'src', 'main', 'res');
const iconSrc = path.join(root, 'android-res');

function copyTree(from, to) {
  let n = 0;
  for (const entry of fs.readdirSync(from, { withFileTypes: true })) {
    const src = path.join(from, entry.name);
    const dst = path.join(to, entry.name);
    if (entry.isDirectory()) {
      fs.mkdirSync(dst, { recursive: true });
      n += copyTree(src, dst);
    } else {
      fs.copyFileSync(src, dst);
      n++;
    }
  }
  return n;
}

if (fs.existsSync(iconSrc)) {
  const count = copyTree(iconSrc, resDir);
  console.log('✓ 앱 아이콘 — android-res/ → res/ (' + count + '개 파일: mipmap 5종 + anydpi-v26 + values)');
} else {
  console.warn('! android-res/ 가 없습니다 — Capacitor 기본 아이콘이 그대로 들어갑니다');
}

// ── 1) SDK 버전 ───────────────────────────────────────────────
const varsPath = path.join(android, 'variables.gradle');
if (fs.existsSync(varsPath)) {
  let v = fs.readFileSync(varsPath, 'utf8');
  v = v.replace(/compileSdkVersion\s*=\s*\d+/, 'compileSdkVersion = ' + compileSdk);
  v = v.replace(/targetSdkVersion\s*=\s*\d+/, 'targetSdkVersion = ' + targetSdk);
  fs.writeFileSync(varsPath, v);
  console.log('✓ variables.gradle — compileSdk', compileSdk, '· targetSdk', targetSdk);
}

// ── 2) 버전 · 4) 서명 ─────────────────────────────────────────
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
    // 🔐 keystore 파일이 실제로 쓰였는지 확인한다 — 파일이 없으면 signReleaseBundle 이
    //    NullPointerException 으로 죽는다 (원인 파악이 어려워지므로 여기서 즉시 실패)
    const stat = fs.statSync(ksPath);
    const head = fs.readFileSync(ksPath).slice(0, 4);
    if (stat.size < 1024 || head.toString('binary') === 'PK\x03\x04') {
      console.error('✗ 업로드 키스토어가 비정상입니다 (' + stat.size + ' bytes) — ANDROID_KEYSTORE_BASE64 를 확인하세요');
      process.exit(1);
    }
    console.log('✓ 업로드 키스토어 복원 — android/cheonha-upload.jks (' + stat.size + ' bytes)');
    // 🔐 :app:signReleaseBundle NullPointerException 방지
    //   · signReleaseBundle(= AAB 서명)은 keyPassword 가 null 이면 죽는다 — 키 비밀번호도 반드시 env 로 넣는다
    //   · v1(JAR) 서명이 꺼진 AGP 도 AAB 서명에 쓰는 ApkSigner 경로에서 keyAlias/keyPassword 를 요구한다
    //   · 스토어용 v1.0 AAB 는 v1 서명이 없어도 Play 가 받지만, 자체 설치/verify 를 위해 v1 도 켠다
    block += '    signingConfigs {\n        release {\n';
    block += '            storeFile file("' + ksPath.replace(/\\/g, '/') + '")\n';
    block += '            storePassword System.getenv("ANDROID_KEYSTORE_PASSWORD")\n';
    block += '            storeType "PKCS12"\n';
    block += '            keyAlias System.getenv("ANDROID_KEY_ALIAS")\n';
    block += '            keyPassword System.getenv("ANDROID_KEYSTORE_PASSWORD")\n';
    block += '            enableV2Signing true\n';
    block += '            enableV3Signing true\n';
    block += '        }\n    }\n';
    block += '    buildTypes {\n        release {\n            signingConfig signingConfigs.release\n        }\n    }\n';
    // 🔐 AAB 서명은 CI 의 jarsigner 폴백이 맡는다(Gradle signReleaseBundle NPE 회피) —
    //    bundleRelease 는 unsigned AAB 를 남기고, APK(release) 는 여전히 업로드 키로 서명된다.
    //    signReleaseBundle 은 afterEvaluate 이후에 만들어지므로 tasks.whenTaskAdded 로 처리한다.
  } else {
    block += '    buildTypes {\n        release {\n            // 업로드 키가 없으면 디버그 키로 서명한다(설치·테스트용)\n            signingConfig signingConfigs.debug\n        }\n    }\n';
  }
  block += '}\n// === /CHEONHA CI SIGNING ===\n';
  g += block;
}
fs.writeFileSync(gradlePath, g);
console.log('✓ app/build.gradle — versionCode', versionCode, '· versionName', versionName,
  '· 서명', haveKey ? '업로드 키' : '디버그 키(테스트용)');

// ── 5) applicationId 확인 ────────────────────────────────────
if (!g.includes('com.reako.cheonha')) {
  console.warn('! applicationId 가 com.reako.cheonha 가 아닙니다 — capacitor.config.json 의 appId 를 확인하세요');
}

// ── 6) 🔐 구글 로그인 딥링크 (com.reako.cheonha://auth-callback) ─────────
//   구글은 WebView 안의 OAuth 를 막는다(disallowed_useragent) → 크롬 커스텀탭
//   (@capacitor/browser)으로 인증하고, 이 스킴으로 앱이 다시 열린다.
//   AndroidManifest 의 MainActivity 에 intent-filter 를 넣어 준다.
const manifestPath = path.join(android, 'app', 'src', 'main', 'AndroidManifest.xml');
if (fs.existsSync(manifestPath)) {
  let mf = fs.readFileSync(manifestPath, 'utf8');
  const scheme = 'com.reako.cheonha';
  const bit = 'android:scheme="' + scheme + '" android:host="auth-callback"';
  if (!mf.includes(bit)) {
    const filter = '\n            <intent-filter android:autoVerify="false">\n' +
      '                <action android:name="android.intent.action.VIEW" />\n' +
      '                <category android:name="android.intent.category.DEFAULT" />\n' +
      '                <category android:name="android.intent.category.BROWSABLE" />\n' +
      '                <data ' + bit + ' />\n' +
      '            </intent-filter>';
    // MainActivity 의 </activity> 바로 앞에 넣는다 (LAUNCHER 필터 뒤)
    const actClose = mf.indexOf('</activity>');
    if (actClose > 0) {
      mf = mf.slice(0, actClose) + filter + '\n        ' + mf.slice(actClose);
      fs.writeFileSync(manifestPath, mf);
      console.log('✓ AndroidManifest — 딥링크 추가 ' + scheme + '://auth-callback');
    } else {
      console.warn('! AndroidManifest 에서 </activity> 를 찾지 못했습니다 — 딥링크를 넣지 못했습니다');
    }
  } else {
    console.log('✓ AndroidManifest — 딥링크 이미 있음 ' + scheme + '://auth-callback');
  }
} else {
  console.warn('! AndroidManifest.xml 이 없습니다 — 구글 로그인 딥링크를 넣지 못했습니다');
}
