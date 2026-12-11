#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════
#  아시아 제왕전 — www/ 동기화
#
#  미니앱 원본(mini-apps/three-kingdoms: index.html + assets/)을
#  Capacitor 의 웹 루트(release-android/www)로 복사한다.
#
#  원본 위치를 찾는 순서
#    1) $CHEONHA_WEB_SRC (직접 지정)
#    2) ../mini-apps/three-kingdoms      (워크스페이스/모노레포)
#    3) ../../mini-apps/three-kingdoms   (저장소 루트가 mini-apps 의 부모일 때)
#    4) 원본이 없으면 : 이미 저장소에 들어 있는 www/ 를 그대로 쓴다
#       (폰에서 GitHub 에 올려 Actions 로 빌드하는 경우 = www/ 커밋본)
# ══════════════════════════════════════════════════════════════════
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$HERE/www"

candidates=(
  "${CHEONHA_WEB_SRC:-}"
  "$HERE/../mini-apps/three-kingdoms"
  "$HERE/../../mini-apps/three-kingdoms"
  "$HERE/../../../mini-apps/three-kingdoms"
)

SRC=""
for c in "${candidates[@]}"; do
  if [ -n "$c" ] && [ -f "$c/index.html" ]; then
    SRC="$(cd "$c" && pwd)"
    break
  fi
done

if [ -z "$SRC" ]; then
  if [ -f "$DEST/index.html" ]; then
    echo "· 원본을 찾지 못했습니다 — 저장소에 들어 있는 www/ 를 그대로 사용합니다."
    echo "  (게임을 새로 올리려면 mini-apps/three-kingdoms 를 이 저장소에 함께 두거나 www/ 를 갱신하세요)"
    exit 0
  fi
  echo "✗ 웹 원본(index.html)을 찾지 못했고 www/ 도 비어 있습니다." >&2
  echo "  CHEONHA_WEB_SRC=/경로/mini-apps/three-kingdoms 처럼 원본을 지정해 주세요." >&2
  exit 1
fi

echo "· 원본: $SRC"
echo "· 대상: $DEST"

mkdir -p "$DEST"
# index.html 만 지우고 다시 만든다(캐시된 옛 파일이 남지 않도록 assets 도 새로)
rm -f  "$DEST/index.html"
rm -rf "$DEST/assets"

cp "$SRC/index.html" "$DEST/index.html"
if [ -d "$SRC/assets" ]; then
  cp -R "$SRC/assets" "$DEST/assets"
fi
# app.py 는 안드로이드 앱에 넣지 않는다(웹 자산만). Supabase 를 쓰면 서버가 필요 없다.

BYTES=$(wc -c < "$DEST/index.html" | tr -d ' ')
ASSETS=$(find "$DEST/assets" -type f 2>/dev/null | wc -l | tr -d ' ')
echo "✓ www/ 동기화 완료 — index.html ${BYTES} bytes · assets ${ASSETS}개"
