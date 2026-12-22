#!/usr/bin/env bash
# PomoFlow 本地 OIDC 联调栈(2026-12-22 首通):portable PG + Casdoor IdP +
# sync-server + admin-bff(真 OIDC,非假登录)+ admin UI。
#
# 与 dev-up.sh 的关系:dev-up.sh = 假登录默认联调流(不动);本脚本 = 真 OIDC
# 全链(登录走 Casdoor、bootstrap 引导超管、审计落库)。
#
# 前置(本机一次性已装好,全部仓库外绿色版):
#   1. portable PG 16.10:D:\SoftWareInstall\pgsql-portable\(pgdata 已 initdb;
#      库/角色:casdoor 与 pomoflow,dev 密码 *-dev)
#   2. Casdoor v4.38.0:D:\SoftWareInstall\casdoor\(conf/app.conf 已配:
#      postgres URL 式 DSN + origin=http://localhost:8000 + initAdminPassword;
#      组织 pomoflow / 应用 pomoflow-admin / 用户 pfadmin 已建)
#      本地凭据(仅本机、绝不入仓/上云盘):同目录 LOCAL-ADMIN-PASSWORD.txt、
#      LOCAL-OIDC-CLIENT.txt(clientId/secret/pfadmin 密码/sub/issuer/redirect)
#   3. portable Go 1.26.12:D:\SoftWareInstall\go-portable\go
#
# 坑位实录(改 conf 前重读):dataSourceName 必须 URL 式(带引号空格式会
# panic dbname is empty);origin 不配则 discovery 指向 7001;应用登录方式
# 须手动勾 Password(克隆应用会丢);回跳 URL 无 /oidc 段。
#
# 用法:bash scripts/dev-up-oidc.sh
# 停止:Ctrl+C 停本脚本拉起的进程;PG/Casdoor 为 detach 常驻,停止用
#   taskkill /PID <netstat -ano | grep ":5432 或 :8000 的 PID>" /F

set -uo pipefail
cd "$(dirname "$0")/.."

PGBIN=/d/SoftWareInstall/pgsql-portable/pgsql/bin
CASDOOR=/d/SoftWareInstall/casdoor
KEYS=$CASDOOR/LOCAL-OIDC-CLIENT.txt
export PATH="/d/SoftWareInstall/go-portable/go/bin:$PATH"
export GOPROXY=https://goproxy.cn,direct

wait_listen() { # $1=port $2=tries
  for _ in $(seq 1 "$2"); do netstat -ano | grep -q ":$1.*LISTENING" && return 0; sleep 1; done
  return 1
}

if wait_listen 5432 1; then
  echo "[1/5] PG 已在跑,跳过"
else
  echo "[1/5] 启动 portable PG → 127.0.0.1:5432"
  (cd /d/SoftWareInstall/pgsql-portable && cmd.exe /c "pgsql\bin\postgres.exe -D pgdata -p 5432 -c listen_addresses=127.0.0.1" > pg-stdout.log 2>&1 &)
  wait_listen 5432 30 || { echo "PG 起不来,查 pg-stdout.log"; exit 1; }
fi

if wait_listen 8000 1; then
  echo "[2/5] Casdoor 已在跑,跳过"
else
  echo "[2/5] 启动 Casdoor → 127.0.0.1:8000(issuer=http://localhost:8000)"
  (cd "$CASDOOR" && cmd.exe /c '.\casdoor.exe' > casdoor-local.log 2>&1 &)
  wait_listen 8000 40 || { echo "Casdoor 起不来,查 casdoor-local.log"; exit 1; }
fi

cleanup() { echo; echo "停止本脚本拉起的进程…"; kill 0 2>/dev/null || true; }
trap cleanup EXIT INT TERM

echo "[3/5] sync-server → 127.0.0.1:8080(失败不阻断:登录链不依赖它,仅看板/业务页需要)"
cargo run -p sync-server > .dev-sync-server.log 2>&1 &

echo "[4/5] admin-bff(真 OIDC)→ 127.0.0.1:8090"
(
  cd services/admin-bff
  CID=$(grep '^clientId=' "$KEYS" | cut -d= -f2-)
  CSEC=$(grep '^clientSecret=' "$KEYS" | cut -d= -f2-)
  SUB=$(grep '^pfadminSub=' "$KEYS" | cut -d= -f2-)
  export DATABASE_URL='postgres://pomoflow:pomoflow-dev@127.0.0.1:5432/pomoflow' \
    ADMIN_OIDC_ISSUER='http://localhost:8000' \
    ADMIN_OIDC_CLIENT_ID="$CID" ADMIN_OIDC_CLIENT_SECRET="$CSEC" \
    ADMIN_OIDC_REDIRECT_URL='http://localhost:8090/api/auth/callback' \
    ADMIN_PUBLIC_URL='http://localhost:5173' \
    ADMIN_COOKIE_SECURE=false \
    ADMIN_BOOTSTRAP_SUBJECT="$SUB" ADMIN_BOOTSTRAP_DISPLAY_NAME='PomoFlow Admin' \
    INTERNAL_SERVICE_TOKEN=dev-internal-token
  # 注意:不设 ADMIN_DEV_FAKE_LOGIN(真 OIDC 模式);bootstrap 为一次性窗口,
  # 首次登录成功后即关闭,后续登录走 admin_users 既有角色
  go run ./cmd/admin-bff
) > .dev-admin-bff.log 2>&1 &

echo "[5/5] admin UI → http://localhost:5173(vite 绑 ::1,用 localhost 访问)"
( cd apps/admin && npm run dev ) > .dev-admin-ui.log 2>&1 &

echo
echo "栈已起:5173(UI,登录走 Casdoor 8000)/ 8090(BFF)/ 8080(sync)/ 5432(PG)"
echo "登录用户:pfadmin / 密码见 $KEYS 的 pfadminPassword 行(本地 dev 值)"
echo "Ctrl+C 停 go/node;PG 与 Casdoor 常驻需手动 taskkill(见头注释)"
wait
