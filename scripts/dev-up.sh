#!/usr/bin/env bash
# PomoFlow 本地联调一键启动(2026-11-24):sync-server + admin-bff + admin UI + website。
#
# 前置:
#   1. 本机 PostgreSQL 已启动(5432 监听;Windows: services.msc 启动 postgresql-x64-xx)
#   2. 本机有 go 工具链(admin-bff)与 node(admin/website)
#   3. 本地 PG 里已建 pomoflow 库 + pomoflow 用户(没有见 README「本地开发」节)
#
# 用法:bash scripts/dev-up.sh        # Ctrl+C 全部停止;停不干净再手动杀 node/go
# 日志:仓库根目录 .dev-*.log;端口冲突时先杀残留实例(vite/go run)再重跑。

set -uo pipefail
cd "$(dirname "$0")/.."

# dev 三元组/密钥(仅本地联调值,与 sync-server README「本地开发」节一致;
# SYNC_USER_ID 用占位 UUID —— 桌面端联调同步时换成桌面端「数据同步→用户 ID」的值)
export DATABASE_URL=postgres://pomoflow:pomoflow-dev@127.0.0.1:5432/pomoflow
export SYNC_TOKEN=dev
export SYNC_USER_ID=11111111-1111-4111-8111-111111111111
export JWT_SECRET=dev-jwt-secret
export CODE_PEPPER=dev-pepper
# 管理面令牌:sync-server 与 admin-bff 必须同值
export INTERNAL_SERVICE_TOKEN=dev-internal-token
export RELEASE_FILES_DIR="$(pwd)/.dev-release-files"
mkdir -p "$RELEASE_FILES_DIR"

cleanup() {
  echo
  echo "停止全部服务…(Windows 下 go run/npm 的孙进程可能残留,必要时手动杀)"
  kill 0 2>/dev/null || true
}
trap cleanup EXIT INT TERM

echo "[1/4] sync-server  → http://127.0.0.1:8080  (日志 .dev-sync-server.log)"
cargo run -p sync-server > .dev-sync-server.log 2>&1 &

echo "[2/4] admin-bff    → http://127.0.0.1:8090  (日志 .dev-admin-bff.log)"
(
  cd services/admin-bff
  export ADMIN_DEV_FAKE_LOGIN=true ADMIN_COOKIE_SECURE=false
  export ADMIN_PUBLIC_URL=http://localhost:5173
  export DATABASE_URL INTERNAL_SERVICE_TOKEN
  go run ./cmd/admin-bff > ../../.dev-admin-bff.log 2>&1
) &

echo "[3/4] admin UI     → http://localhost:5173  (日志 .dev-admin-ui.log)"
(
  cd apps/admin
  npm run dev > ../../.dev-admin-ui.log 2>&1
) &

echo "[4/4] website      → http://localhost:5174  (日志 .dev-website.log)"
(
  cd apps/website
  npm run dev > ../../.dev-website.log 2>&1
) &

echo
echo "全部已启动。入口:"
echo "  官网     http://localhost:5174"
echo "  后管     http://localhost:5173  (登录:浏览器开 /api/auth/dev-login?role=emergency_admin)"
echo "日志:tail -f .dev-sync-server.log / .dev-admin-bff.log / .dev-admin-ui.log / .dev-website.log"
echo
wait
