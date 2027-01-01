# 发版检查单(SOP)

> 适用:每个版本的正式发版。执行时从上往下逐项打勾,完成后本清单随版本
> 归档(`pomoflow-releases\<版本>\`)。历史事故详情见
> `docs/协作任务清单.md` 对应批次;本文件只保留**可执行的流程**与**红线**。
> 建立依据:v0.2.3 发版(2026-12-26)踩坑复盘,所有条目都有真实事故背书。

## 阶段 0:发版前(内容冻结)

- [ ] **双语/散点残留扫描**(移动端):跑 CJK 字面量计数脚本,非注释中文串
      必须只剩「定性不翻」类(存储格式/debugPrint/语言原生名/内部键)。
      ⚠️ 词典先行 ≠ 接线完成 —— 词典和页面接线**必须同一批完成**再谈发版
      (v0.2.2 事故:词典备好、接线滞后,打 tag 后页面仍有中文)
- [ ] `flutter analyze` 零告警 + `flutter test` 全过
- [ ] 交互改动真机自测(通知开关/语言切换/登录态 —— 用户真机反馈清单)
- [ ] 桌面 `MOCK_TAURI=1 npm run dev` 真跑一遍改动页面(svelte-check 查不出
      「跑起来才炸」的问题)

## 阶段 1:版本 bump + tag

- [ ] 版本 bump 9 文件(参照 v0.2.2 bump commit 338115b):根/desktop/sync-server
      三个 Cargo.toml、desktop package.json、ui package.json、tauri.conf.json、
      mobile pubspec.yaml(`0.2.x+N`,**N 递增**)、Cargo.lock(改完 manifests
      后 `cargo check -p pomoflow-core` 重生成,核对三个 crate 全部更新)
- [ ] `gh release create vX.Y.Z --notes-file <正文>` **先建带正文的 Release**
      (正文 = 官网下载卡 + 更新弹窗的版本说明;不预置就会落兜底短文案,
      v0.2.2 实锤),再推 tag;tag 指向 bump commit
- [ ] 盯 CI run:四腿 conclusion=success;**遇 `cancelled`(零步骤)= runner
      分配失败,run 结束后立即 `gh run rerun <run_id> --job <job_id>` 重跑**
      (v0.2.3 当晚 macOS/Android 双双被取消)

## 阶段 2:CI 完成后 —— 入库核验(⚠️ 0.2.3 事故核心,不可跳过)

- [ ] **逐腿打开「Upload * to sync-server」step 日志,确认输出里有
      `已入库 ...`**。**job 绿 ≠ 入库成功**(continue-on-error 已于 2026-12-26
      移除,但旧 workflow 仍可能重放)
- [ ] SQL 核验(一次看全):
      ```sql
      SELECT r.version, r.version_code, a.platform, a.filename,
             (a.sig_content IS NOT NULL) AS has_sig, a.status
      FROM release_assets a JOIN releases r ON r.id = a.release_id
      WHERE r.version = '<版本>' ORDER BY a.id;
      ```
      硬性标准:桌面三件 `has_sig = t`;**android 腿必须有 `version_code`**
      (缺失 = 更新清单空,v0.2.3 实锤;修复 commit 4f2e09f 起自动携带)
- [ ] release 行 notes 应为完整 Release 正文(不是 `PomoFlow vX.Y.Z` 兜底)

## 阶段 3:入库失败兜底(服务器直连 GitHub 不可靠 —— 物料传输一律本机中转)

- [ ] 本机:`gh release download vX.Y.Z -R zyq-hfyc/pomoflow-next -p "<7个文件模式>" --clobber`
      (⚠️ 本机 curl 对 github.com TLS 会被拦截,用 gh 走自带证书栈;
      下载后 `stat -c "%n %s"` 与 `gh api .../releases/tags/vX.Y.Z --jq '.assets[] | "\(.name)|\(.size)"'`
      逐件字节比对)
- [ ] 本机 → 服务器:`scp <7件> root@119.29.172.134:/tmp/rel<版本>/`
      (scp 需人输密码,后台/无人值守跑不了)
- [ ] 服务器 ingest 脚本(**先查列表后建档** —— create 409 冲突响应是纯文本,
      在 pipefail 的 curl|jq 管道里 jq 必炸,先查幂等安全);桌面三件带 .sig,
      android 无 sig;然后重跑阶段 2 的 SQL 核验

## 阶段 3.5:服务器侧内容更新 —— 同样禁走 GitHub(v0.2.3 二次教训)

- [ ] **服务器上禁止 git pull / cargo 从网络拉取**:服务器到 GitHub 经常
      不通或极慢(0.2.2/0.2.3 两次发版用户均实测),任何「在服务器上拉代码
      再构建」的步骤都会卡死
- [ ] 源码更新 = 本机 `git archive --format=tar.gz -o pomoflow-src.tgz HEAD`
      → scp 上传 → 服务器解包覆盖 `/opt/pomoflow-next`(复用其 target/ 缓存)
      → `cargo build --release -p sync-server --locked --offline`
      (**必须带 --offline**:若还需要联网拉依赖,立刻暴露而不是静默卡死)
- [ ] 停服换二进制再启动:
      `systemctl stop sync-server && cp target/release/sync-server /opt/pomoflow/bin/ && systemctl start sync-server`
- [ ] 官网 dist 同理:本机 `npm run build` → tar → scp → 服务器解包
      `/opt/pomoflow/website-dist`(该路径本就不依赖 GitHub)

## 阶段 4:发布 + 验证

- [ ] **后管「数据管理」页点发布**(v0.2.3 起后管已上线,不再手敲 SQL)
- [ ] 四个更新清单全部翻转到新版本(签名字段非空):
      `curl -sS https://pomoflow.szdcxd.com.cn/api/public/update-manifest/{android|windows-x86_64|linux-x86_64|darwin-aarch64}`
- [ ] 官网 Android 卡扫码 → 下载到的是新版本 APK;关于页版本号正确
- [ ] 桌面旧版本「检查更新」能收到新版本(v0.2.2 的「已经是最新版」假象 =
      当时代码仍是 draft 未 publish,非 sig 问题)

## 阶段 5:归档 + 落账

- [ ] CI 产物(桌面三包三 sig + APK)下载入 `pomoflow-releases\<版本>\release-artifacts\`
- [ ] `sha256sums.txt` 重生成(`./` 相对路径,`sha256sum -c` 必须能直接跑)
- [ ] `docs/协作任务清单.md` 落账:范围/事故/修复 commit/待办
- [ ] 发版手册(`RELEASE-MANUAL.md`)如有与真实执行不符处,**当场订正**
      (v0.2.3 实战订正:tar 去 strip、nano 快捷键、Casdoor 控制台真实 UI
      OIDC/OAuth 标签页、字段中文名、注册应用可留空)

## 红线(历代事故沉淀,永久有效)

1. **秘密永不入包/入 git/入聊天**;泄漏过的密码(如发版中误贴聊天)在部署
   验证通过后立即轮换(`ALTER USER ... `+ 改 env/app.conf + 重启对应服务)
2. **服务端纯文本错误响应不能进 `curl|jq` 管道**(jq 会炸,后续兜底全成
   死代码)—— 要么服务端错误走 JSON 信封,要么脚本先拿 http_code 分流
3. **continue-on-error 只允许用于真正可丢弃的步骤**;入库/发布类步骤失败
   必须显红
4. **发版中每个「绿色 ✓」都要抽查一步实物证据**(日志关键字/DB 行/接口
   响应),绿 ≠ 成
5. **待办项在打 tag 前清零**:词典接线、已知 bug 修复,不带病发版
6. tar 解包先 `tar tzf` 看布局,再决定 strip 参数;平铺包加
   `--strip-components=1` 会把顶层单文件(如 casdoor 二进制)剥没

## 已知待办(下次发版前评估)

- [x] ~~sync-server create_release 409 冲突响应改 JSON~~(2027-01-01 完成:
       json_err JSON 体 + jq 安全契约测试;管理面人读错误保持纯文本)
- [x] ~~release.yml tauri --config 偶发解析失败~~(2027-01-01 澄清:该行是
       tauri CLI 良性日志,每条腿每次构建都出现(含成功腿),原文自述
       "not an error if it's a file path";真正的偶发失败 = runner 取消,
       按阶段 1 重跑预案处理)
- [ ] macOS 更新工件固定名 `PomoFlow_aarch64.app.tar.gz`(无版本号)为
       tauri-action 上游约定(latest.json 更新流),0.2.1/0.2.2/0.2.3 一致;
       用户下载的 dmg 带版本号。**不改**,偏离上游约定弊大于利
