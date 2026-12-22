#!/usr/bin/env bash
# 首版发布脚本 —— 无 admin-bff 期的手动发布通道:建版本 → 传安装包 → publish。
# 管理面 /internal/* 不经 Caddy 暴露公网,**在服务器上对本机回环执行**:
#   ln -sf /opt/pomoflow/pomoflow.env /opt/pomoflow-next/services/sync-server/.env  # 一次性
#   cd /opt/pomoflow-next/services/sync-server/deploy && ./first-release.sh <版本号> <安装包目录>
# (admin-bff 上云后本脚本退役,发布走后台页面)
#
# 安装包目录命名约定(2026-12-22 修订:与 release.yml CI 入库工件集**完全对齐**;
# 缺哪个平台跳哪个,至少一个;桌面三平台工件+.sig 必须成对,缺 sig 跳过该平台):
#   windows: PomoFlow_<版本>_x64-setup.exe   + 同名 .sig   (NSIS)
#   linux  : PomoFlow_<版本>_amd64.AppImage  + 同名 .sig
#   mac    : PomoFlow_aarch64.app.tar.gz     + 同名 .sig   (tauri 产物名不含版本号)
#   android: PomoFlow_<版本>-android.apk                    (无 sig)
# 安装包目录用 `gh release download v<版本> -D <目录>` 从 GitHub Release 拉取即可
# (工件命名与本约定一致;.sig 为 tauri 的 base64 单行形态,服务端两种形态
#  都接受并统一按 base64 归一化入库,见 release_handlers.rs)。
#
# ⚠️ 为什么必须带 .sig:更新清单端点 /api/public/update-manifest/{target} 只认
# 有签名的条目 —— 无 sig 入库的桌面工件「装得上、但永远收不到应用内更新」,
# 且与 CI 通道产物不一致(旧版脚本传 deb/dmg 无 sig,已废弃该行为)。
#
# 验证:curl -sS https://pomoflow.szdcxd.com.cn/api/public/releases/latest 应见本版本。
set -euo pipefail

VERSION="${1:?用法: first-release.sh <版本号> <安装包目录>}"
SRC_DIR="${2:?用法: first-release.sh <版本号> <安装包目录>}"
BASE="${BASE:-http://127.0.0.1:8080}"

DEPLOY_DIR="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="$(dirname "$DEPLOY_DIR")/.env"
[ -f "$ENV_FILE" ] || { echo "找不到 $ENV_FILE(生产:ln -sf /opt/pomoflow/pomoflow.env 到该路径)"; exit 1; }
TOKEN="$(grep -E '^INTERNAL_SERVICE_TOKEN=' "$ENV_FILE" | head -1 | cut -d= -f2-)"
[ -n "$TOKEN" ] || { echo ".env 缺 INTERNAL_SERVICE_TOKEN"; exit 1; }
AUTH="Authorization: Bearer $TOKEN"

command -v jq >/dev/null || { echo "需要 jq: sudo apt install jq"; exit 1; }
[ -d "$SRC_DIR" ] || { echo "安装包目录不存在: $SRC_DIR"; exit 1; }

echo "== 建版本 $VERSION =="
CREATE_RESP="$(curl -sf -X POST "$BASE/internal/releases" -H "$AUTH" \
  -H 'Content-Type: application/json' \
  -d "{\"version\":\"$VERSION\",\"notes\":\"PomoFlow $VERSION\"}")" || {
  echo "建版本失败(版本号已存在?)—— 列表现状:"
  curl -sf "$BASE/internal/releases" -H "$AUTH" | jq '.items[].version'
  exit 1
}
RID="$(printf '%s' "$CREATE_RESP" | jq -r .id)"
echo "release id: $RID"

# upload <本地文件名> <平台> [sig文件名] —— 4xx/5xx 直接终止(set -e),错误体透出
upload() {
  local f="$1" p="$2" sig="${3:-}" path="$SRC_DIR/$1" asset_id
  if [ ! -f "$path" ]; then
    echo "-- 跳过 $p(缺 $f)"
    return 0
  fi
  if [ -n "$sig" ] && [ ! -f "$SRC_DIR/$sig" ]; then
    echo "-- 跳过 $p(缺 $sig;更新清单只认有签名条目,宁缺勿滥)"
    return 0
  fi
  echo "-- 上传 $p: $f($(du -h "$path" | cut -f1))"
  asset_id=$(curl -sf -X POST --fail-with-body --data-binary "@$path" \
    "$BASE/internal/releases/$RID/assets?platform=$p&filename=$f" \
    -H "$AUTH" -H "Content-Type: application/octet-stream" | jq -r '.id // empty')
  [ -n "$asset_id" ] || { echo "上传失败($f):响应无资产 id"; exit 1; }
  if [ -n "$sig" ]; then
    curl -sf -X POST --fail-with-body --data-binary "@$SRC_DIR/$sig" \
      "$BASE/internal/assets/$asset_id/sig" \
      -H "$AUTH" -H "Content-Type: text/plain" >/dev/null
    echo "   + 已补传签名 $sig"
  fi
}

upload "PomoFlow_${VERSION}_x64-setup.exe" windows "PomoFlow_${VERSION}_x64-setup.exe.sig"
upload "PomoFlow_${VERSION}_amd64.AppImage" linux "PomoFlow_${VERSION}_amd64.AppImage.sig"
upload "PomoFlow_aarch64.app.tar.gz" mac "PomoFlow_aarch64.app.tar.gz.sig"
upload "PomoFlow_${VERSION}-android.apk" android

echo "== publish =="
curl -sf -X POST "$BASE/internal/releases/$RID/publish" -H "$AUTH" >/dev/null
echo "完成:GET $BASE/api/public/releases/latest 应已包含 $VERSION"
