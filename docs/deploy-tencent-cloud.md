# PomoFlow 腾讯云部署 Runbook(手工敲命令版)

> 适用:公网 IP `119.29.172.134`;生产域名**已定稿(2026-12-20)**,主体域名
> `szdcxd.com.cn` ICP 备案通过(2026-12-12):官网 + 同步服务
> **`pomoflow.szdcxd.com.cn`**,后管 + 后台 API 服务 **`pf-backend.szdcxd.com.cn`**
> (同源挂载两公网域名,映射见 §6.2 域名表;历史上曾用 `119.29.172.134.nip.io`
> 过渡,已退役 —— 0.2.1 受管版尚未发布,无存量客户端,切换零迁移成本)。
> 写作日期:2026-11-23(域名版更新:2026-12-12;**物料化修订:2026-12-22** ——
> 配置全部模板化入仓 `deploy/`,构建产物预制为物料包,§0–§2 已完成)。
> 本文是**操作手册**,每个代码块都可直接 SSH 进服务器后
> 原样粘贴执行;标 ⚠️ 的地方停下来看清再敲,标 🔖 的值要**当场抄进密码管理器**。

## 部署物料总览(2026-12-22 物料化修订)

> 物料清单(BOM)权威版 → **[deploy/MATERIALS.md](../deploy/MATERIALS.md)**:
> 每项物料的位置/状态/传输方式/归属窗口,部署前对照打勾。

- **进度基线**:§0–§2 ✅ 已完成(2026-12-22)—— 安全组 22/80/443、SSH、
  系统确认、基础工具 + swap + Rust 工具链、PostgreSQL + 库账号全部就绪
- **配置物料**(仓库内 `deploy/`,随 §3.1 clone 自动到位):pomoflow.env /
  admin-bff.env / casdoor app.conf 三模板 + Caddyfile + systemd unit ×3 +
  backup.sh + cron —— 本手册 §4.3 起**一律 cp 模板改占位符,不再手工粘贴**
- **实物物料包**(仓库外,yongc 机制备于 2026-12-22;**12-23 起部署机 = yongc
  机**,原地即用免跨机传输):`D:\SoftWareInstall\deploy-bundle-v0.2.1\` ——
  website/admin dist(tar.gz)、admin-bff Linux 静态二进制、Casdoor v4.38.0
  Linux 包(sha256 已核对)、v0.2.1 发布工件七件套(exe/AppImage/app.tar.gz/
  apk + 3 个 .sig,与 CI 入库工件集对齐);含 MANIFEST.txt + sha256sums.txt。
  **服务器落包约定**(Git Bash 三步,校验和以打包输出为准):

  ```bash
  echo "0cc59539ebf7d9ce150ebfa99ba8c70512bdf356b595dbc9ee2421fbb2b0d2f0 *deploy-bundle-v0.2.1.tar.gz" | sha256sum -c
  scp D:/SoftWareInstall/deploy-bundle-v0.2.1.tar.gz root@119.29.172.134:/root/
  # 服务器:mkdir -p /root/deploy-bundle && tar xzf /root/deploy-bundle-v0.2.1.tar.gz \
  #   -C /root/deploy-bundle --strip-components=1 && cd /root/deploy-bundle && sha256sum -c sha256sums.txt
  ```

  11 项全 ✔ 后,下文所有 `<物料包>` 均指 `/root/deploy-bundle`,各章就地
  `cp /root/deploy-bundle/<文件> /tmp/` 取用。
- **秘密物料**:INTERNAL_SERVICE_TOKEN(预生成,§4.2 注记)、PG 密码(§2.2
  已抄录)、**QQ SMTP 授权码 = 当前唯一缺口**(用户 QQ 邮箱网页版生成,§5.1 前置)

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

## 0. 开始之前 ✅ 已完成(2026-12-22,留档复核用)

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

## 1. 基础环境 ✅ 已完成(2026-12-22,留档复核用)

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

## 2. PostgreSQL ✅ 已完成(2026-12-22;PG 密码已抄密码管理器,留档复核用)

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
的不是单个目录,而是最小 workspace 子集。

**仓库 PUBLIC 已确认(2026-12-22 实测):方式 A 为唯一默认路径**;方式 B 仅留
作日后仓库转私有时的应急预案。clone 同时把 `deploy/` 配置物料一并带上服务器
(§4.3 起全部 cp 模板,不再手工粘贴)。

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

> ⚠️ **国内服务器 crates.io 直连易被掐**(2026-12-23 实测:HTTP/2
> PROTOCOL_ERROR 反复重试失败)。换字节 rsproxy 镜像后 2m38s 编译通过,
> 已下载缓存不浪费,`--locked` 零漂移:
>
> ```bash
> mkdir -p ~/.cargo && cat > ~/.cargo/config.toml <<'EOF'
> [source.crates-io]
> replace-with = 'rsproxy-sparse'
> [source.rsproxy-sparse]
> registry = "sparse+https://rsproxy.cn/index/"
> EOF
> cargo build --release -p sync-server --locked
> ```
>
> (文件在 root 家目录,不在仓库 —— 符合「工具链配置不入仓」约定。)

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
uuidgen                # 🔖 5. SYNC_USER_ID(同步体系用户 UUID;⚠️ 语义见下方注记)
```

> ⚠️ **第 4 项例外(2026-12-21 晚已预生成并配入 GitHub secrets)**:
> `INTERNAL_SERVICE_TOKEN` 已提前 `openssl rand -hex 32` 生成,明文存 yongc 机
> `D:\SoftWareInstall\aDrive_download\pomoflow-keys\internal-service-token.txt`
> (已列入离线备份清单;部署完成后建议将该明文转入密码管理器保管)。
> §4.3 的 `INTERNAL_SERVICE_TOKEN=` **直接填该既有值**;若现场重新生成而不同步
> 更新 GitHub secret,CI 打 tag 入库会被 401 拒绝(§11 故障排查「CI 入库步骤 warn」)。
> 其余 4 项照常现场生成。
>
> ⚠️ **第 5 项 SYNC_USER_ID 语义(2026-12-24 生产实测教训)**:它不是随手随机值
> —— 单账号体系里它应与「主力桌面端本地库的归属 ID」对齐(桌面库
> `%APPDATA%\pomoflow\store.db` 的 `meta.user_id`)。按随机值部署时,受管桌面
> **v0.2.1 及以下**首登/首注会被归属守卫拒绝(账号 ID 与本地归属永远对不上,
> 死锁);修复流程见 §11 排障表「归属不一致」行。**v0.2.2 起桌面端已有空库
> 自动采纳**(守卫对空库放行并采纳首个登录账号),全新设备不再依赖此对齐;
> 静态 Token 同步通道(P1a 兼容回落)仍以它为账号 id。

### 4.3 写环境文件

模板在仓库里(随 §3.1 clone 到位),cp 后把 5 个 `<...>` 占位符换成 4.2 抄下的值
(`SYNC_USER_ID` 用 uuidgen 的输出;`INTERNAL_SERVICE_TOKEN` 用**预生成值**):

```bash
cp /opt/pomoflow-next/deploy/pomoflow.env.template /opt/pomoflow/pomoflow.env
nano /opt/pomoflow/pomoflow.env
```

> - 模板尾部已带**注释状态的 SMTP 五变量**(§5.1 用):QQ 授权码就绪后去掉
>   注释、填 `SMTP_PASS`、重启即启用;各变量语义与红线见模板头注释。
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

unit 文件在仓库里(加固项:`NoNewPrivileges` + `ProtectSystem=strict` +
只允许写 release-files/backups),cp 即用:

```bash
cp /opt/pomoflow-next/deploy/systemd/sync-server.service /etc/systemd/system/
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
2. **启用 env**:`nano /opt/pomoflow/pomoflow.env`,把模板尾部**注释状态的五条
   SMTP 行取消注释**,`SMTP_PASS` 填授权码(企业邮升级时 HOST 换
   `smtp.exmail.qq.com`、USER/FROM 换新址)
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

> **⚠️ 执行顺序提示(与章节编号不同,2026-12-24 补)**:本章与 §7 的实际
> 执行序 = **§6.1 → §7.2(后管静态壳,提前)→ §6.2 → §7.1 → §6.3 冒烟**。
> 原因:Caddyfile 后管块的 `root` 目录(`/opt/pomoflow/admin-dist`)必须在
> reload 前存在,否则该域名请求 500、§6.3 第三条冒烟必挂;§7.2 仅三行命令,
> 提前执行成本为零(物料就地 `tar xzf`)。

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

Caddyfile 在仓库里(两站点完整配置 + §7.6 的 idp 注释块已预置),覆盖发行版
示例内容:

```bash
cp /opt/pomoflow-next/deploy/Caddyfile /etc/caddy/Caddyfile
systemctl reload caddy
journalctl -u caddy -n 20 --no-pager   # 应看到 certificate obtained successfully 字样
```

> 后管块语义:`/api/*` 同源反代到 admin-bff(后台 API 服务生产域名即
> `pf-backend.szdcxd.com.cn`),其余路径走 SPA 静态回退。⚠️ 后管块的 `root`
> 指向 `/opt/pomoflow/admin-dist`,**窗口 1 该目录就必须存在** —— 建议顺手
> 执行 §7.2 把静态壳传上(纯静态无安全面),否则该域名请求 500 且 §6.3
> 冒烟不全过。idp 注释块在窗口 2(§7.6)取消注释后 reload。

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

**方式一(默认):用物料包预制件** —— `website-dist.tar.gz`(yongc 机
2026-12-22 从 main 构建,含联系邮箱修复等全部最新改动):

```bash
# 物料包已按总览落包约定在服务器上,就地取用
cp /root/deploy-bundle/website-dist.tar.gz /tmp/
```

```bash
# 服务器
mkdir -p /opt/pomoflow/website-dist
tar xzf /tmp/website-dist.tar.gz -C /opt/pomoflow/website-dist
chown -R pomoflow:pomoflow /opt/pomoflow/website-dist
systemctl restart sync-server
journalctl -u sync-server -n 5 --no-pager    # 启动行应含 website=on
curl -sS http://127.0.0.1:8080/ | head -3    # 应返回官网 index.html
```

**方式二(备选,物料包制备后官网源码又改过才用)**:本地重建上传。⚠️ 仓库
策略 package-lock 不入仓,**不能用 `npm ci`**(无 lockfile 必失败,旧版手册
此处有误),用 `npm install --no-package-lock`(与 CI 同款):

```bash
cd apps/website && npm install --no-package-lock && npm run build
scp -r dist/* root@119.29.172.134:/opt/pomoflow/website-dist/
```

### 7.2 后管 dist(admin-dist)

> 路线 C 注记:本节是**纯静态壳**(BFF/IdP 未上线前登录按钮 502,无安全面),
> 建议**窗口 1 顺手上传** —— §6.2 Caddy 后管块的 `root` 目录必须存在,§6.3
> 冒烟才能全过。BFF 与 IdP 仍按路线 C 留在窗口 2。

**方式一(默认):用物料包预制件** —— `admin-dist.tar.gz`:

```bash
# 物料包已按总览落包约定在服务器上,就地取用
cp /root/deploy-bundle/admin-dist.tar.gz /tmp/
```

```bash
# 服务器(Caddy file_server 以 caddy 用户读)
mkdir -p /opt/pomoflow/admin-dist
tar xzf /tmp/admin-dist.tar.gz -C /opt/pomoflow/admin-dist
chown -R caddy:caddy /opt/pomoflow/admin-dist
```

**方式二(备选,源码又改过才用)**:`cd apps/admin && npm install --no-package-lock
&& npm run build`,再 `scp -r dist/* root@119.29.172.134:/opt/pomoflow/admin-dist/`
(同 §7.1,**不能用 `npm ci`**)。

### 7.3 admin-bff 安装(物料包已预制,服务器不装 Go)

**方式一(默认):用物料包预编译件** —— `bin/admin-bff`(yongc 机 2026-12-22
从 main 交叉编译:`CGO_ENABLED=0 GOOS=linux GOARCH=amd64 -trimpath -ldflags="-s -w"`,
静态链接 ELF 已验证,无运行时依赖):

```bash
# 物料包已按总览落包约定在服务器上,就地取用
cp /root/deploy-bundle/bin/admin-bff /opt/pomoflow/bin/admin-bff
```

服务器:

```bash
chown pomoflow:pomoflow /opt/pomoflow/bin/admin-bff
chmod 755 /opt/pomoflow/bin/admin-bff
```

**方式二(备选,BFF 源码又改过才用)**:本地(有 Go 的机器)
`cd services/admin-bff && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath
-ldflags="-s -w" -o admin-bff ./cmd/admin-bff` 再 scp;上传前跑 `go test ./...` 保绿。

### 7.4 环境文件(独立文件,不与 sync-server 混用)

模板在仓库里(含 OIDC 六件套 + bootstrap 两变量 + 下载基址,占位符与红线注释
齐全),cp 后填 `<...>`:

```bash
cp /opt/pomoflow-next/deploy/admin-bff.env.template /opt/pomoflow/admin-bff.env
nano /opt/pomoflow/admin-bff.env
```

> ⚠️ 模板比旧版手册多三行,均为 2026-12-22 审计新增:
> `ADMIN_BOOTSTRAP_SUBJECT` / `ADMIN_BOOTSTRAP_DISPLAY_NAME`(§7.6 步骤 7 的
> bootstrap 一次性窗口)与 **`RELEASE_DOWNLOAD_BASE_URL=https://pomoflow.szdcxd.com.cn`**
> —— 后者 config.go 缺省 `http://127.0.0.1:8080`,生产不显式配置的话管理面
> 「复制下载链接」复制出来的是**回环地址**(真缺口,本次物料化时补上)。
>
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

unit 文件在仓库里,cp 即用:

```bash
cp /opt/pomoflow-next/deploy/systemd/admin-bff.service /etc/systemd/system/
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

3. **二进制部署**:物料包已含 `casdoor_Linux_x86_64.tar.gz`(v4.38.0,sha256
   `5373897854c1308e28695f8087e8b4cf0ea931cbb3193c80192ac0b6c931dfb2` 已在
   yongc 机对照官方 checksums.txt 核验)→ scp 上传、解压 `/opt/casdoor` →
   专用用户 `useradd -r -s /usr/sbin/nologin casdoor` →
   `chown -R casdoor:casdoor /opt/casdoor`(logs/ 要可写、conf/ 要可读)→
   systemd unit 在仓库里:`cp /opt/pomoflow-next/deploy/systemd/casdoor.service
   /etc/systemd/system/`(与 §5/§7.5 同模式)

4. **conf/app.conf**:模板在仓库里(完整可用配置,基于 2026-12-22 本地全链路
   联调通过版,五个实测坑已写成行内注释):

   ```bash
   cp /opt/pomoflow-next/deploy/casdoor-app.conf.template /opt/casdoor/conf/app.conf
   # 改两处 <...>:casdoor 库密码、initAdminPassword(🔖 openssl rand -hex 16 首启前生成)
   chown casdoor:casdoor /opt/casdoor/conf/app.conf && chmod 600 /opt/casdoor/conf/app.conf
   ```

   五坑摘要(详见模板行内注释,全部 v4.38.0 实测):
   - `dataSourceName` **必须 URL 式** DSN —— 官方文档的带引号空格式会让 beego
     ini 解析在该行断掉、后续键全空,启动直接 panic `dbname is empty`
   - `origin = https://idp.szdcxd.com.cn` 必配 —— 不配则 discovery 的
     authorization_endpoint 回落默认 7001 端口,OIDC 流程全断
   - `httpport = 8000` 仅回环(Caddy 反代;**安全组不开 8000**)
   - `initAdminPassword` 首启前必须设 —— 首启不设则 admin 无密码
   - `socks5Proxy = ""` —— 生产不走代理(联调机因本机网络配过,模板已置空)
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

脚本与 cron 都在仓库里,cp 即用(每天 03:17,保留 7 天,输出进日志)。
⚠️ `services/sync-server/deploy/backup.sh` 是**已退役 docker 形态**的旧脚本
(读 POSTGRES_PASSWORD、pg_dump -Fc、14 天),生产用 `deploy/backup.sh`,勿混:

```bash
cp /opt/pomoflow-next/deploy/backup.sh /opt/pomoflow/backup.sh
chmod 700 /opt/pomoflow/backup.sh
cp /opt/pomoflow-next/deploy/cron.d/pomoflow-backup /etc/cron.d/pomoflow-backup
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
| 外部 curl 超时 | 安全组 443 未放行(判别:**80 通而 443 连服务器自连公网也超时 = 典型漏配**,12-24 实测,控制台补规则立即生效);Caddy 未起(`systemctl status caddy`);备案未生效 |
| CI 入库步骤 warn | GitHub secret `INTERNAL_SERVICE_TOKEN` 与服务器不一致 |
| 客户端连不上同步 | `curl https://pomoflow.szdcxd.com.cn/api/public/releases` 是否通;受管版烘焙地址是否本机(`POMOFLOW_PROD_SERVER_URL`) |
| 后管页面白屏 / 404 | `chown -R caddy:caddy /opt/pomoflow/admin-dist` 是否执行;Caddyfile 后管块 `root` 路径是否对 |
| 后管 /api 502 | `systemctl status admin-bff`;`journalctl -u admin-bff -e`(常见:OIDC 三件套未填 fail-fast) |
| 受管桌面首登/首注报「归属不一致」 | **v0.2.2 起空库已自动采纳**,仅本机有历史数据时报错(按错误信息备份清理即可)。v0.2.1 修复四步:① 桌面退出,读 `%APPDATA%\pomoflow\store.db` 的 meta.user_id(py -3 sqlite3);② 服务器 `pomoflow.env` 的 SYNC_USER_ID 对齐该值后 restart;③ 带 `Authorization: Bearer <SYNC_TOKEN>` 调 `/v1/auth/email/send-code` + `/v1/auth/register-email` **服务器侧预建 owner**(服务端首账号采纳:users 空且带有效静态 Token → 账号 id = SYNC_USER_ID);④ 桌面登录(勿再注册) |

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

# 首版一条龙(建版本+传安装包+publish)。2026-12-22 修订:工件集与 .sig
# 对齐 CI(release.yml)—— 桌面三平台 exe/AppImage/app.tar.gz 必须带同名 .sig
# (更新清单端点只认有签名条目),安装包目录 = 物料包 release-artifacts/ 七件套。
# 脚本从 services/sync-server/.env 读令牌 —— 生产先做一次性软链(旧版手册此处
# 路径误写 /opt/pomoflow/...,clone 实际在 /opt/pomoflow-next):
ln -sf /opt/pomoflow/pomoflow.env /opt/pomoflow-next/services/sync-server/.env
cd /opt/pomoflow-next/services/sync-server/deploy && ./first-release.sh <版本号> <安装包目录>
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
