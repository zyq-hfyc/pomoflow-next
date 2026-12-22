# 统一认证系统(IdP)选型落地 —— Casdoor 本地联调 + 生产部署料

## Context

管理后台(admin-bff + apps/admin)代码已全部就绪,但登录依赖外部 OIDC IdP:
生产 fail-fast(ADMIN_OIDC_* 四项必填,config.go:77-86),本地只有
`ADMIN_DEV_FAKE_LOGIN` 假登录。清单既定决策「自建 IdP(Casdoor/Zitadel 候选)
+ 后管 §7.2–7.5 上线 = 下一个运维窗口」。用户白天在另一台机器做基础部署
(§0–§6+§7.1),今晚在 yongc 机把 IdP 选型定案 + 本地真 OIDC 全链路联调跑通 +
生产部署料写齐,**不碰服务器**,与白天部署互不干扰。

## 选型结论(ADR 摘要,详版落 pomoflow/docs/architecture.md)

**选 Casdoor v4.38.0**(pin 版本,校验 checksums.txt)。

约束驱动(约束 > 需求):

| 约束 | Casdoor | Zitadel |
|---|---|---|
| 服务器单 VM,内存可能仅 2G(手册 §0.3),已跑 PG+sync-server+Caddy | ~100-300MB,轻 | 明显更重(setup 流程 + 更多表) |
| 部署模式 = systemd 原生二进制 + 原生 PG(无 Docker/K8s) | 单 exe/tar + app.conf,同构 admin-bff 模式 | 可原生但 setup/start 两段式,复杂 |
| 用户规模 = 1~2 个管理员(C 端认证归 sync-server,不动) | 恰好够用 | 多租户/actions/机器用户 = 过度设计 |
| 本机 Windows 无 Docker 联调 | Windows_x86_64.zip 即开即用 | 有 windows tar.gz 但配置流程重 |
| admin-bff 需求面 = 标准 OIDC(discovery + code flow + client_secret + openid/profile + sub/name claims,oidc.go 已实现) | 满足 | 满足 |

弃选:Zitadel(功能超需求+资源重)、Keycloak(JVM 1GB+,非候选)、
Authentik(仅 Docker)、自研(用户已否决)。

## 执行步骤(全部本机,零服务器操作)

1. **计划双写**:本文件复制到 `docs/plans/`(memory 规约:计划入 git 永久保留)
2. **装 Casdoor**:下载 `casdoor_Windows_x86_64.zip`(v4.38.0)到仓库外
   `D:\SoftWareInstall\casdoor\`,核对 checksums.txt;不 commit 二进制
3. **本地 PG**:建 `casdoor` 库 + 专用用户(与 pomoflow 库隔离);app.conf 配
   postgres 驱动 + httpport=8000;首启后**立即改内置 admin/123 密码**,
   建 PomoFlow 管理员用户
4. **注册 OIDC 应用**:Casdoor 里建 application,redirect URI =
   `http://localhost:8090/api/auth/oidc/callback`(router.go:58 `/callback` +
   手册 §7.4 生产同构),记下 clientId/clientSecret/用户 sub(bootstrap 用)
5. **真 OIDC 联调栈**:sync-server(dev env)+ admin-bff(`ADMIN_DEV_FAKE_LOGIN`
   不设,`ADMIN_OIDC_ISSUER=http://localhost:8000` + 三项真值 +
   `ADMIN_BOOTSTRAP_SUBJECT=<sub>` + `ADMIN_COOKIE_SECURE=false` +
   `ADMIN_PUBLIC_URL=http://localhost:5173`)+ apps/admin dev(5173)
6. **浏览器 E2E**(chrome-devtools MCP,按 atomic-scripting 经验单脚本
   定位→操作→断言):未登录守卫 → /api/auth/login → Casdoor 登录页 → 回调
   → 会话建立 → 首个用户引导为 emergency_admin(bootstrap 窗口)→ RBAC 页面
   可见性 → 审计日志落库;二次登录验证 bootstrap 已关(ErrBootstrapClosed)
7. **可复现脚本**:新增 `scripts/dev-up-oidc.sh`(CASDOOR_DIR 环境变量指路径,
   头注释写前置;不动现有 dev-up.sh 假登录默认流)
8. **ADR 详版**:追加到 `../pomoflow/docs/architecture.md`(权威 ADR 源,
   CLAUDE.md 规约;跨仓库编辑,执行时若遇权限提示属预期)
9. **生产部署料**:`docs/deploy-tencent-cloud.md` 新增 **§7.6 Casdoor 生产部署**
   (Linux tar + systemd unit + PG casdoor 库 + app.conf origin 设
   `https://idp.szdcxd.com.cn` + Caddy 第三站点块反代 127.0.0.1:8000 +
   安全组不变(8000 只回环)+ 注册生产 client(redirect =
   `https://pf-backend.szdcxd.com.cn/api/auth/oidc/callback`)+ §7.4 env 填
   真值指引 + bootstrap 流程 + 改内置密码/client secret 保管红线);
   §6.2 DNS checklist 补第三条 A 记录 `idp`;§7 开头执行范围注记同步更新
10. **清单落账**:新批「12-22 深夜 · IdP 选型联调批」+ 接力清单追加:
    白天顺手项(可选)= DNSPod 加 `idp` A 记录;下个运维窗口 = 执行 §7.6 +
    §7.2–7.5 后管上线(路线 C 暂缓项闭环)
11. **提交推送**:验证全绿后按单一意图分提交(plan 批准即授权本批提交推送;
    Conventional Commits,无 attribution,与仓库惯例一致)

## 关键文件

- 读/联调:`services/admin-bff/internal/auth/oidc.go`(标准 go-oidc,预期零改动)、
  `internal/httpapi/auth_handlers.go`(bootstrap 逻辑)、`internal/config/config.go`
- 新增:`scripts/dev-up-oidc.sh`、`docs/plans/<本计划>.md`
- 修改:`docs/deploy-tencent-cloud.md`(§7.6/DNS/注记)、
  `../pomoflow/docs/architecture.md`(ADR)、`docs/协作任务清单.md`(落账)
- 预期不动:admin-bff Go 代码(若联调暴露 claim/流程缺口才小修 + 补测试)

## 验证

- `cd services/admin-bff && go build ./cmd/admin-bff && go test ./...` 保持绿
  (memory 规约:BFF 改动先本地 go build)
- E2E 断言链(步骤 6)全过 + 截图;审计日志含登录记录
- 回归:原 `scripts/dev-up.sh` 假登录流不受影响(脚本未改)
- push 后 CI 全仓门禁绿(本批不触 Rust/UI 源码,风险低)
- Casdoor 生产部署本身 = 下个运维窗口按 §7.6 执行(今晚交付的是「已本地
  验证过的操作手册」,不部署)

## 风险与对策

- Casdoor UI/配置随版本变化 → pin v4.38.0,runbook 写精确操作步骤
- claims 缺 name/preferred_username → oidc.go 已回落 sub,联调实测确认
- 本机 8000 端口冲突 → 冲突则 app.conf 换 8001 并同步 issuer
- 跨仓库编辑 architecture.md 可能触发权限提示 → 属预期,批准即可
- 联调产生的 client secret 为本地一次性值 → 生产部署时重新生成,不复用
