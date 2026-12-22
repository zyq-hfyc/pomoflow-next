# PomoFlow 生产部署物料清单(BOM)

> 2026-12-22 物料化批制备的权威清单;操作手册 =
> [docs/deploy-tencent-cloud.md](../docs/deploy-tencent-cloud.md)(§4.3 起已
> 全部改为消费本清单物料)。部署机流程:**对照本清单打勾 → 按手册逐章执行**。
> 物料三类:**仓库内**(git clone 自动到位)、**实物包**(仓库外,云盘/U 盘
> 传输)、**秘密**(密码管理器/明文文件,永不入仓)。

## A. 服务器侧已完成项(手册 §0–§2 ✅ 2026-12-22)

| 项 | 状态 |
| --- | --- |
| 安全组 22/80/443 放行 | ✅ 已实测(5432/8080/8090 不开) |
| SSH 通道(119.29.172.134) | ✅ |
| 系统确认 + 基础工具 + swap + Rust 工具链 | ✅ §1 |
| PostgreSQL + pomoflow 库/账号 | ✅ §2(PG 密码已抄密码管理器) |

## B. 仓库内物料(随手册 §3.1 `git clone` 自动到位 /opt/pomoflow-next)

| 物料 | 路径 | 消费点 |
| --- | --- | --- |
| sync-server 源码(含 crates/core) | `services/sync-server` + `crates/core` | §3.3 服务器编译 |
| sync-server env 模板(SMTP 注释态预置) | `deploy/pomoflow.env.template` | §4.3 |
| systemd unit ×3 | `deploy/systemd/{sync-server,admin-bff,casdoor}.service` | §5 / §7.5 / §7.6 |
| Caddyfile(idp 注释块预置) | `deploy/Caddyfile` | §6.2 |
| admin-bff env 模板(含 RELEASE_DOWNLOAD_BASE_URL 修复) | `deploy/admin-bff.env.template` | §7.4 |
| Casdoor app.conf 模板(五坑行内注释) | `deploy/casdoor-app.conf.template` | §7.6 |
| 备份脚本 + cron(systemd 形态,7 天滚动) | `deploy/backup.sh` + `deploy/cron.d/pomoflow-backup` | §9 |
| 首发脚本(**12-22 修订**:工件+.sig 对齐 CI) | `services/sync-server/deploy/first-release.sh` | §11 收尾① |

> ⚠️ 白天机 12-22 上午曾制 `D:\pomoflow-transfer\pomoflow-server-src.tgz`
> (源码离线包)—— **已过期勿用,建议删除**:不含当晚更新链修复(c6e743b)
> 与 deploy/ 物料,拿它部署会编出带 bug 的 sync-server。仓库 PUBLIC,默认
> 方式 A 服务器直接 clone;真需离线包(服务器连不上 GitHub)时,先
> `git pull` 到最新 main 再按手册 §3.2 现场 `git archive` 重制。
>
> 已退役旧物料(**勿用**):`services/sync-server/deploy/` 下的
> `docker-compose.prod.yml` / `nginx-pomoflow.conf` / `backup.sh`(docker 形态),
> `docs/腾讯云部署runbook.md`(头部已注退役)。

## C. 实物物料包(仓库外)`D:\SoftWareInstall\deploy-bundle-v0.2.1\`

> yongc 机 2026-12-22 从 main 制备;经**云盘/U 盘**传到部署机,到位后先
> `sha256sum -c sha256sums.txt` 核对完整性(包内含 MANIFEST.txt)。

| 文件 | 大小 | 用途 | 窗口 |
| --- | --- | --- | --- |
| `website-dist.tar.gz` | 22.4 MB | 官网 dist(含 699c00c 联系邮箱修复) | 1 · §7.1 |
| `admin-dist.tar.gz` | 0.9 MB | 后管静态壳(Caddy root 目录窗口 1 必须存在) | 1 建议顺手 · §7.2 |
| `bin/admin-bff` | 24.8 MB | BFF linux/amd64 静态 ELF(go1.26.12 交叉编译,CGO off) | 2 · §7.3 |
| `casdoor_Linux_x86_64.tar.gz` | 41.9 MB | Casdoor v4.38.0(sha256 对照官方 checksums 已核验) | 2 · §7.6 |
| `release-artifacts/` 七件套 | ≈218 MB | v0.2.1 首发入库(first-release.sh 直接消费) | 1 · 收尾① |

七件套明细(命名 = first-release.sh 约定 = release.yml CI 入库工件集):

```text
PomoFlow_0.2.1_x64-setup.exe        + .sig   (windows,24.7 MB)
PomoFlow_0.2.1_amd64.AppImage       + .sig   (linux,106.5 MB)
PomoFlow_aarch64.app.tar.gz         + .sig   (mac,26.4 MB;tauri 产物名不含版本号)
PomoFlow_0.2.1-android.apk                   (android,60.5 MB,无 sig)
```

> GitHub v0.2.1 草稿另有 8 件(msi/deb/rpm/dmg/latest.json/多余 sig)—— 留在
> GitHub 供直接下载,**不入服务器**;服务器分发面只认上面七件套。

## D. 秘密物料(永不入仓/入包;密码管理器传送,勿走网盘明文)

| 秘密 | 位置 | 用途 |
| --- | --- | --- |
| `INTERNAL_SERVICE_TOKEN`(预生成) | yongc 机 `D:\SoftWareInstall\aDrive_download\pomoflow-keys\internal-service-token.txt`;GitHub secret 已同值 | pomoflow.env 第 4 项 + admin-bff.env;⚠️ **勿现场重新生成**(CI 入库会 401) |
| PG 密码 | 密码管理器(§2.2 完成时已抄) | 两份 env 的 DATABASE_URL |
| SYNC_TOKEN / JWT_SECRET / CODE_PEPPER / SYNC_USER_ID | 部署时服务器现场生成(手册 §4.2)+ 抄录 | pomoflow.env |
| QQ SMTP 授权码 | **当前唯一缺口** —— QQ 邮箱网页版 设置→账号→开启 POP3/SMTP 生成(2 分钟) | §5.1 SMTP_PASS |
| Tauri 签名私钥 | GitHub secret + yongc 机 `C:\Users\yongc\.tauri\pomoflow.key` | 仅 CI;**服务器不需要** |
| Android keystore 三件套 | GitHub secret + `pomoflow-keys\` | 仅 CI;**服务器不需要** |
| 窗口 2:casdoor 库密码 / initAdminPassword / clientId / clientSecret / BOOTSTRAP_SUBJECT | 部署时现场生成 + 抄录(手册 §7.6) | casdoor app.conf + admin-bff.env |

## E. 外部依赖状态

| 依赖 | 状态 |
| --- | --- |
| DNS A 记录 `pomoflow` / `pf-backend` | ✅ 生效(12-21 实测) |
| DNS A 记录 `idp` | × 窗口 2 前置(可提前顺手加,§7.6 步骤 1) |
| ICP 备案 | ✅ 12-12 通过 |
| 公安备案 | × 网站上线后办理,≤ 约 2027-01-11 |
| GitHub Actions secrets 五项 | ✅ 12-21 配齐(§10) |
| v0.2.1 草稿 Release(15 工件) | ✅ run 50855045110 四腿全绿 |
| HTTPS 证书 | 无需物料 —— Caddy + Let's Encrypt 自动签发/续期(§6.2) |

## F. 窗口分工速查

- **窗口 1(基础部署,进行中)**:A 已就绪 → §3 clone(带上 B)→ §4 秘密 +
  env 模板 → §5 systemd → §5.1 SMTP(等授权码)→ §6 Caddy → §7.1 官网 +
  §7.2 静态壳 → §8 管理面验证 → §9 备份 → 收尾三连(C 七件套入库 publish)
- **窗口 2(后管 + IdP)**:§7.6 Casdoor(含 idp A 记录)→ §7.3 BFF 二进制 →
  §7.4 env 六件套 → §7.5 systemd → §6.2 取消 idp 注释 → §6.3 全量冒烟 →
  后管登录 bootstrap 首登验证
