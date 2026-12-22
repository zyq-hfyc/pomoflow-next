# PomoFlow 腾讯云部署 Runbook(手工敲命令版)

> 适用:公网 IP `119.29.172.134`;生产域名**已定稿(2026-12-20)**,主体域名
> `szdcxd.com.cn` ICP 备案通过(2026-12-12):官网 + 同步服务
> **`pomoflow.szdcxd.com.cn`**,后管 + 后台 API 服务 **`pf-backend.szdcxd.com.cn`**
> (同源挂载两公网域名,映射见 §6.2 域名表;历史上曾用 `119.29.172.134.nip.io`
> 过渡,已退役 —— 0.2.1 受管版尚未发布,无存量客户端,切换零迁移成本)。
> 写作日期:2026-11-23(域名版更新:2026-12-12)。本文是**操作手册**,每个代码块都可直接 SSH 进服务器后
> 原样粘贴执行;标 ⚠️ 的地方停下来看清再敲,标 🔖 的值要**当场抄进密码管理器**。

## 架构(部署完成后的样子)

```
                                ┌─> pomoflow.szdcxd.com.cn ─HTTP:8080─> sync-server ─> PostgreSQL:5432
互联网 ──HTTPS:443──> Caddy ────┤     (官网 dist 静态托管 + 同步/public API 同源)      ▲
                                │                                  /internal/*(服务间令牌)
                                └─> pf-backend.szdcxd.com.cn ──┬─ 静态 /opt/pomoflow/admin-dist(后管前端)
                                                               └─ /api/* ─HTTP:8090─> admin-bff ─┘(共库)
sync-server 另挂静态安装包卷 /opt/pomoflow/release-files(更新分发)
```

安全组只开 22 / 80 / 443;8080 / 8090 / 5432 **永远不暴露公网**(全部本机回环)。

---

## 0. 开始之前

### 0.1 腾讯云控制台:配置安全组(网页操作,不是命令)

控制台 → 轻量应用服务器/CVM → 防火墙(安全组)→ 添加规则:

| 端口 | 协议 | 来源 | 用途 |
|------|------|------|------|
| 22 | TCP | 先 0.0.0.0/0(部署完可收紧到你的常用 IP) | SSH |
| 80 | TCP | 0.0.0.0/0 | HTTP→HTTPS 跳转 + 证书签发验证 |
| 443 | TCP | 0.0.0.0/0 | HTTPS 业务入口 |

**不要开** 5432(PG)、8080(sync-server)—— 它们只接受本机连接。

### 0.2 SSH 登录

在你自己的电脑上:

```bash
ssh root@119.29.172.134
# 或 ubuntu@119.29.172.134(轻量服务器默认用户名常为 ubuntu)
```

下文所有命令默认你已登录服务器、以 root 操作;若用 ubuntu 用户,在需要权限的命令前加 `sudo`。

### 0.3 确认系统(首次必做)

```bash
cat /etc/os-release
free -h          # 看内存多大,决定 §1.2 的 swap 要不要做
```

本 runbook 以 **Ubuntu 22.04 / 24.04** 为准(Debian 同样适用)。
内存 **2G 及以下**必须做 §1.2 的 swap,否则后面编译 Rust 会因内存不足被杀。

---

## 1. 基础环境

### 1.1 系统更新 + 基础工具

```bash
apt update && apt upgrade -y
apt install -y curl git build-essential pkg-config libssl-dev uuid-runtime
```

### 1.2 加 2G swap(内存 ≤2G 才做;4G 以上跳过本节)

```bash
fallocate -l 2G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab    # 重启后仍生效
free -h                                            # Swap 一行应显示 2.0Gi
```

### 1.3 安装 Rust 工具链

```bash
curl https://sh.rustup.rs -sSf | sh -s -- -y --default-toolchain stable
source "$HOME/.cargo/env"
rustc --version    # 应输出 1.8x 以上
```

---

## 2. PostgreSQL

### 2.1 安装并启动

```bash
apt install -y postgresql
systemctl enable --now postgresql
ss -lntp | grep 5432     # 确认只监听 127.0.0.1:5432 —— 是则安全,若显示 0.0.0.0 立即停下排查
```

### 2.2 建专用账号和数据库

先想一个**数据库密码**(或让机器生成一个):

```bash
openssl rand -hex 24
```

🔖 **把输出的值抄进密码管理器,标记为「PG 密码」**。然后进 psql:

```bash
sudo -u postgres psql
```

在 psql 里执行(把 `<PG密码>` 换成刚才抄下的值):

```sql
CREATE USER pomoflow WITH PASSWORD '<PG密码>';
CREATE DATABASE pomoflow OWNER pomoflow;
\q
```

> 数据库表结构**不需要手动初始化** —— sync-server 启动时会自动执行
> 幂等的 `schema.sql`(全部 `CREATE TABLE/INDEX IF NOT EXISTS`,见
> `services/sync-server/src/main.rs` 启动段)。

---

## 3. 拿到源码并构建 sync-server

`sync-server` 依赖同仓库的 `crates/core`(workspace path 依赖),所以要上传
的不是单个目录,而是最小 workspace 子集。二选一:

### 3.1 方式 A:服务器直接 git clone(仓库为 public 时最省事)

```bash
cd /opt
git clone https://github.com/zyq-hfyc/pomoflow-next.git
cd pomoflow-next
```

### 3.2 方式 B:本地打包上传(私有仓库时)

**在你自己的电脑上**(Git Bash):用 `git archive` 打包(只含 tracked 文件,
自然排除 .git / node_modules / target / dist,约 18MB):

```bash
cd d:/pomoflow-next
git archive --format=tar.gz --prefix=pomoflow-src/ -o /tmp/pomoflow-src.tgz HEAD
sha256sum /tmp/pomoflow-src.tgz          # 抄下,上传后服务器核对
scp /tmp/pomoflow-src.tgz root@119.29.172.134:/opt/
```

**回到服务器**(先核对校验和再解包):

```bash
cd /opt && sha256sum pomoflow-src.tgz     # 与本地值一致才继续
mkdir -p pomoflow-src && tar xzf pomoflow-src.tgz -C pomoflow-src --strip-components=1
cd pomoflow-src
```

> ⚠️ **不要手写「只含 sync-server」的剥离包**(2026-12-22 两度实测踩坑):
> cargo 解析根 manifest 后会加载**全部 workspace members** —— 缺
> `apps/desktop` / `tools/migrate-v1` 目录直接报 failed to load manifest;
> 只保留这两个成员的 `Cargo.toml` 仍报(`[lib]` / `[[bin]]` 声明的靶文件
> src/lib.rs / src/main.rs 不存在)。服务器确实不编译任何 app 代码(见 §3.3
> 只 build `-p sync-server`),但源码包必须 workspace 完整 —— 「剥离」发生在
> 构建产物层(§7.1 官网 dist、§7.3 BFF 二进制都是本地产物上传),不在源码包层。

### 3.3 编译(约 3~8 分钟,有 swap 就不怕)

```bash
cargo build --release -p sync-server --locked
cp target/release/sync-server /opt/sync-server-bin    # 先放到 /opt,后面搬进正式目录
```

🔖 无需抄写;记好产物路径 `/opt/sync-server-bin`。

---

## 4. 正式目录 + 秘密清单 + 环境文件

### 4.1 建目录和专用运行用户

```bash
useradd --system --home /opt/pomoflow --shell /usr/sbin/nologin pomoflow
mkdir -p /opt/pomoflow/bin /opt/pomoflow/release-files /opt/pomoflow/backups
mv /opt/sync-server-bin /opt/pomoflow/bin/sync-server
chown -R pomoflow:pomoflow /opt/pomoflow
chmod 750 /opt/pomoflow/bin/sync-server
```

### 4.2 生成 5 个秘密值(逐条跑,逐条 🔖 抄进密码管理器)

```bash
openssl rand -hex 32   # 🔖 1. SYNC_TOKEN(数据同步令牌)
openssl rand -hex 32   # 🔖 2. JWT_SECRET(登录会话签名)
openssl rand -hex 32   # 🔖 3. CODE_PEPPER(邮箱验证码 HMAC)
# 🔖 4. INTERNAL_SERVICE_TOKEN —— 勿现场生成!已预配置,见下方注记
uuidgen                # 🔖 5. SYNC_USER_ID(同步体系用户 UUID)
```

> ⚠️ **第 4 项例外(2026-12-21 晚已预生成并配入 GitHub secrets)**:
> `INTERNAL_SERVICE_TOKEN` 已提前 `openssl rand -hex 32` 生成,明文存 yongc 机
> `D:\SoftWareInstall\aDrive_download\pomoflow-keys\internal-service-token.txt`
> (已列入离线备份清单;部署完成后建议将该明文转入密码管理器保管)。
> §4.3 的 `INTERNAL_SERVICE_TOKEN=` **直接填该既有值**;若现场重新生成而不同步
> 更新 GitHub secret,CI 打 tag 入库会被 401 拒绝(§11 故障排查「CI 入库步骤 warn」)。
> 其余 4 项照常现场生成。

### 4.3 写环境文件

```bash
nano /opt/pomoflow/pomoflow.env
```

粘贴以下内容并把 5 个 `<...>` 换成 4.2 抄下的值(`SYNC_USER_ID` 用 uuidgen 的输出):

```ini
# === 必填 ===
DATABASE_URL=postgres://pomoflow:<PG密码>@127.0.0.1:5432/pomoflow
SYNC_TOKEN=<1. SYNC_TOKEN>
SYNC_USER_ID=<5. SYNC_USER_ID>
JWT_SECRET=<2. JWT_SECRET>
CODE_PEPPER=<3. CODE_PEPPER>
INTERNAL_SERVICE_TOKEN=<4. 预生成值,勿重新生成 —— §4.2 注记>
RELEASE_FILES_DIR=/opt/pomoflow/release-files
WEBSITE_DIST_DIR=/opt/pomoflow/website-dist

# === 可调(默认即可)===
PORT=8080
MAX_RELEASE_UPLOAD_BYTES=536870912
```

> - `WEBSITE_DIST_DIR` 让 sync-server 同源静态托管官网 dist(生产官网域名
>   `pomoflow.szdcxd.com.cn` 的 `/api/public/*` 与静态资源同 origin,免 CORS)。
>   **目录必须事先存在**,否则 sync-server fail-fast:
>   `mkdir -p /opt/pomoflow/website-dist && chown pomoflow:pomoflow /opt/pomoflow/website-dist`;
>   dist 内容上传见 §7.1。
> - **SMTP_\* 首次部署不配**:验证码邮件会退化为「只打日志」(LogSender),
>   邮箱注册/找回密码暂不可用,密码登录不受影响。**对真实用户开放注册前
>   必须开通**,完整步骤见 §5.1(五个变量 + 验证方法)。
> - 端口/上传上限等默认值见 `services/sync-server/src/main.rs:44-91`。

保存后收紧权限:

```bash
chown pomoflow:pomoflow /opt/pomoflow/pomoflow.env
chmod 600 /opt/pomoflow/pomoflow.env
```

---

## 5. systemd 常驻服务

```bash
nano /etc/systemd/system/sync-server.service
```

粘贴:

```ini
[Unit]
Description=PomoFlow sync-server
After=network.target postgresql.service

[Service]
User=pomoflow
Group=pomoflow
EnvironmentFile=/opt/pomoflow/pomoflow.env
ExecStart=/opt/pomoflow/bin/sync-server
Restart=always
RestartSec=3
# 加固:只允许写 release-files 与 backups
NoNewPrivileges=true
ProtectSystem=strict
ReadWritePaths=/opt/pomoflow/release-files /opt/pomoflow/backups

[Install]
WantedBy=multi-user.target
```

启动并设开机自启:

```bash
systemctl daemon-reload
systemctl enable --now sync-server
systemctl status sync-server --no-pager     # 应为 active (running)
journalctl -u sync-server -n 20 --no-pager  # 应看到 "listening on 0.0.0.0:8080 ... internal=on release=on"
```

⚠️ 若启动失败:`journalctl -u sync-server -e` 看最后一行报错。常见:
`DATABASE_URL` 密码打错(连接失败)、env 文件漏项(必需变量缺失会 fail-fast)。

本机冒烟:

```bash
curl -sS http://127.0.0.1:8080/api/public/releases    # 应返回 [] (空列表 JSON)
```

### 5.1 开通邮箱验证码(SMTP;对真实用户开放注册前必做)

不配 SMTP 时验证码只打服务器日志(`journalctl -u sync-server`,启动日志显示
`mail=log`),**邮箱注册 / 找回密码不可用**(已有账号的密码登录不受影响)。
仅自用 / 测试机阶段可以不配(应急时管理员可从日志代查验证码);公开发布前
必须开通。防轰炸限流已内建(每邮箱 60s 重发间隔、5 封/时、10 封/天;
每 IP 10 封/时,`email_codes.rs` 常量),开通后无需额外配置。

1. **准备发信邮箱(已选定,2026-12-21 用户拍板)**:QQ 个人邮箱
   **`522988349@qq.com`**(官网 footer / privacy.html 联系邮箱同址)。
   唯一手工前置:QQ 邮箱网页版 设置 → 账号 → 开启 POP3/SMTP 服务 →
   生成**授权码**(约 2 分钟;授权码不是登录密码)。
   后续升级路径(无期限):腾讯企业邮 `exmail.qq.com` 免费版绑定
   `szdcxd.com.cn`(DNSPod 加 MX + 所有权验证)建 `support@szdcxd.com.cn`,
   届时官网两处与本节 `SMTP_USER`/`SMTP_FROM` 一并替换。
2. **追加 env**:`nano /opt/pomoflow/pomoflow.env`,文末加五变量
   (企业邮升级时 HOST 换 `smtp.exmail.qq.com`、USER/FROM 换新址):

   ```ini
   SMTP_HOST=smtp.qq.com
   SMTP_PORT=465
   SMTP_USER=522988349@qq.com
   SMTP_PASS=<授权码>
   SMTP_FROM=522988349@qq.com
   ```

3. **重启生效**:`systemctl restart sync-server`,
   `journalctl -u sync-server -n 20` 应显示 **mail=smtp**(仍是 mail=log
   说明 SMTP_HOST 没读到)
4. **验证**:用真实邮箱在 App/官网触发「发送验证码」→ 收件(含垃圾箱);
   顺手把「找回密码」流程走一遍

> 腾讯云默认封**出方向 25** 端口,本方案走 465(隐式 TLS)不受影响;
> 发信失败先查安全组出方向规则与授权码是否正确(465 错用登录密码
> 是最常见失败原因)。

---

## 6. Caddy(HTTPS 反代,生产域名)

### 6.1 安装

```bash
apt install -y debian-keyring debian-archive-keyring apt-transport-https
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' \
  | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' \
  | tee /etc/apt/sources.list.d/caddy-stable.list
apt update && apt install -y caddy
```

### 6.2 配置反代(正式域名)

**生产域名表(2026-12-20 定稿;主体域名 ICP 备案 2026-12-12 通过):**

| 角色 | 生产域名 | Caddy upstream(全部本机回环) |
| --- | --- | --- |
| 官网静态 + **同步服务**(sync/public API 同源) | `pomoflow.szdcxd.com.cn` | `8080` sync-server(`WEBSITE_DIST_DIR` 托管官网 dist) |
| 后管前端 + **后台 API 服务**(`/api/*` 同源反代) | `pf-backend.szdcxd.com.cn` | 静态 `/opt/pomoflow/admin-dist`;`/api/*` → `8090` admin-bff |

本文其余位置(§6.3 冒烟、§10 Secrets 表、§11 故障排查)已直接使用真实域名,
无占位符。受管客户端编译期烘焙地址 = `https://pomoflow.szdcxd.com.cn`(§10)。

```bash
nano /etc/caddy/Caddyfile
```

**清空示例内容**,只保留以下两个站点块:

```caddyfile
pomoflow.szdcxd.com.cn {
    reverse_proxy 127.0.0.1:8080
}

pf-backend.szdcxd.com.cn {
    root * /opt/pomoflow/admin-dist
    handle /api/* {
        reverse_proxy 127.0.0.1:8090
    }
    handle {
        try_files {path} /index.html
        file_server
    }
}
```

> 后管块语义:`/api/*` 同源反代到 admin-bff(后台 API 服务生产域名即
> `pf-backend.szdcxd.com.cn`),其余路径走 SPA 静态回退;`admin-dist` 目录
> 与上传见 §7.2。

```bash
systemctl reload caddy
journalctl -u caddy -n 20 --no-pager   # 应看到 certificate obtained successfully 字样
```

Caddy 会自动向 Let's Encrypt 申请证书(HTTP-01 验证走安全组的 80 端口)并自动续期。

**域名前置条件 checklist(签发失败先查这四条):**

1. DNS:注册商处**两条** A 记录 `pomoflow` / `pf-backend` → `119.29.172.134`,
   均已生效(`ping pomoflow.szdcxd.com.cn` 与 `ping pf-backend.szdcxd.com.cn`
   都返回该 IP 即生效;12-21 已配并实测)。第三条 `idp`(§7.6 IdP 用)属
   下个运维窗口,可提前加
2. **备案已生效**:管局审核通过且腾讯云接入备案完成 —— 未备案的域名解析到
   国内服务器,80/443 会被服务商标记阻断(表现为连接超时而非报错)
3. 安全组 80/443 放行(§0.1)
4. 服务器时间正常(`timedatectl`,ACME 对时间敏感)

> 历史方案(已退役):曾以 `119.29.172.134.nip.io` 过渡,风险是 Let's Encrypt
> 对 nip.io 全网共享每周配额。若服务器当前 Caddyfile 仍是 nip.io,
> 按 §6.2 换域名后 `systemctl reload caddy` 即完成切换,并同步更新 §10 的
> GitHub secret —— 无存量客户端受影响,无需任何迁移。

### 6.3 外部冒烟

在你**自己的电脑**上:

```bash
curl -sS https://pomoflow.szdcxd.com.cn/api/public/releases
# 应返回版本列表 JSON([] 或已发布版本)且无证书告警 —— 官网/同步链路全通

curl -sS https://pf-backend.szdcxd.com.cn/
# 应返回后管 index.html(Caddy file_server 静态托管生效)

curl -sS -o /dev/null -w '%{http_code}\n' https://pf-backend.szdcxd.com.cn/api/auth/me
# 401 = /api/* 反代到 admin-bff 生效(未带会话);connection refused = 反代或 BFF 未起
```

---

## 7. 官网与后管生产托管(双 dist + admin-bff)

> 补齐 §6.2 域名表里两个同源静态托管与后管 BFF 的生产部署。
> 前置:§5 sync-server 已运行、§6 Caddy 双域名证书签发成功。
>
> **本次执行范围(2026-12-21 决策,路线 C)**:§7.1 官网 dist 照常执行;
> **§7.2–7.6 后管与 IdP 相关暂缓**,下个运维窗口一并执行(IdP 选型已定案
> Casdoor v4.38.0,ADR-014,12-22 晚本地联调全通,部署步骤见 §7.6 ——
> §7.6 是 §7.2–7.5 的前置)。暂缓期的发布/下架走
> §11「发布运维速查(无后管期通道)」。

### 7.1 官网 dist(WEBSITE_DIST_DIR)

本地(自己电脑):

```bash
cd apps/website && npm ci && npm run build
scp -r dist/* root@119.29.172.134:/opt/pomoflow/website-dist/
```

服务器:

```bash
mkdir -p /opt/pomoflow/website-dist
chown -R pomoflow:pomoflow /opt/pomoflow/website-dist
systemctl restart sync-server
journalctl -u sync-server -n 5 --no-pager    # 启动行应含 website=on
curl -sS http://127.0.0.1:8080/ | head -3    # 应返回官网 index.html
```

### 7.2 后管 dist(admin-dist)

本地:

```bash
cd apps/admin && npm ci && npm run build
scp -r dist/* root@119.29.172.134:/opt/pomoflow/admin-dist/
```

服务器(Caddy `file_server` 以 caddy 用户读):

```bash
mkdir -p /opt/pomoflow/admin-dist
chown -R caddy:caddy /opt/pomoflow/admin-dist
```

### 7.3 admin-bff 编译与安装(本地交叉编译,服务器不装 Go)

```bash
cd services/admin-bff
GOOS=linux GOARCH=amd64 go build -o admin-bff ./cmd/admin-bff
scp admin-bff root@119.29.172.134:/opt/pomoflow/bin/admin-bff
```

服务器:

```bash
chown pomoflow:pomoflow /opt/pomoflow/bin/admin-bff
chmod 755 /opt/pomoflow/bin/admin-bff
```

### 7.4 环境文件(独立文件,不与 sync-server 混用)

```bash
nano /opt/pomoflow/admin-bff.env
```

```ini
PORT=8090
DATABASE_URL=postgres://pomoflow:<PG密码>@127.0.0.1:5432/pomoflow
INTERNAL_SERVICE_TOKEN=<与 §4.2 第 4 项同值>
ADMIN_PUBLIC_URL=https://pf-backend.szdcxd.com.cn
ADMIN_OIDC_ISSUER=<IdP issuer URL>
ADMIN_OIDC_CLIENT_ID=<IdP 客户端 ID>
ADMIN_OIDC_CLIENT_SECRET=<IdP 客户端密钥>
ADMIN_OIDC_REDIRECT_URL=https://pf-backend.szdcxd.com.cn/api/auth/callback
```

> - 与 sync-server 共库不共表(`admin_*` 四表启动时自动迁移,见
>   `services/admin-bff/schema.sql`)。
> - `ADMIN_COOKIE_SECURE` 保持默认 true(已全站 HTTPS);`ADMIN_IP_ALLOWLIST`
>   保持默认仅 127.0.0.1 —— 公网流量全走 Caddy 同源反代,源地址即本机回环。
> - ⚠️ `ADMIN_DEV_FAKE_LOGIN` **生产禁止设置**(admin-bff README 硬约束:
>   生产配置到不了假登录路径)。
> - OIDC IdP 选型已定案 **Casdoor v4.38.0**(ADR-014;12-22 晚本地联调全通):
>   生产部署步骤见 §7.6。§7.6 未执行前四件套未填,admin-bff fail-fast,
>   后管生产登录不可用(设计如此)。

```bash
chown pomoflow:pomoflow /opt/pomoflow/admin-bff.env
chmod 600 /opt/pomoflow/admin-bff.env
```

### 7.5 systemd 常驻

```bash
nano /etc/systemd/system/admin-bff.service
```

```ini
[Unit]
Description=PomoFlow admin-bff
After=network.target postgresql.service sync-server.service

[Service]
User=pomoflow
Group=pomoflow
EnvironmentFile=/opt/pomoflow/admin-bff.env
ExecStart=/opt/pomoflow/bin/admin-bff
Restart=always
RestartSec=3
NoNewPrivileges=true
ProtectSystem=strict

[Install]
WantedBy=multi-user.target
```

```bash
systemctl daemon-reload
systemctl enable --now admin-bff
systemctl status admin-bff --no-pager
journalctl -u admin-bff -n 20 --no-pager
curl -sS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8090/api/auth/me   # 401 = 正常在跑
```

### 7.6 IdP(Casdoor)生产部署 —— §7.2–7.5 的前置,同属下个运维窗口

> 选型定案:**Casdoor v4.38.0**(理由见 `pomoflow/docs/architecture.md`
> **ADR-014**)。2026-12-22 晚已在 yongc 机全链路联调通过(登录 → bootstrap
> 超管 → RBAC → 审计 → 二次登录),下列坑位均实测;本机可复现栈
> `scripts/dev-up-oidc.sh`(portable PG + Casdoor + 真 OIDC)。

1. **第三条 DNS A 记录**:DNSPod 加 `idp` → `119.29.172.134`(操作同 §6.2;
   可提前加,不影响本批部署)。
2. **PG 库**(复用 §2 既有 PostgreSQL):

   ```bash
   sudo -u postgres createuser -P casdoor          # 🔖 密码进密码管理器
   sudo -u postgres createdb -O casdoor casdoor
   ```

3. **二进制部署**:下载 `casdoor_Linux_x86_64.tar.gz`(v4.38.0,**核对
   checksums.txt**)→ 解压 `/opt/casdoor` → 专用用户
   `useradd -r -s /usr/sbin/nologin casdoor` → systemd unit(同 §5/§7.5 模式):

   ```ini
   [Unit]
   Description=Casdoor OIDC IdP
   After=network.target postgresql.service

   [Service]
   WorkingDirectory=/opt/casdoor
   ExecStart=/opt/casdoor/casdoor
   Restart=on-failure
   User=casdoor

   [Install]
   WantedBy=multi-user.target
   ```

4. **conf/app.conf 要点**(⚠️ 五条全为联调实测坑):
   - `driverName = postgres`
   - `dataSourceName = postgres://casdoor:<密码>@127.0.0.1:5432/casdoor?sslmode=disable`
     —— **必须 URL 式**!官方文档的带引号空格式会让 beego ini 解析在该行断掉、
     后续键全空,启动直接 panic `dbname is empty`(v4.38.0 实测)
   - `origin = https://idp.szdcxd.com.cn` —— 不配则 discovery 的
     authorization_endpoint 回落默认 7001 端口,OIDC 流程全断
   - `httpport = 8000`(仅回环,Caddy 反代;**安全组不开 8000**)
   - `initAdminPassword = <🔖 首启前生成>` —— 首启不设则 admin 无密码
   - `socks5Proxy = ""`
5. **Caddy 第三站点块**(并入 §6.2 的 Caddyfile 后 reload,证书同前自动签):

   ```caddyfile
   idp.szdcxd.com.cn {
       reverse_proxy 127.0.0.1:8000
   }
   ```

6. **组织 + 应用 + 用户登记**(Casdoor 控制台 `https://idp.szdcxd.com.cn`):
   - 新建组织 `pomoflow` —— **管理员用户不放 built-in**(v4 策略:built-in 组织
     全员全局管理员且禁止加用户)
   - 新建应用 `pomoflow-admin`(挂组织 pomoflow):**Signin methods 手动勾
     Password**(联调实测:克隆应用会丢登录方式只剩 Face ID);Redirect URI 填
     `https://pf-backend.szdcxd.com.cn/api/auth/callback`(**无 `/oidc` 段**,
     BFF 实际路由即此);clientId / clientSecret 🔖 记密码管理器
   - 组织 pomoflow 下建管理员用户;**记下其 Id(UUID,非用户名)** —— 即 OIDC sub
7. **§7.4 env 填真值**:

   ```ini
   ADMIN_OIDC_ISSUER=https://idp.szdcxd.com.cn
   ADMIN_OIDC_CLIENT_ID=<clientId>
   ADMIN_OIDC_CLIENT_SECRET=<clientSecret>
   ADMIN_OIDC_REDIRECT_URL=https://pf-backend.szdcxd.com.cn/api/auth/callback
   ADMIN_BOOTSTRAP_SUBJECT=<管理员用户 UUID>      # 一次性窗口,首登成功即关闭
   ADMIN_BOOTSTRAP_DISPLAY_NAME=<显示名>
   ```

   重启 admin-bff → 访问 `https://pf-backend.szdcxd.com.cn` → Casdoor 登录 →
   首登 bootstrap 为 emergency_admin(全权限矩阵),后续成员走后管「后台授权」页授权流。
8. **红线**:initAdminPassword 仅首启生效,之后控制台改密并入密码管理器;
   client secret / 库密码不落盘;IdP 仅经 idp 域暴露登录页,`/internal/*` 与
   8000/8090 照旧不暴露公网。

---

## 8. 管理面连通性验证(带令牌)

在服务器上(把 `<管理面令牌>` 换成 §4.2 的第 4 项):

```bash
curl -sS -H "Authorization: Bearer <管理面令牌>" \
  http://127.0.0.1:8080/internal/releases
# 应返回 {"items":[]} —— 鉴权与数据库读写全通
```

不带令牌应被拒(对照验证):

```bash
curl -sS http://127.0.0.1:8080/internal/releases
# 应返回 403
```

---

## 9. PostgreSQL 每日备份

```bash
nano /opt/pomoflow/backup.sh
```

粘贴:

```bash
#!/bin/bash
# PomoFlow PG 每日备份:保留 7 天
set -euo pipefail
OUT=/opt/pomoflow/backups/pomoflow-$(date +%F).sql.gz
sudo -u postgres pg_dump pomoflow | gzip > "$OUT"
find /opt/pomoflow/backups -name 'pomoflow-*.sql.gz' -mtime +7 -delete
```

```bash
chmod 700 /opt/pomoflow/backup.sh
nano /etc/cron.d/pomoflow-backup
```

粘贴(每天 03:17 执行,输出进日志):

```cron
17 3 * * * root /opt/pomoflow/backup.sh >> /var/log/pomoflow-backup.log 2>&1
```

手动验证一次:

```bash
/opt/pomoflow/backup.sh && ls -lh /opt/pomoflow/backups/
# 应出现 pomoflow-2026-11-23.sql.gz 之类,几百 KB 级
```

恢复方法(登记备查,勿执行):

```bash
gunzip < /opt/pomoflow/backups/pomoflow-YYYY-MM-DD.sql.gz | sudo -u postgres psql pomoflow
```

---

## 10. 部署完成后:GitHub Secrets 收尾(网页操作)

仓库 Settings → Secrets and variables → Actions,确认/更新以下各项:

> **状态(2026-12-21 晚):下表五项已全部配置完毕**(yongc 机 gh CLI 文件直读写入)。
> 部署时本节**无需重复操作**,只需按 §4.2 注记把服务器 `pomoflow.env` 的
> `INTERNAL_SERVICE_TOKEN` 对齐预生成值。

| Secret | 值 | 来源 |
|--------|-----|------|
| `POMOFLOW_PROD_SERVER_URL` | `https://pomoflow.szdcxd.com.cn` | 本次部署;打 tag 时**编译期烘焙进受管版客户端**,务必与实际域名一致 |
| `TAURI_SIGNING_PRIVATE_KEY` | `pomoflow.key` 文件的**全部文本** | `C:\Users\yongc\.tauri\pomoflow.key`(密码为空,无需 PASSWORD 项) |
| `INTERNAL_SERVICE_TOKEN` | §4.2 第 4 项的值(**已预生成**) | 与服务器 `pomoflow.env` 里完全一致;部署时 env 反向对齐它,勿重新生成(§4.2 注记) |
| `ANDROID_KEYSTORE_B64` | `keystore.b64.txt` 单行全文 | 移动端发布签名 keystore 的 base64(2026-12-21 生成,见下节);**丢失 = 存量设备永远无法升级安装** |
| `ANDROID_KEYSTORE_PASSWORD` | `keystore-password.txt` 内容 | 同上(store/key 同值;alias 固定 `pomoflow` 已硬编在 CI,无需 secret) |

### 移动端发布签名 keystore(第二把终身钥匙)

> 与 `TAURI_SIGNING_PRIVATE_KEY` 同性质:Android 强制升级安装签名一致
> (不一致报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE`)。**丢失或轮换 = 已装设备
> 永远升级失败**,只能手动重装。备份离线、永不轮换。

- 2026-12-21 生成:`apps/mobile/android/pomoflow-release.keystore`(PKCS12、
  alias `pomoflow`、RSA 2048、有效期 10000 天),与 `key.properties` 双双
  gitignore;密码与 base64 导出在**仓库外** `D:\pomoflow-keys\`
- 备份三件套:① keystore 文件 ② 密码 ③ base64 文本 —— 拷 U 盘/密码管理器;
  GitHub secret 是不透明值**下载不回来**,本地文件是唯一真相源
- CI `build-android` job(release.yml)从 secret 还原 keystore 构建正式签名 APK,
  命名 `PomoFlow_<版本>-android.apk`,挂 GitHub Release + 入库 sync-server,
  与桌面同链路;secret 漏配首步防呆失败(宁可不产线,不出 debug 签名包)
- 存量 debug 直装的测试机:首个正式版发布时**手动卸载重装一次**,之后升级
  安装/应用内更新即顺滑
- 换机器构建:从备份还原 keystore,**不要重新生成** —— 重新生成等于抛弃全部存量

全部就绪后的发布链路:打 `v*` tag → CI 三平台构建签名 → GitHub Release 草稿
+ **自动入库本服务器(draft)** → 你在管理面 publish → 存量客户端应用内收到更新。

---

## 11. 日常运维速查

```bash
# 看服务状态 / 日志
systemctl status sync-server
journalctl -u sync-server -f          # 实时日志(Ctrl+C 退出)

# 发布新版本 sync-server 时:重跑 §3.3 编译,然后
systemctl restart sync-server

# 改环境变量后
nano /opt/pomoflow/pomoflow.env && systemctl restart sync-server

# 磁盘检查(安装包会占空间)
du -sh /opt/pomoflow/release-files /opt/pomoflow/backups
```

### 故障排查速查表

| 症状 | 首查 |
|------|------|
| `systemctl start sync-server` 失败 | `journalctl -u sync-server -e`:必需 env 缺失 / DATABASE_URL 密码错 |
| Caddy 签证书失败 | 安全组 80 是否开放;DNS A 记录是否生效;**备案是否已生效**(未备案 80/443 被服务商标记阻断) |
| 外部 curl 超时 | 安全组 443 未放行;Caddy 未起(`systemctl status caddy`);备案未生效 |
| CI 入库步骤 warn | GitHub secret `INTERNAL_SERVICE_TOKEN` 与服务器不一致 |
| 客户端连不上同步 | `curl https://pomoflow.szdcxd.com.cn/api/public/releases` 是否通;受管版烘焙地址是否本机(`POMOFLOW_PROD_SERVER_URL`) |
| 后管页面白屏 / 404 | `chown -R caddy:caddy /opt/pomoflow/admin-dist` 是否执行;Caddyfile 后管块 `root` 路径是否对 |
| 后管 /api 502 | `systemctl status admin-bff`;`journalctl -u admin-bff -e`(常见:OIDC 三件套未填 fail-fast) |

### 发布运维速查(无后管期通道)

> 后管暂缓期(路线 C,2026-12-21 决策)的发布/上架/下架通道。后管页面只是
> sync-server `/internal/*` 管理面 API 的 GUI 壳,以下 curl 与页面按钮等价;
> **全部只在服务器本机回环执行**,`/internal/*` 不经公网。
> ⚠️ `INTERNAL_SERVICE_TOKEN` 是管理面主钥匙:只存在服务器 env,勿复制到本地明文。

```bash
# 令牌只进内存变量,不落盘
TOKEN="$(grep -E '^INTERNAL_SERVICE_TOKEN=' /opt/pomoflow/pomoflow.env | cut -d= -f2-)"
AUTH="Authorization: Bearer $TOKEN"
BASE=http://127.0.0.1:8080

# 列版本(draft / published 一览,拿 id)
curl -sS -H "$AUTH" $BASE/internal/releases | jq '.[] | {id, version, status}'

# 上架 / 下架整个版本
curl -sS -X POST -H "$AUTH" $BASE/internal/releases/<id>/publish
curl -sS -X POST -H "$AUTH" $BASE/internal/releases/<id>/unpublish

# 单平台上下架(资产级 list/unlist,如只撤 android)
curl -sS -X POST -H "$AUTH" $BASE/internal/assets/<asset_id>/unlist
curl -sS -X POST -H "$AUTH" $BASE/internal/assets/<asset_id>/list

# 首版一条龙(建版本+传安装包+publish,见脚本头注释的目录命名约定)
cd /opt/pomoflow/services/sync-server/deploy && ./first-release.sh <版本号> <安装包目录>
```

想要 GUI 而不把后管部署上生产:SSH 隧道 + 本机 BFF(假登录只存在本机,
生产 8080 依旧不暴露公网):

```bash
# 终端 1:隧道
ssh -L 8080:127.0.0.1:8080 root@119.29.172.134
# 终端 2:本机起 BFF(用本地 PG 存会话/审计;DATABASE_URL 同 dev-up.sh)
cd services/admin-bff
ADMIN_DEV_FAKE_LOGIN=true ADMIN_COOKIE_SECURE=false \
ADMIN_PUBLIC_URL=http://localhost:5173 \
SYNC_SERVER_URL=http://127.0.0.1:8080 \
INTERNAL_SERVICE_TOKEN=<与生产 pomoflow.env 同值> \
DATABASE_URL=postgres://pomoflow:pomoflow-dev@127.0.0.1:5432/pomoflow \
go run ./cmd/admin-bff
# 终端 3:cd apps/admin && npm run dev → http://localhost:5173 操作生产发布
```

> 注意:隧道期的审计日志落在**本机**库,生产后管上线后不回填;重大操作
> 建议同时在服务器 curl 留痕或截图备查。后管正式上生产(§7.3–7.5 + 自建 IdP)
> 后,本节退役为应急通道。
