# 🏯 아시아 제왕전 — Android 빌드 패키지

PC 없이 **폰 + GitHub Actions** 만으로 설치용 `.apk` 와 Play 업로드용 `.aab` 를 뽑는 패키지입니다.

```
release-android/
  package.json                  Capacitor 프로젝트 (appId com.reako.cheonha)
  capacitor.config.json         앱 이름 "아시아 제왕전" · webDir www
  www/                          게임 웹 자산 (index.html + assets/) — 이미 채워져 있음
  scripts/sync-www.sh           mini-apps/three-kingdoms → www/ 동기화
  scripts/inject-supabase.js    빌드할 때 Supabase URL·anonKey 주입 (Secrets)
  scripts/setup-android.js      SDK 버전 · versionCode/Name · 서명 설정
  .github/workflows/build-android.yml   APK + AAB 자동 빌드
  .github/workflows/make-keystore.yml   업로드 키 1회 생성 (선택)
  supabase/schema.sql           Supabase 스키마 + RPC (app.py 와 같은 API)
  privacy.html                  개인정보처리방침 (한/영)
  STORE_LISTING.md              스토어 등록 문구 + 체크리스트
  store/                        아이콘 · 그래픽 이미지 사본
```

---

## 1. 폰만으로 APK/AAB 만들기 (5분)

1. **GitHub 에 저장소 만들기** — github.com → New repository (Private 권장). 이름 예: `cheonha-android`.
2. **이 폴더의 파일을 그대로 올리기** — 폰 브라우저에서 저장소 → *Add file → Upload files* 로
   `release-android` **안의 내용**(package.json, capacitor.config.json, www/, scripts/, .github/, supabase/, privacy.html …)을 올립니다.
   - `.github` 폴더가 함께 올라가야 Actions 가 나타납니다. 안 보이면 *Add file → Create new file* 로
     경로를 `.github/workflows/build-android.yml` 처럼 직접 입력해 붙여넣어도 됩니다.
3. **Actions 탭 → 🏯 Build Android APK · AAB → Run workflow** 실행 (또는 www/ 를 고쳐 main 에 푸시하면 자동 실행).
4. 12~20분 뒤 실행 결과 아래 **Artifacts** 에서 내려받기:
   - `cheonha-debug-apk` → `app-debug.apk` (폰에 바로 설치)
   - `cheonha-release-aab` → `app-release.aab` (Play Console 업로드용)

### APK 설치
내려받은 zip 을 풀고 `app-debug.apk` 를 탭 → "출처를 알 수 없는 앱 설치" 허용 → 설치.
(디버그 키로 서명되어 있어 바로 설치됩니다. Play 업로드에는 아래 업로드 키가 필요합니다.)

---

## 2. 업로드 키(서명) 만들기 — 처음 한 번

Play Console 은 **업로드 키**로 서명된 AAB 만 받습니다. 키가 없으면 빌드는 디버그 키로 서명되어
설치·테스트는 되지만 Play 업로드는 거부됩니다.

1. Actions 탭 → **🔑 업로드 키 생성 (1회)** → Run workflow
2. 끝나면 Artifacts 의 `cheonha-upload-key` 를 내려받아 압축을 풉니다.
   - `cheonha-upload.jks` — 키 파일 (**절대 잃어버리지 마세요**. 잃으면 같은 앱을 다시 올릴 수 없습니다)
   - `keystore-info.txt` — 비밀번호 · alias
3. 저장소 → Settings → Secrets and variables → **Actions** → New repository secret 로 4개 등록:

| Secret | 값 |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `keystore-info.txt` 안의 base64 문자열 전체 |
| `ANDROID_KEYSTORE_PASSWORD` | `keystore-info.txt` 의 storePassword |
| `ANDROID_KEY_ALIAS` | `cheonha` |
| `ANDROID_KEY_PASSWORD` | `keystore-info.txt` 의 keyPassword |

4. 보안을 위해 실행 기록(Actions run)과 Artifacts 를 삭제하고, 키 파일은 안전한 곳(비밀번호 관리자·클라우드 개인 폴더)에 보관하세요.

> 이후 빌드는 자동으로 업로드 키로 서명됩니다.

---

## 3. Supabase 연결 (계정 저장·채팅·팀플레이)

`app.py` 서버 없이도 계정·세이브·쿠폰·채팅·팀플레이가 동작하게 하려면 Supabase 를 씁니다.
설정하지 않으면 게임은 **게스트 모드**(기기 저장)로 그대로 동작합니다.

### 지금 쓰는 프로젝트 (2026-12-11 세팅)

| 항목 | 값 |
|---|---|
| 조직 | `Reako` (Free · Personal) |
| 프로젝트 | `asia-emperors` (`lrqffpnogeqozhypqfzk`) |
| 리전 | Northeast Asia (Seoul) · `ap-northeast-2` |
| Project URL | `https://lrqffpnogeqozhypqfzk.supabase.co` |
| 공개 키(publishable) | `sb_publishable_aPfjYF6i-Ffvkwgd6_p0_g_jA9pDQth` |
| DB 비밀번호 | 비서투 님 vault `CHEONHA_DB_PASSWORD` (코드·저장소에 넣지 않음) |

`www/index.html` 과 미니앱 원본에는 위 URL·공개 키가 이미 들어 있습니다.
**service_role / secret 키는 절대 클라이언트에 넣지 마세요.**

### 처음부터 만들 때

1. supabase.com 에서 새 프로젝트 만들기 (무료 플랜으로 시작 가능, 리전은 Seoul 권장)
2. **SQL Editor → New query** 에 `supabase/schema.sql` 전체를 붙여넣고 **RUN**
3. **Project Settings → API Keys** 에서 두 값을 복사
   - Project URL — `https://xxxx.supabase.co`
   - `anon` / `publishable` 공개 키
4. 저장소 → Settings → Secrets → Actions 에 등록

| Secret | 값 |
|---|---|
| `SUPABASE_URL` | Project URL |
| `SUPABASE_ANON_KEY` | anon / publishable 공개 키 |

### 스키마 메모

- `pgcrypto`(`crypt`·`gen_salt`·`gen_random_bytes`를 쓰는 `cheonha_register`·`cheonha_login`·`cheonha_issue_token`)는
  Supabase 처럼 확장이 `extensions` 스키마에 설치된 환경을 위해 `set search_path = public, extensions, pg_temp` 로 둡니다.
- 같은 이유로 `code` 지역변수는 `v_code` 로 이름을 바꿔 두었습니다(`team_rooms.code`·`coupons.code` 컬럼과 이름이 겹쳐
  `column reference "code" is ambiguous` 가 나던 문제).

### 미니앱 화면에서는

미니앱 화면은 외부 도메인 `fetch` 가 막혀 있어 Supabase 에 닿지 못합니다.
그래서 `authCall()` 은 Supabase 호출이 **네트워크 실패(status 0)** 로 돌아오면 자동으로 `api/*`(app.py)로 한 번 더 시도합니다.
안드로이드 앱(WebView)은 네트워크가 열려 있어 Supabase 로 바로 붙습니다.

빌드할 때 `scripts/inject-supabase.js` 가 `www/index.html` 의

```js
window.CHEONHA_SUPABASE_CONFIG = window.CHEONHA_SUPABASE_CONFIG || { url: '', anonKey: '' };
```

를 실제 값으로 바꿔 넣습니다. (직접 고쳐도 됩니다 — 같은 줄입니다.)

---

## 3-1. 🔐 Google 로그인 (게스트 데이터 이어받기)

게임 로그인 창의 **Google로 계속하기** 로 구글 계정에 게임 진행(금화·은화·영구 소장 영웅)을 저장한다.
처음 로그인할 때 기기에 있던 게스트 데이터를 계정으로 올린다(체크박스로 끌 수 있음).

| 항목 | 값 |
|---|---|
| Google Cloud 프로젝트 | `asia-emperors` |
| OAuth 클라이언트(웹) | `1051332428613-q4inr57q6m0ljo5u3kuu5ivs5p7pjse3.apps.googleusercontent.com` |
| 승인된 리디렉션 URI | `https://lrqffpnogeqozhypqfzk.supabase.co/auth/v1/callback` |
| 승인된 JS 원본 | `https://lrqffpnogeqozhypqfzk.supabase.co`, `https://jjhjungjihoon.github.io` |
| 클라이언트 보안 비밀번호 | Google Cloud 콘솔에서만 확인 (저장소·코드에 넣지 않음) → Supabase Auth → Providers → Google 에 입력 |

### 흐름

- **웹** : `…/auth/v1/authorize?provider=google&redirect_to=<현재 페이지>` 로 이동 → 돌아온 주소의
  `#access_token` 을 읽어 `cheonha_rpc_google_login` RPC 호출 → 게임 세션 토큰 발급.
- **APK** : 구글은 WebView 안의 OAuth 를 막는다(`disallowed_useragent`) → `@capacitor/browser`(크롬 커스텀탭)로
  열고 `redirect_to=com.reako.cheonha://auth-callback` 으로 돌아온다. `@capacitor/app` 의 `appUrlOpen` 이
  딥링크를 받아 커스텀탭을 닫고 같은 RPC 를 호출한다. 딥링크 intent-filter 는
  `scripts/setup-android.js` 가 `AndroidManifest.xml` 에 넣는다(빌드 때마다 새로 생성되는 android/ 라서).

### DB

- `public.users.google_sub` = Supabase `auth.users.id`. 구글 계정 1개 = 게임 계정 1개.
- `public.cheonha_rpc_google_login(p_initial_meta jsonb)` — `auth.uid()` 로 구글 사용자를 확인하고,
  계정을 찾거나 만들고(신규면 `p_initial_meta` 로 게스트 데이터 이어받기) `public.sessions` 토큰을 발급.
  이미 있는데 아직 서버 진행이 없는 계정이면 `p_initial_meta` 를 한 번 받아 준다.
- 적용: `supabase/schema.sql` 전체(신규) 또는 `supabase/google_auth.sql` 만(기존 DB).

### Supabase 설정

1. **Authentication → Providers → Google** 사용 설정 + Client ID / Secret 저장
2. **Authentication → URL Configuration**
   - Site URL : `https://jjhjungjihoon.github.io/asia-emperors/`
   - Redirect URLs : `https://jjhjungjihoon.github.io/asia-emperors/**`, `com.reako.cheonha://auth-callback`,
     `https://localhost/**`, `http://localhost/**`

## 4. 게임을 새로 올릴 때

이 저장소에 `mini-apps/three-kingdoms` 가 함께 있으면 `scripts/sync-www.sh` 가 자동으로 최신 빌드를 복사합니다.
저장소에 게임 원본이 없다면:

- 미니앱에서 받은 최신 `index.html` 과 `assets/` 를 `www/` 에 덮어쓰고 커밋 → Actions 가 다시 빌드합니다.

---

## 5. 로컬(워크스페이스)에서 빌드

```bash
cd release-android
npm install
npm run sync             # ../mini-apps/three-kingdoms → www
npm run add:android      # 최초 1회 (npx cap add android)
npm run prepare:android  # 버전 · 서명 설정
npm run sync:android
npm run build:debug      # android/app/build/outputs/apk/debug/app-debug.apk
npm run build:release    # android/app/build/outputs/bundle/release/app-release.aab
```

필요: Node 20+, JDK 21, Android SDK (platforms;android-35).

---

## 6. Play 등록

`STORE_LISTING.md` 에 제목·짧은 설명·전체 설명(한/영)·태그·데이터 안전 작성 요령·체크리스트가 있습니다.
아이콘과 그래픽 이미지는 `store/` 에 있습니다.

출시 전 반드시:
- `privacy.html` 의 연락처(`lubme486@naver.com`)가 맞는지 확인
- `privacy.html` 을 공개 URL(GitHub Pages 등)에 올리고 그 주소를 Play Console 에 등록

---

## 7. 참고

- 앱 ID `com.reako.cheonha` — 한 번 출시하면 바꿀 수 없습니다. 바꾸려면 `capacitor.config.json` 과
  `android/app/build.gradle` 의 `applicationId` 를 함께 고쳐야 합니다(출시 전에만).
- `targetSdk` 는 `scripts/setup-android.js` 의 기본값 35 입니다. Play 요구가 올라가면
  `TARGET_SDK` 환경변수나 그 기본값만 바꾸면 됩니다.
- 앱은 인터넷이 없어도 싱글 플레이가 됩니다. 채팅·팀플레이·계정 저장만 네트워크를 씁니다.
