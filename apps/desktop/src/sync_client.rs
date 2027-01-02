//! 桌面端同步客户端(P1a 手动 / P1b 自动)—— HTTP 传输接 core 同步引擎。
//!
//! 流程(契约见 pomoflow/docs/同步协议详细设计.md):
//! 1. PUSH 循环:`list_pending` 组包(200/批)→ POST /v1/sync/push →
//!    `apply_push_outcomes`(Accepted/Dropped 标 synced;Conflicted 就地收敛)
//!    → 直到队列清空(上限 100 批防失控);
//! 2. PULL 循环:`last_sync_seq` 游标 → POST /v1/sync/pull →
//!    `apply_pull_response` → 推进游标(meta 持久化,断点续传)→ 直到空批。
//!
//! 配置(服务器地址 / Token / 自动同步开关与间隔)存 SQLite `meta` 表 ——
//! 同步在 Rust 侧执行,配置必须与引擎同侧;设置页经 `get/set_sync_config` 读写。
//! 本机 user_id/device_id 由迁移 002 生成,`get_sync_identity` 供用户把它们
//! 填进服务端 .env(SYNC_USER_ID 必须与本机一致,否则 403)。
//!
//! P1b 自动同步:`spawn_auto_sync` 起一条常驻任务 —— 启动 3 秒后同步一次,
//! 之后每 30 秒醒一次读配置(设置页开关 ≤30s 生效,无需重启),按间隔到期
//! 才真正执行;结果经 `sync://auto` 事件发给设置页展示。手动/自动共用
//! `sync_lock` 串行化,防止两个循环交错推拉。

use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

use pomoflow_core::model::Id;
use pomoflow_core::store::{ConflictRecord, SqliteStore, Store};
use pomoflow_core::sync::engine::{
    apply_pull_response, apply_push_outcomes, build_push_request, PullOverridden,
};
use pomoflow_core::sync::{
    ApplyOutcome, Change, ChangeLogStore, PullRequest, PullResponse, PushRequest, PushResponse,
    SyncCursor,
};
use serde::{Deserialize, Serialize};
use tauri::{Emitter, State};

use crate::commands::AppState;

const META_URL: &str = "sync_server_url";
const META_TOKEN: &str = "sync_token";
const META_CURSOR: &str = "last_sync_seq";
const META_AUTO: &str = "auto_sync_enabled"; // "1" 开 / 其他 关
const META_INTERVAL: &str = "sync_interval_min";
// 账号模式(P1b):登录后 access/refresh 存 meta,优先于静态 Token
const META_ACCESS: &str = "auth_access_token";
const META_REFRESH: &str = "auth_refresh_token";
const META_AUTH_USER: &str = "auth_username";
/// 发布受管版(managed build):编译期注入,发布流水线烘焙生产地址;
/// 地址不在 UI 配置,烘焙值在读取点总是赢(覆盖 meta 旧值)。
pub const MANAGED_BUILD: bool = option_env!("POMOFLOW_MANAGED_BUILD").is_some();
pub const BAKED_SERVER_URL: Option<&str> = option_env!("POMOFLOW_DEFAULT_SERVER_URL");
/// 游标/pending 亲和:记录 last_sync_seq 与待推送队列属于哪台服务器;
/// run_sync 入口检测到不一致(换服务器)→ 双复位后全量重推/重拉。
const META_AFFINITY: &str = "sync_server_url_affinity";

/// 自动同步间隔(分钟)边界:下限防高频打爆服务器,上限防形同虚设。
const INTERVAL_MIN: u32 = 1;
const INTERVAL_MAX: u32 = 1440;
/// 默认间隔(分钟)。
pub const INTERVAL_DEFAULT: u32 = 5;

/// 后台循环的唤醒粒度:设置变更 ≤30s 生效;到期判断精度也是 30s。
const TICK: Duration = Duration::from_secs(30);
/// 启动后首次同步的缓冲(等 UI / 托盘就绪,避开启动高峰)。
const STARTUP_DELAY: Duration = Duration::from_secs(3);

fn es(e: pomoflow_core::error::CoreError) -> String {
    e.to_string()
}

fn meta_nonempty(store: &SqliteStore, key: &str) -> Result<Option<String>, String> {
    Ok(store.get_meta(key).map_err(es)?.filter(|v| !v.is_empty()))
}

/// 会话管理用的设备自报:(device_id, 友好名)。
/// 优先报**本机机型**(如 "HUAWEI MateBook" / "Xiaomi Book Pro 16");
/// 取不到机型时回落 平台·设备短码(如 "windows·a1b2c3d4")。
fn device_report(store: &SqliteStore) -> (String, String) {
    let device_id = store.local_device_id().to_string();
    let os = match std::env::consts::OS {
        "windows" => "Windows",
        "macos" => "macOS",
        "linux" => "Linux",
        other => other,
    };
    let short: String = device_id.chars().take(8).collect();
    let fallback = format!("{os}·{short}");
    // 机型超长截断(设备名列的展示宽度有限)
    let name = machine_model()
        .unwrap_or(fallback)
        .chars()
        .take(40)
        .collect::<String>();
    (device_id, name)
}

/// 读取本机机型:Windows 走注册表 BIOS(厂商 + SystemFamily 优先,主板代号兜底),
/// Linux 走 DMI(/sys);取不到返回 None(回落 平台·短码)。
/// 注册表/文件读取失败不致命 —— 设备名只是展示信息。
fn machine_model() -> Option<String> {
    let generic = |v: &str| {
        v.trim().is_empty()
            || v.trim().eq_ignore_ascii_case("System manufacturer")
            || v.trim().eq_ignore_ascii_case("System Product Name")
            || v.trim().eq_ignore_ascii_case("Default string")
    };
    #[cfg(target_os = "windows")]
    {
        use winreg::enums::HKEY_LOCAL_MACHINE;
        use winreg::RegKey;
        let bios = RegKey::predef(HKEY_LOCAL_MACHINE)
            .open_subkey(r"HARDWARE\DESCRIPTION\System\BIOS")
            .ok()?;
        let vendor: String = bios.get_value("SystemManufacturer").ok()?;
        if generic(&vendor) {
            return None;
        }
        // SystemFamily 是营销系列名(如 "MateBook");没有再用产品代号(如 "CREF-XX")
        let family: String = bios.get_value("SystemFamily").unwrap_or_default();
        let product: String = bios.get_value("SystemProductName").unwrap_or_default();
        let model = if generic(&family) {
            if generic(&product) {
                return None;
            }
            product
        } else {
            family
        };
        Some(format!("{} {}", vendor.trim(), model.trim()))
    }
    #[cfg(target_os = "linux")]
    {
        let vendor = std::fs::read_to_string("/sys/class/dmi/id/sys_vendor").ok()?;
        let product = std::fs::read_to_string("/sys/class/dmi/id/product_name").ok()?;
        if generic(&vendor) || generic(&product) {
            return None;
        }
        Some(format!("{} {}", vendor.trim(), product.trim()))
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux")))]
    None
}

// === 配置与标识 ===

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SyncConfig {
    pub server_url: Option<String>,
    pub token: Option<String>,
    /// 启动时 + 定时自动同步(P1b)
    pub auto_sync: bool,
    /// 自动同步间隔(分钟,1..=1440)
    pub interval_min: u32,
    /// 账号登录状态(None = 未登录,走静态 Token)
    pub auth: Option<AuthAccount>,
    /// 发布受管版:true = 地址为编译期烘焙,UI 只读展示、不提供配置
    pub managed: bool,
    /// 生效服务器地址(managed = 烘焙值;否则 = meta 值)
    pub effective_server_url: Option<String>,
}

/// 已登录账号(展示用;token 本体不回传前端)。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AuthAccount {
    pub username: String,
    pub user_id: String,
}

#[tauri::command]
pub fn get_sync_config(state: State<'_, AppState>) -> Result<SyncConfig, String> {
    let store = &state.store;
    Ok(SyncConfig {
        server_url: meta_nonempty(store, META_URL)?,
        token: meta_nonempty(store, META_TOKEN)?,
        auto_sync: store.get_meta(META_AUTO).map_err(es)?.as_deref() == Some("1"),
        interval_min: store
            .get_meta(META_INTERVAL)
            .map_err(es)?
            .and_then(|v| v.parse().ok())
            .map(clamp_interval)
            .unwrap_or(INTERVAL_DEFAULT),
        auth: store
            .get_meta(META_AUTH_USER)
            .map_err(es)?
            .map(|u| AuthAccount {
                username: u,
                user_id: store.local_user_id().to_string(),
            }),
        managed: MANAGED_BUILD,
        effective_server_url: effective_server_url(store)?,
    })
}

/// 地址规范化(纯函数,便于单测):空/空白 = 清除(返回 None);
/// 非空须是合法 http(s) URL,规范化后去尾斜杠。
fn normalize_server_url(input: Option<&str>) -> Result<Option<String>, String> {
    match input.map(str::trim) {
        Some(u) if !u.is_empty() => {
            let parsed = reqwest::Url::parse(u).map_err(|e| format!("服务器地址不合法: {e}"))?;
            if !matches!(parsed.scheme(), "http" | "https") {
                return Err("服务器地址必须是 http:// 或 https:// 开头".into());
            }
            Ok(Some(parsed.to_string().trim_end_matches('/').to_string()))
        }
        _ => Ok(None),
    }
}

/// 间隔夹取到 [1, 1440](纯函数,便于单测)。
fn clamp_interval(v: u32) -> u32 {
    v.clamp(INTERVAL_MIN, INTERVAL_MAX)
}

/// 生效服务器地址:managed 构建烘焙值总是赢(覆盖 meta 旧值 —— UI 已关闭
/// 地址通道,残留旧地址的设备升级后无法自救);非 managed 仅读 meta(现状)。
/// 全部 META_URL 读取点统一走这里。
fn effective_server_url(store: &SqliteStore) -> Result<Option<String>, String> {
    if MANAGED_BUILD {
        normalize_server_url(BAKED_SERVER_URL)
    } else {
        meta_nonempty(store, META_URL)
    }
}

/// 同步就绪判断(手动/自动共用):生效地址存在,且登录 access / 静态 Token
/// 任一非空(managed 版无静态 Token,登录后即可同步)。
fn sync_ready(store: &SqliteStore) -> bool {
    let url_ok = effective_server_url(store).ok().flatten().is_some();
    let token_ok = meta_nonempty(store, META_ACCESS).ok().flatten().is_some()
        || meta_nonempty(store, META_TOKEN).ok().flatten().is_some();
    url_ok && token_ok
}

/// 换服亲和检测(run_sync 入口最先调用):affinity 与当前生效地址不一致 =
/// 服务器切换 → pull 游标归零 + 清登录态 + 全量 pending 复位(全量重推,
/// 老服务器的 JWT 对新服务器无意义)。LWW 幂等,重放安全。
/// affinity 缺失(老版本升级首跑)只记录不复位,避免无谓全量重推。
fn ensure_server_affinity(store: &SqliteStore) -> Result<(), String> {
    let Some(effective) = effective_server_url(store)? else {
        return Ok(()); // 未配置地址:后续读取点给出正常报错
    };
    let prev = meta_nonempty(store, META_AFFINITY)?;
    if prev.as_deref() == Some(effective.as_str()) {
        return Ok(());
    }
    if prev.is_some() {
        log::info!(
            "sync server switched {} -> {}, resetting cursor/pending/auth",
            prev.as_deref().unwrap_or(""),
            effective
        );
        store.set_meta(META_CURSOR, "0").map_err(es)?;
        clear_auth(store)?;
        store.mark_all_pending().map_err(es)?;
    }
    store.set_meta(META_AFFINITY, &effective).map_err(es)
}

#[tauri::command]
pub fn set_sync_config(
    server_url: Option<String>,
    token: Option<String>,
    auto_sync: Option<bool>,
    interval_min: Option<u32>,
    state: State<'_, AppState>,
) -> Result<(), String> {
    let store = &state.store;
    // managed 构建不开放地址/Token 配置:入参一律忽略(烘焙地址在读取点总是
    // 赢,meta 两键保持空;自动同步开关/间隔照常持久化)
    let url_norm = if MANAGED_BUILD {
        None
    } else {
        normalize_server_url(server_url.as_deref())?
    };
    store
        .set_meta(META_URL, url_norm.as_deref().unwrap_or(""))
        .map_err(es)?;
    let token_norm = if MANAGED_BUILD {
        None
    } else {
        token
            .as_deref()
            .map(str::trim)
            .filter(|t| !t.is_empty())
            .map(str::to_string)
    };
    store
        .set_meta(META_TOKEN, token_norm.as_deref().unwrap_or(""))
        .map_err(es)?;
    store
        .set_meta(META_AUTO, if auto_sync.unwrap_or(false) { "1" } else { "" })
        .map_err(es)?;
    store
        .set_meta(
            META_INTERVAL,
            &clamp_interval(interval_min.unwrap_or(INTERVAL_DEFAULT)).to_string(),
        )
        .map_err(es)?;
    Ok(())
}

#[derive(Debug, Clone, Serialize)]
pub struct SyncIdentity {
    pub user_id: String,
    pub device_id: String,
}

#[tauri::command]
pub fn get_sync_identity(state: State<'_, AppState>) -> Result<SyncIdentity, String> {
    Ok(SyncIdentity {
        user_id: state.store.local_user_id().to_string(),
        device_id: state.store.local_device_id().to_string(),
    })
}

// === 同步执行 ===

#[derive(Debug, Default, Clone, Copy, Serialize)]
pub struct SyncReport {
    pub pushed: usize,
    pub conflicts: usize,
    pub dropped: usize,
    pub pulled: usize,
}

#[tauri::command]
pub async fn sync_now(state: State<'_, AppState>) -> Result<SyncReport, String> {
    // async 命令不跨 await 持有 State:先把句柄克隆出来
    let store = state.store.clone();
    let lock = state.sync_lock.clone();
    run_sync_locked(&store, &lock).await
}

/// 带串行化锁的同步入口(手动「立即同步」与后台自动同步共用)。
async fn run_sync_locked(
    store: &SqliteStore,
    lock: &Arc<tokio::sync::Mutex<()>>,
) -> Result<SyncReport, String> {
    let _guard = lock.lock().await;
    run_sync(store).await
}

/// 后台自动同步事件(`sync://auto`)—— 设置页监听后展示"最近自动同步"。
#[derive(Debug, Clone, Serialize)]
pub struct AutoSyncEvent {
    pub ok: bool,
    pub error: Option<String>,
    pub pushed: usize,
    pub pulled: usize,
    pub conflicts: usize,
    pub dropped: usize,
    /// 事件产生时间(Unix 毫秒,前端 toLocaleTimeString 展示)
    pub at_ms: i64,
}

/// 起后台自动同步循环(P1b,`lib.rs` 的 setup 里调用一次):
///
/// - 启动 `STARTUP_DELAY` 后做首次同步(若已配置且开关开);
/// - 之后每 `TICK` 醒一次:**每次重新读 meta 配置**,设置页改开关/间隔
///   ≤30s 生效,无需重启应用;
/// - 到期才真正同步(`last_run + interval`),失败只记日志并发事件,循环不退。
pub fn spawn_auto_sync(
    app: tauri::AppHandle,
    store: SqliteStore,
    lock: Arc<tokio::sync::Mutex<()>>,
) {
    tauri::async_runtime::spawn(async move {
        tokio::time::sleep(STARTUP_DELAY).await;
        let mut last_run: Option<Instant> = None;
        loop {
            let auto_on = store
                .get_meta(META_AUTO)
                .map(|v| v.as_deref() == Some("1"))
                .unwrap_or(false);
            let interval_min = store
                .get_meta(META_INTERVAL)
                .ok()
                .flatten()
                .and_then(|v| v.parse::<u32>().ok())
                .map(clamp_interval)
                .unwrap_or(INTERVAL_DEFAULT);
            // 配置不全(未配置地址/未登录)时静默跳过,不报错 —— 自动同步
            // 是可选功能;地址以生效值为准(managed = 烘焙值),令牌 access
            // 或静态 Token 任一即可
            let configured = sync_ready(&store);
            let due = last_run
                .is_none_or(|t| t.elapsed() >= Duration::from_secs(u64::from(interval_min) * 60));

            if auto_on && configured && due {
                let evt = match run_sync_locked(&store, &lock).await {
                    Ok(r) => AutoSyncEvent {
                        ok: true,
                        error: None,
                        pushed: r.pushed,
                        pulled: r.pulled,
                        conflicts: r.conflicts,
                        dropped: r.dropped,
                        at_ms: chrono::Utc::now().timestamp_millis(),
                    },
                    Err(e) => {
                        log::warn!("auto sync failed: {e}");
                        AutoSyncEvent {
                            ok: false,
                            error: Some(e),
                            pushed: 0,
                            pulled: 0,
                            conflicts: 0,
                            dropped: 0,
                            at_ms: chrono::Utc::now().timestamp_millis(),
                        }
                    }
                };
                // 事件发送失败(如窗口已关)不影响循环
                let _ = app.emit("sync://auto", &evt);
                last_run = Some(Instant::now());
            }

            tokio::time::sleep(TICK).await;
        }
    });
}

async fn run_sync(store: &SqliteStore) -> Result<SyncReport, String> {
    // 换服检测最先执行:复位游标/pending/登录态后,本次同步即走全量重推/重拉
    ensure_server_affinity(store)?;
    let url = effective_server_url(store)?.ok_or("未配置同步服务器(设置 → 数据同步)")?;
    // 账号 access token 优先(post_with_auto_refresh 内处理 401 自动刷新);
    // 未登录回落静态 token;两者皆无 → 引导登录(managed 版没有静态 Token)
    let static_token = meta_nonempty(store, META_TOKEN)?;
    if meta_nonempty(store, META_ACCESS)?.is_none() && static_token.is_none() {
        return Err("请先登录账号(设置 → 账号)".into());
    }
    let client = shared_client(true).clone();
    let user = store.local_user_id().clone();
    let device = store.local_device_id().to_string();
    let mut report = SyncReport::default();

    // --- PUSH:分批推到清空 ---
    for _ in 0..100 {
        let req: PushRequest = build_push_request(&user, &device, store, 200).map_err(es)?;
        if req.changes.is_empty() {
            break;
        }
        let resp: PushResponse = post_with_auto_refresh(
            &client,
            &format!("{url}/v1/sync/push"),
            store,
            &static_token,
            &req,
        )
        .await?;
        for outcome in &resp.results {
            match outcome {
                ApplyOutcome::Accepted { .. } => report.pushed += 1,
                ApplyOutcome::Conflicted { .. } => report.conflicts += 1,
                ApplyOutcome::Dropped { .. } => report.dropped += 1,
            }
        }
        record_push_conflicts(store, &req.changes, &resp).map_err(|e| e.to_string())?;
        apply_push_outcomes(store, &req.changes, &resp).map_err(es)?;
    }

    // --- PULL:游标循环到空批 ---
    let mut cursor = SyncCursor {
        last_seq: meta_nonempty(store, META_CURSOR)?
            .and_then(|v| v.parse().ok())
            .unwrap_or(0),
    };
    for _ in 0..200 {
        let req = PullRequest {
            user_id: user.clone(),
            device_id: device.clone(),
            since: cursor,
        };
        let resp: PullResponse = post_with_auto_refresh(
            &client,
            &format!("{url}/v1/sync/pull"),
            store,
            &static_token,
            &req,
        )
        .await?;
        let n = resp.changes.len();
        // 冲突清单由 apply_pull_response 随批量 candidates 读取一并带回
        //(此前这里逐条重查 candidate,同一条数据每轮同步查两次;2026-09-14 修)
        let overridden = apply_pull_response(store, &resp.changes).map_err(es)?;
        record_pull_conflicts(store, &overridden).map_err(|e| e.to_string())?;
        cursor = resp.next_cursor;
        store
            .set_meta(META_CURSOR, &cursor.last_seq.to_string())
            .map_err(es)?;
        report.pulled += n;
        if n == 0 {
            break;
        }
    }

    // 冲突日志保留期(2026-09-14):成功同步后清理过期条目(纯本地日志,
    // 不参与同步;失败只告警不影响同步结果)
    let cutoff = chrono::Utc::now().timestamp_millis() - CONFLICT_RETENTION_MS;
    if let Err(e) = store.trim_conflicts(cutoff) {
        log::warn!("trim conflicts failed: {e}");
    }

    Ok(report)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn server_url_normalization() {
        // 合法 http(s):规范化 + 去尾斜杠 + 去首尾空白
        assert_eq!(
            normalize_server_url(Some(" http://a.b:8080/ "))
                .unwrap()
                .as_deref(),
            Some("http://a.b:8080")
        );
        assert_eq!(
            normalize_server_url(Some("https://cloud.example.com//")).unwrap(),
            Some("https://cloud.example.com".to_string())
        );
        // 空白 / None = 清除
        assert_eq!(normalize_server_url(Some("   ")).unwrap(), None);
        assert_eq!(normalize_server_url(None).unwrap(), None);
        // 非法 scheme / 非法 URL 拒绝
        assert!(normalize_server_url(Some("ftp://x")).is_err());
        assert!(normalize_server_url(Some("not a url")).is_err());
    }

    #[test]
    fn interval_clamped_to_bounds() {
        assert_eq!(clamp_interval(0), 1);
        assert_eq!(clamp_interval(1), 1);
        assert_eq!(clamp_interval(5), 5);
        assert_eq!(clamp_interval(60), 60);
        assert_eq!(clamp_interval(u32::MAX), 1440);
    }

    #[test]
    fn effective_url_follows_meta_in_dev_build() {
        // 非 managed 构建(单测默认编译形态):生效地址 = meta 值
        let store = SqliteStore::open_in_memory().unwrap();
        assert_eq!(effective_server_url(&store).unwrap(), None);
        store.set_meta(META_URL, "http://10.0.0.2:8080").unwrap();
        assert_eq!(
            effective_server_url(&store).unwrap().as_deref(),
            Some("http://10.0.0.2:8080")
        );
    }

    #[test]
    fn affinity_first_run_records_without_reset() {
        // 老版本升级首跑:affinity 缺失 → 只记录当前生效地址,不触发复位
        // (游标/登录态/pending 原样保留,避免无谓全量重推)
        use pomoflow_core::sync::ChangeLogStore;
        let store = SqliteStore::open_in_memory().unwrap();
        store
            .upsert_task(pomoflow_core::model::Task::new("亲和首跑"))
            .unwrap();
        store.set_meta(META_ACCESS, "acc").unwrap();
        store.set_meta(META_CURSOR, "42").unwrap();
        store.set_meta(META_URL, "http://10.0.0.2:8080").unwrap();

        ensure_server_affinity(&store).unwrap();
        assert_eq!(
            store.get_meta(META_AFFINITY).unwrap().as_deref(),
            Some("http://10.0.0.2:8080")
        );
        assert_eq!(store.get_meta(META_CURSOR).unwrap().as_deref(), Some("42"));
        assert_eq!(store.get_meta(META_ACCESS).unwrap().as_deref(), Some("acc"));
        assert_eq!(store.list_pending(10).unwrap().len(), 1);
    }

    #[test]
    fn affinity_change_resets_cursor_pending_auth() {
        // 换服务器:游标归零 + 登录态清空 + 全量 pending 复位(三件套),
        // 之后本次同步自然走全量重推/重拉
        use pomoflow_core::sync::ChangeLogStore;
        let store = SqliteStore::open_in_memory().unwrap();
        store
            .upsert_task(pomoflow_core::model::Task::new("换服复位"))
            .unwrap();
        store.set_meta(META_ACCESS, "acc").unwrap();
        store.set_meta(META_CURSOR, "42").unwrap();
        store.set_meta(META_URL, "http://10.0.0.2:8080").unwrap();
        store
            .set_meta(META_AFFINITY, "http://10.0.0.2:8080")
            .unwrap();

        store.set_meta(META_URL, "http://10.0.0.9").unwrap();
        ensure_server_affinity(&store).unwrap();
        assert_eq!(
            store.get_meta(META_AFFINITY).unwrap().as_deref(),
            Some("http://10.0.0.9")
        );
        assert_eq!(store.get_meta(META_CURSOR).unwrap().as_deref(), Some("0"));
        // clear_auth 把键清成空串(meta_nonempty 视为缺失)
        assert_eq!(store.get_meta(META_ACCESS).unwrap().as_deref(), Some(""));
        assert_eq!(
            store.list_pending(10).unwrap().len(),
            1,
            "全量 pending 复位后应可重推"
        );
    }
}

// === 冲突日志(P2 冲突可视化) ===============================================

/// push 阶段服务端返回 Conflicted → 本地被 winner 覆盖,记录 direction='lost'。
fn record_push_conflicts(
    store: &SqliteStore,
    pushed: &[Change],
    resp: &PushResponse,
) -> Result<(), String> {
    if pushed.len() != resp.results.len() {
        return Err("push/results 长度不一致".into());
    }
    let now = chrono::Utc::now().timestamp_millis();
    for (change, outcome) in pushed.iter().zip(resp.results.iter()) {
        if let ApplyOutcome::Conflicted { winner, .. } = outcome {
            let title = entity_title(change);
            store
                .insert_conflict(ConflictRecord {
                    entity: entity_kind_name(change.entity),
                    entity_id: change.entity_id.to_string(),
                    entity_title: title,
                    direction: "lost".into(),
                    remote_device: winner.device_id.clone(),
                    local_updated_ms: change.updated_at.timestamp_millis(),
                    remote_updated_ms: winner.updated_at.timestamp_millis(),
                    occurred_at_ms: now,
                })
                .map_err(|e| format!("insert conflict: {e}"))?;
        }
    }
    Ok(())
}

/// pull 阶段远端胜本地 → 记录 direction='overrode'。清单由
/// `apply_pull_response` 一次带回(冲突判定用的 candidate 与引擎内部
/// 同一次批量读取,不再逐条重查;2026-09-14)。
fn record_pull_conflicts(store: &SqliteStore, overridden: &[PullOverridden]) -> Result<(), String> {
    let now = chrono::Utc::now().timestamp_millis();
    for PullOverridden { local, remote } in overridden {
        let title = entity_title(remote);
        store
            .insert_conflict(ConflictRecord {
                entity: entity_kind_name(remote.entity),
                entity_id: remote.entity_id.to_string(),
                entity_title: title,
                direction: "overrode".into(),
                remote_device: remote.device_id.clone(),
                local_updated_ms: local.updated_at.timestamp_millis(),
                remote_updated_ms: remote.updated_at.timestamp_millis(),
                occurred_at_ms: now,
            })
            .map_err(|e| format!("insert conflict: {e}"))?;
    }
    Ok(())
}

fn entity_kind_name(entity: pomoflow_core::sync::EntityKind) -> String {
    use pomoflow_core::sync::EntityKind;
    match entity {
        EntityKind::Task => "task",
        EntityKind::Project => "project",
        EntityKind::Tag => "tag",
        EntityKind::SubTask => "sub_task",
        EntityKind::PomodoroSession => "pomodoro_session",
        EntityKind::Motto => "motto",
        EntityKind::Journal => "journal",
        EntityKind::TaskTag => "task_tag",
        EntityKind::DailyReview => "daily_review",
        EntityKind::WeeklyReview => "weekly_review",
        EntityKind::MonthlyReview => "monthly_review",
        EntityKind::YearlyReview => "yearly_review",
    }
    .to_string()
}

/// 从 Change.payload 提取用于 UI 展示的标题字段。
fn entity_title(change: &Change) -> String {
    use serde_json::Value;
    match &change.payload {
        Value::Object(m) => match change.entity {
            pomoflow_core::sync::EntityKind::Task | pomoflow_core::sync::EntityKind::SubTask => m
                .get("title")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            pomoflow_core::sync::EntityKind::Project | pomoflow_core::sync::EntityKind::Tag => m
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            pomoflow_core::sync::EntityKind::Motto => m
                .get("content")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            // 手账:title 优先,空则回落 content 首段(移动端小记常无标题)
            pomoflow_core::sync::EntityKind::Journal => {
                let t = m.get("title").and_then(|v| v.as_str()).unwrap_or("");
                if !t.is_empty() {
                    t.to_string()
                } else {
                    m.get("content")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .chars()
                        .take(30)
                        .collect()
                }
            }
            pomoflow_core::sync::EntityKind::DailyReview => m
                .get("date")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            pomoflow_core::sync::EntityKind::WeeklyReview => m
                .get("week_start")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            pomoflow_core::sync::EntityKind::MonthlyReview => m
                .get("year_month")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            pomoflow_core::sync::EntityKind::YearlyReview => m
                .get("year")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            _ => String::new(),
        },
        _ => String::new(),
    }
}

// === 账号模式(P1b):登录/注册/退出 + access 过期自动刷新 ====================

/// 服务端 AuthTokens 响应镜像(serde snake_case)。
#[derive(Debug, Deserialize)]
struct AuthTokensResp {
    user_id: String,
    username: String,
    access_token: String,
    refresh_token: String,
}

/// 已登录账号(返回给前端展示;不带 token)。
#[derive(Debug, Clone, Serialize)]
pub struct AuthStatus {
    pub username: String,
    pub user_id: String,
}

/// 带错误状态码的请求错误(401 判定用)。
struct ReqErr {
    status: Option<u16>,
    msg: String,
}

/// 登录/注册共用:调服务端账号端点,成功后把 token 对存 meta 并返回账号信息。
///
/// 归属守卫:账号 user_id 必须与本机数据的 user_id 一致(服务端首账号采纳
/// 机制保证这一点);不一致说明登的是别的账号 —— 本机数据不属它,直接拒绝,
/// 避免把 A 用户的数据推到 B 账号名下。
async fn auth_request(
    store: &SqliteStore,
    path: &str,
    username: &str,
    password: &str,
    operator_token: Option<&str>,
    agreed: &[AgreedAgreementItem],
) -> Result<AuthStatus, String> {
    let url = effective_server_url(store)?.ok_or("未配置同步服务器(设置 → 数据同步)")?;
    let client = shared_client(false).clone();
    let (device_id, device_name) = device_report(store);
    let mut body = serde_json::json!({
        "username": username, "password": password,
        "device_id": device_id, "device_name": device_name,
    });
    // 同意项非空才带字段(服务端 `#[serde(default)] Vec` 不接受显式 null;
    // 登录路径恒传空切片,不带字段)
    if !agreed.is_empty() {
        body["agreed_agreements"] =
            serde_json::to_value(agreed).map_err(|e| format!("请求序列化失败: {e}"))?;
    }
    let mut req = client.post(format!("{url}{path}")).json(&body);
    if let Some(op) = operator_token {
        // 注册首账号:静态 Token 作为运维凭证随请求 → 服务端采纳 SYNC_USER_ID
        req = req.bearer_auth(op);
    }
    let resp = req.send().await.map_err(|e| format!("网络错误: {e}"))?;
    let status = resp.status();
    let text = resp
        .text()
        .await
        .map_err(|e| format!("读取响应失败: {e}"))?;
    if !status.is_success() {
        return Err(format!("服务器返回 {status}: {text}"));
    }
    let tokens: AuthTokensResp =
        serde_json::from_str(&text).map_err(|e| format!("响应解析失败: {e}"))?;
    save_tokens(store, tokens)
}

/// token 对落库(带归属守卫):账号 user_id 必须与本机数据 user_id 一致,
/// 否则拒绝 —— 防把 A 用户的数据推到 B 账号名下。
fn save_tokens(store: &SqliteStore, tokens: AuthTokensResp) -> Result<AuthStatus, String> {
    if tokens.user_id != store.local_user_id().as_str() {
        // 空库自动采纳(2026-12-24):受管版本地库无 Token、无配置 UI,全新设备
        // 若不采纳,首个账号永远过不了归属守卫(v0.2.1 生产实测死锁)。本地库
        // 无用户数据 ⇒ 归属随首个登录账号;有数据仍拒绝 —— 防既有数据被推到
        // 他人账号名下,错误信息给出可操作出路。
        if store.has_user_data().map_err(es)? {
            return Err(format!(
                "该账号({})与本机数据归属不一致,不能在此设备登录:本机已有属于其他账号的历史数据。若确属同一人,请先备份并清空 %APPDATA%\\pomoflow 后重试(多账号需各自独立数据目录)",
                tokens.user_id
            ));
        }
        let adopted = Id::parse(&tokens.user_id)
            .ok_or_else(|| format!("服务端返回非法 user_id: {}", tokens.user_id))?;
        store.set_local_user_id(adopted).map_err(es)?;
    }
    store
        .set_meta(META_ACCESS, &tokens.access_token)
        .map_err(es)?;
    store
        .set_meta(META_REFRESH, &tokens.refresh_token)
        .map_err(es)?;
    store
        .set_meta(META_AUTH_USER, &tokens.username)
        .map_err(es)?;
    Ok(AuthStatus {
        username: tokens.username,
        user_id: tokens.user_id,
    })
}

/// 清空本地登录态(token 对 + 用户名)。
fn clear_auth(store: &SqliteStore) -> Result<(), String> {
    store.set_meta(META_ACCESS, "").map_err(es)?;
    store.set_meta(META_REFRESH, "").map_err(es)?;
    store.set_meta(META_AUTH_USER, "").map_err(es)?;
    Ok(())
}

#[tauri::command]
pub async fn auth_register(
    username: String,
    password: String,
    agreed_agreements: Option<Vec<AgreedAgreementItem>>,
    state: State<'_, AppState>,
) -> Result<AuthStatus, String> {
    let store = state.store.clone();
    // 静态 Token 可选:只有首账号采纳需要(managed 版 meta 无 Token;owner
    // 账号由服务器侧预建,注册不带 bearer 走全新账号路径)
    let op = meta_nonempty(&store, META_TOKEN).ok().flatten();
    auth_request(
        &store,
        "/v1/auth/register",
        &username,
        &password,
        op.as_deref(),
        agreed_agreements.as_deref().unwrap_or(&[]),
    )
    .await
}

#[tauri::command]
pub async fn auth_login(
    username: String,
    password: String,
    state: State<'_, AppState>,
) -> Result<AuthStatus, String> {
    let store = state.store.clone();
    auth_request(&store, "/v1/auth/login", &username, &password, None, &[]).await
}

#[tauri::command]
pub async fn auth_logout(state: State<'_, AppState>) -> Result<(), String> {
    let store = state.store.clone();
    // 尽力通知服务端吊销 refresh;网络失败不阻塞本地登出(本地清了才算退出)
    if let (Some(url), Some(refresh)) = (
        effective_server_url(&store)?,
        meta_nonempty(&store, META_REFRESH)?,
    ) {
        // 登出是尽力而为(结果不阻断):超时由 10s 统一到共享客户端的 15s
        let client = shared_client(false).clone();
        let _ = client
            .post(format!("{url}/v1/auth/logout"))
            .json(&serde_json::json!({ "refresh_token": refresh }))
            .send()
            .await;
    }
    clear_auth(&store)
}

/// refresh 单飞锁(2026-12-26 掉登录根因修复):账号页 onMount 并发多个
/// authed_fetch,access 过期时同时 401 → 同时 refresh。服务端轮换制有
/// 原子消费闸(「已消费或吊销的旧 token 不得二次换发」),并发第二个必
/// 失败 → 失败方 clear_auth 直接掉登录。单飞让并发共享同一次轮换;
/// 拿锁后重读 meta —— 前一个刷新者可能已完成,直接用它的最新 refresh。
/// (async 临界区,必须 tokio Mutex —— std 锁不可跨 await。)
static REFRESH_LOCK: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());

/// access token 过期后的刷新(refresh 轮换):成功返回新 access 并落 meta;
/// 失败清空本地登录态(强制重新登录)。
async fn refresh_access(client: &reqwest::Client, store: &SqliteStore) -> Result<String, String> {
    let _guard = REFRESH_LOCK.lock().await;
    let url = effective_server_url(store)?.ok_or("未配置同步服务器")?;
    let refresh = meta_nonempty(store, META_REFRESH)?.ok_or("登录已过期,请重新登录".to_string())?;
    let resp = client
        .post(format!("{url}/v1/auth/refresh"))
        .json(&serde_json::json!({ "refresh_token": refresh }))
        .send()
        .await
        .map_err(|e| format!("刷新登录态失败: {e}"))?;
    let status = resp.status();
    let text = resp.text().await.unwrap_or_default();
    if !status.is_success() {
        clear_auth(store)?;
        return Err("登录已过期,请到「账号」页重新登录".to_string());
    }
    let tokens: AuthTokensResp =
        serde_json::from_str(&text).map_err(|e| format!("刷新响应解析失败: {e}"))?;
    store
        .set_meta(META_ACCESS, &tokens.access_token)
        .map_err(es)?;
    store
        .set_meta(META_REFRESH, &tokens.refresh_token)
        .map_err(es)?;
    Ok(tokens.access_token)
}

/// 发 sync 请求:账号 access token 优先,未登录回落静态 token;
/// 401 且在账号模式 → 自动 refresh 一次并重试(refresh 失败则要求重新登录)。
async fn post_with_auto_refresh<T, R>(
    client: &reqwest::Client,
    url: &str,
    store: &SqliteStore,
    static_token: &Option<String>,
    body: &T,
) -> Result<R, String>
where
    T: serde::Serialize,
    R: serde::de::DeserializeOwned,
{
    let access = meta_nonempty(store, META_ACCESS)?;
    let token = access
        .clone()
        .or_else(|| static_token.clone())
        .ok_or("未配置访问令牌(登录账号,或填写静态 Token)")?;
    match post_json::<T, R>(client, url, &token, body).await {
        Ok(v) => Ok(v),
        Err(e) if e.status == Some(401) && access.is_some() => {
            let new_access = refresh_access(client, store).await?;
            post_json::<T, R>(client, url, &new_access, body)
                .await
                .map_err(|e| e.msg)
        }
        Err(e) => Err(e.msg),
    }
}

async fn post_json<T, R>(
    client: &reqwest::Client,
    url: &str,
    token: &str,
    body: &T,
) -> Result<R, ReqErr>
where
    T: serde::Serialize,
    R: serde::de::DeserializeOwned,
{
    let resp = client
        .post(url)
        .bearer_auth(token)
        .json(body)
        .send()
        .await
        .map_err(|e| ReqErr {
            status: None,
            msg: format!("网络错误: {e}"),
        })?;
    let status = resp.status();
    let text = resp.text().await.map_err(|e| ReqErr {
        status: None,
        msg: format!("读取响应失败: {e}"),
    })?;
    if !status.is_success() {
        return Err(ReqErr {
            status: Some(status.as_u16()),
            msg: format!("服务器返回 {status}: {text}"),
        });
    }
    serde_json::from_str(&text).map_err(|e| ReqErr {
        status: None,
        msg: format!("响应解析失败: {e}"),
    })
}

// === P1c:账号完善 —— 改密码 / 会话管理 =======================================

/// 服务端 SessionInfo 镜像(serde snake_case)。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SessionInfo {
    pub id: i64,
    pub device_id: String,
    pub device_name: String,
    pub created_ms: i64,
    pub expires_ms: i64,
    /// 是否本机当前会话(不可自我踢出)
    pub current: bool,
}

/// 会话类请求的公共前奏:拿 url/client/refresh,refresh 缺失 = 未登录。
async fn session_context(store: &SqliteStore) -> Result<(String, reqwest::Client, String), String> {
    let url = effective_server_url(store)?.ok_or("未配置同步服务器")?;
    let refresh = meta_nonempty(store, META_REFRESH)?.ok_or("尚未登录账号".to_string())?;
    let client = shared_client(false).clone();
    Ok((url, client, refresh))
}

#[tauri::command]
pub async fn auth_change_password(
    old_password: String,
    new_password: String,
    state: State<'_, AppState>,
) -> Result<AuthStatus, String> {
    let store = state.store.clone();
    let url = effective_server_url(&store)?.ok_or("未配置同步服务器")?;
    let access = meta_nonempty(&store, META_ACCESS)?.ok_or("尚未登录账号".to_string())?;
    let client = shared_client(false).clone();
    let (device_id, device_name) = device_report(&store);
    let body = serde_json::json!({
        "old_password": old_password, "new_password": new_password,
        "device_id": device_id, "device_name": device_name,
    });
    let resp = post_json::<_, AuthTokensResp>(
        &client,
        &format!("{url}/v1/auth/change-password"),
        &access,
        &body,
    )
    .await
    .map_err(|e| e.msg)?;
    // 服务端已全端踢出并给本机签发新对:替换本地令牌,自己不掉线
    if resp.user_id != store.local_user_id().to_string() {
        return Err("服务端返回了异常的账号归属,已忽略".to_string());
    }
    store
        .set_meta(META_ACCESS, &resp.access_token)
        .map_err(es)?;
    store
        .set_meta(META_REFRESH, &resp.refresh_token)
        .map_err(es)?;
    store.set_meta(META_AUTH_USER, &resp.username).map_err(es)?;
    Ok(AuthStatus {
        username: resp.username,
        user_id: resp.user_id,
    })
}

#[tauri::command]
pub async fn auth_list_sessions(state: State<'_, AppState>) -> Result<Vec<SessionInfo>, String> {
    let store = state.store.clone();
    let (url, client, refresh) = session_context(&store).await?;
    let body = serde_json::json!({ "refresh_token": refresh });
    let sessions =
        post_json::<_, Vec<SessionInfo>>(&client, &format!("{url}/v1/auth/sessions"), "", &body)
            .await
            .map_err(|e| e.msg)?;
    Ok(sessions)
}

#[tauri::command]
pub async fn auth_revoke_session(id: i64, state: State<'_, AppState>) -> Result<(), String> {
    let store = state.store.clone();
    let (url, client, refresh) = session_context(&store).await?;
    let body = serde_json::json!({ "refresh_token": refresh, "revoke_id": id });
    post_json::<_, serde_json::Value>(
        &client,
        &format!("{url}/v1/auth/sessions/revoke"),
        "",
        &body,
    )
    .await
    .map_err(|e| e.msg)?;
    Ok(())
}

#[tauri::command]
pub async fn auth_revoke_others(state: State<'_, AppState>) -> Result<u64, String> {
    let store = state.store.clone();
    let (url, client, refresh) = session_context(&store).await?;
    let body = serde_json::json!({ "refresh_token": refresh });
    let resp = post_json::<_, serde_json::Value>(
        &client,
        &format!("{url}/v1/auth/sessions/revoke-others"),
        "",
        &body,
    )
    .await
    .map_err(|e| e.msg)?;
    Ok(resp.get("revoked").and_then(|v| v.as_u64()).unwrap_or(0))
}

// === P1d:邮箱渠道命令(验证码/邮箱注册登录/找回/换绑/资料/用户名) ==============

/// 服务端结构化错误信封镜像(`errors::ApiErr`)。
#[derive(Debug, Deserialize)]
struct AccountErrorEnvelope {
    error: AccountErrorBody,
}
#[derive(Debug, Deserialize)]
struct AccountErrorBody {
    #[allow(dead_code)]
    code: String,
    message: String,
}

/// 桌面侧资料快照(auth_get_profile 镜像,serde snake_case)。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AccountProfile {
    pub user_id: String,
    pub username: String,
    pub display_name: String,
    /// 个性签名(≤50 字,可空串)。
    /// serde(default):旧服务端(签名功能之前)的 profile 响应没有此字段,
    /// 容忍缺失 = 版本偏差时 UI 降级而不是整个资料加载失败(2026-08-22 实测坑)
    #[serde(default)]
    pub bio: String,
    pub email: Option<String>,
    pub email_verified: bool,
    pub created_ms: i64,
    pub password_changed_ms: Option<i64>,
    /// 非空 = 注销申请中(冷静期起算时间);旧服务端无此字段 → None
    #[serde(default)]
    pub deletion_requested_ms: Option<i64>,
}

#[derive(Debug, Deserialize)]
struct SendCodeResp {
    #[allow(dead_code)]
    ok: bool,
    #[allow(dead_code)]
    expires_in: i64,
}

/// 冲突日志保留期(2026-09-14):成功同步后清理 30 天前的条目。
const CONFLICT_RETENTION_MS: i64 = 30 * 24 * 3600 * 1000;

/// 共享 HTTP 客户端(2026-09-14):此前每个 auth/sync 请求新建 Client,
/// 白白丢掉连接池与 TLS 会话复用。两档超时:同步批量大传输 30s,其余 15s。
/// 调用侧 `.clone()` 只复制句柄(Arc 内核,引用计数自增)。
fn shared_client(sync_timeout: bool) -> &'static reqwest::Client {
    static SYNC: OnceLock<reqwest::Client> = OnceLock::new();
    static PLAIN: OnceLock<reqwest::Client> = OnceLock::new();
    let (cell, secs) = if sync_timeout {
        (&SYNC, 30)
    } else {
        (&PLAIN, 15)
    };
    cell.get_or_init(|| {
        reqwest::Client::builder()
            .timeout(std::time::Duration::from_secs(secs))
            .build()
            // 仅 TLS 后端初始化失败才可能炸;rustls 纯 Rust 实现,实际不可达
            .expect("build shared reqwest client")
    })
}

fn short_client() -> Result<reqwest::Client, String> {
    Ok(shared_client(false).clone())
}

fn account_url(store: &SqliteStore, path: &str) -> Result<String, String> {
    let url = effective_server_url(store)?.ok_or("未配置同步服务器(设置 → 数据同步)")?;
    Ok(format!("{url}{path}"))
}

/// 把非 2xx 响应转可读错误:优先解结构化信封(message),回落原文。
fn api_error_text(status: reqwest::StatusCode, text: &str) -> String {
    if let Ok(env) = serde_json::from_str::<AccountErrorEnvelope>(text) {
        return env.error.message;
    }
    format!("服务器返回 {status}: {text}")
}

/// POST 账号端点(bearer 可选:注册类请求带运维静态 Token 触发首账号采纳)。
async fn post_account<T, R>(
    store: &SqliteStore,
    path: &str,
    body: &T,
    bearer: Option<&str>,
) -> Result<R, String>
where
    T: serde::Serialize,
    R: serde::de::DeserializeOwned,
{
    let mut req = short_client()?.post(account_url(store, path)?).json(body);
    if let Some(b) = bearer {
        req = req.bearer_auth(b);
    }
    let resp = req.send().await.map_err(|e| format!("网络错误: {e}"))?;
    let status = resp.status();
    let text = resp.text().await.unwrap_or_default();
    if !status.is_success() {
        return Err(api_error_text(status, &text));
    }
    serde_json::from_str(&text).map_err(|e| format!("响应解析失败: {e}"))
}

/// 已认证账号请求公共底座:任意 HTTP 方法 + 可选 JSON body。
/// **401 → 自动 refresh 一次并重试**(access 15 分钟过期,与同步链路同语义;
/// refresh 失败由 refresh_access 清空本地登录态并提示重新登录)。
/// 2026-08-23 实测坑:头像/资料等命令原先直发旧 access,登录超 15 分钟后
/// 全部报 invalid token —— 统一走此函数根治。
async fn authed_fetch(
    store: &SqliteStore,
    method: reqwest::Method,
    path: &str,
    body: Option<&serde_json::Value>,
) -> Result<(reqwest::StatusCode, String), String> {
    let client = short_client()?;
    let url = account_url(store, path)?;
    let access = meta_nonempty(store, META_ACCESS)?.ok_or("尚未登录账号".to_string())?;

    let build = |token: &str| -> reqwest::RequestBuilder {
        let mut req = client.request(method.clone(), &url).bearer_auth(token);
        if let Some(b) = body {
            req = req.json(b);
        }
        req
    };

    let resp = build(&access)
        .send()
        .await
        .map_err(|e| format!("网络错误: {e}"))?;
    let status = resp.status();
    let text = resp.text().await.unwrap_or_default();
    if status.as_u16() != 401 {
        return Ok((status, text));
    }
    // access 过期:refresh 轮换一次,重试
    let new_access = refresh_access(&client, store).await?;
    let resp = build(&new_access)
        .send()
        .await
        .map_err(|e| format!("网络错误: {e}"))?;
    let status = resp.status();
    let text = resp.text().await.unwrap_or_default();
    Ok((status, text))
}

/// POST 账号端点(Bearer access,账号登录态;401 自动刷新)。
async fn post_account_authed<T, R>(store: &SqliteStore, path: &str, body: &T) -> Result<R, String>
where
    T: serde::Serialize,
    R: serde::de::DeserializeOwned,
{
    let value = serde_json::to_value(body).map_err(|e| format!("请求序列化失败: {e}"))?;
    let (status, text) = authed_fetch(store, reqwest::Method::POST, path, Some(&value)).await?;
    if !status.is_success() {
        return Err(api_error_text(status, &text));
    }
    serde_json::from_str(&text).map_err(|e| format!("响应解析失败: {e}"))
}

#[tauri::command]
pub async fn auth_send_email_code(
    email: String,
    purpose: String,
    state: State<'_, AppState>,
) -> Result<(), String> {
    let store = state.store.clone();
    let body = serde_json::json!({ "email": email.trim(), "purpose": purpose });
    post_account::<_, SendCodeResp>(&store, "/v1/auth/email/send-code", &body, None).await?;
    Ok(())
}

#[tauri::command]
pub async fn auth_register_email(
    email: String,
    code: String,
    password: String,
    agreed_agreements: Option<Vec<AgreedAgreementItem>>,
    state: State<'_, AppState>,
) -> Result<AuthStatus, String> {
    let store = state.store.clone();
    let (device_id, device_name) = device_report(&store);
    let mut body = serde_json::json!({
        "email": email.trim(), "code": code.trim(), "password": password,
        "device_id": device_id, "device_name": device_name,
    });
    // 同意项非空才带字段(与 auth_register 同语义;服务端注册路径
    // 先 validate_consents 再建号,版本过期整单 400 不消费验证码)
    if let Some(items) = agreed_agreements.filter(|v| !v.is_empty()) {
        body["agreed_agreements"] =
            serde_json::to_value(&items).map_err(|e| format!("请求序列化失败: {e}"))?;
    }
    // 注册请求可选携带运维静态 Token:服务端据此在 users 为空时把新账号 id
    // 设为 SYNC_USER_ID(首账号采纳)。Token 现为可选 —— managed 版 meta 无
    // Token,owner 账号改由服务器侧预建(采纳一次性完成);漏带则开出全新
    // UUID 账号,在桌面会被归属守卫拒绝(2026-08-22 实测踩坑)。
    let op_token = meta_nonempty(&store, META_TOKEN).ok().flatten();
    let tokens: AuthTokensResp = post_account(
        &store,
        "/v1/auth/register-email",
        &body,
        op_token.as_deref(),
    )
    .await?;
    save_tokens(&store, tokens)
}

#[tauri::command]
pub async fn auth_login_email(
    email: String,
    password: String,
    state: State<'_, AppState>,
) -> Result<AuthStatus, String> {
    let store = state.store.clone();
    let (device_id, device_name) = device_report(&store);
    let body = serde_json::json!({
        "email": email.trim(), "password": password,
        "device_id": device_id, "device_name": device_name,
    });
    let tokens: AuthTokensResp = post_account(&store, "/v1/auth/login-email", &body, None).await?;
    save_tokens(&store, tokens)
}

#[tauri::command]
pub async fn auth_reset_password(
    email: String,
    code: String,
    new_password: String,
    state: State<'_, AppState>,
) -> Result<(), String> {
    let store = state.store.clone();
    let body = serde_json::json!({
        "email": email.trim(), "code": code.trim(), "new_password": new_password,
    });
    post_account::<_, serde_json::Value>(&store, "/v1/auth/reset-password", &body, None).await?;
    Ok(())
}

#[tauri::command]
pub async fn auth_bind_email(
    email: String,
    code: String,
    password: String,
    state: State<'_, AppState>,
) -> Result<(), String> {
    let store = state.store.clone();
    let body = serde_json::json!({
        "email": email.trim(), "code": code.trim(), "password": password,
    });
    post_account_authed::<_, serde_json::Value>(&store, "/v1/auth/email/bind", &body).await?;
    Ok(())
}

#[tauri::command]
pub async fn auth_get_profile(state: State<'_, AppState>) -> Result<AccountProfile, String> {
    let store = state.store.clone();
    let (status, text) =
        authed_fetch(&store, reqwest::Method::GET, "/v1/auth/profile", None).await?;
    if !status.is_success() {
        return Err(api_error_text(status, &text));
    }
    serde_json::from_str(&text).map_err(|e| format!("响应解析失败: {e}"))
}

#[tauri::command]
pub async fn auth_update_profile(
    display_name: Option<String>,
    bio: Option<String>,
    state: State<'_, AppState>,
) -> Result<(), String> {
    let store = state.store.clone();
    // 两字段都可选:传了才改(None 序列化为 null,服务端保持原值)
    let body = serde_json::json!({ "display_name": display_name, "bio": bio });
    post_account_authed::<_, serde_json::Value>(&store, "/v1/auth/profile", &body).await?;
    Ok(())
}

/// 申请注销(验当前密码;已绑验证邮箱的账号还须 purpose=delete 验证码)。
#[tauri::command]
pub async fn auth_request_deletion(
    password: String,
    code: Option<String>,
    state: State<'_, AppState>,
) -> Result<(), String> {
    let store = state.store.clone();
    let body = serde_json::json!({ "password": password, "code": code });
    post_account_authed::<_, serde_json::Value>(&store, "/v1/auth/deletion/request", &body).await?;
    Ok(())
}

/// 冷静期内撤销注销申请(验当前密码)。
#[tauri::command]
pub async fn auth_cancel_deletion(
    password: String,
    state: State<'_, AppState>,
) -> Result<(), String> {
    let store = state.store.clone();
    let body = serde_json::json!({ "password": password });
    post_account_authed::<_, serde_json::Value>(&store, "/v1/auth/deletion/cancel", &body).await?;
    Ok(())
}

#[tauri::command]
pub async fn auth_update_username(
    username: String,
    password: String,
    state: State<'_, AppState>,
) -> Result<AuthStatus, String> {
    let store = state.store.clone();
    let body = serde_json::json!({ "username": username.trim(), "password": password });
    // 服务端:验密码 + 其他设备全下线 + 给本机新令牌对 → 落库替换
    let tokens: AuthTokensResp = post_account_authed(&store, "/v1/auth/username", &body).await?;
    save_tokens(&store, tokens)
}

// === P1d:头像 + 数据导出 =====================================================

#[derive(Debug, Deserialize)]
struct AvatarResp {
    avatar_base64: Option<String>,
    mime: Option<String>,
}

/// 依魔法字节判断图片类型(不信任扩展名)。
fn sniff_image_mime(bytes: &[u8]) -> Option<&'static str> {
    match bytes {
        [0xFF, 0xD8, 0xFF, ..] => Some("image/jpeg"),
        [0x89, b'P', b'N', b'G', ..] => Some("image/png"),
        _ => None,
    }
}

/// 上传/替换头像:读取本地图片文件,魔法字节核验 + 2MB 上限,base64 POST。
#[tauri::command]
pub async fn auth_set_avatar(path: String, state: State<'_, AppState>) -> Result<(), String> {
    use base64::Engine as _;
    let store = state.store.clone();
    // 文件 I/O 移到阻塞线程池(2026-09-15 批 4d):async fn 里直呼 std::fs
    // 会卡住 tokio worker
    let bytes = tauri::async_runtime::spawn_blocking(move || {
        std::fs::read(&path).map_err(|e| format!("读取图片失败: {e}"))
    })
    .await
    .map_err(|e| format!("读取图片失败: {e}"))??;
    let Some(mime) = sniff_image_mime(&bytes) else {
        return Err("头像仅支持 JPG/PNG".into());
    };
    if bytes.len() > 2 * 1024 * 1024 {
        return Err("头像文件需在 2MB 以内".into());
    }
    let body = serde_json::json!({
        "avatar_base64": base64::engine::general_purpose::STANDARD.encode(&bytes),
        "mime": mime,
    });
    post_account_authed::<_, serde_json::Value>(&store, "/v1/auth/avatar", &body).await?;
    Ok(())
}

/// 取头像:成功返回 `data:` URL(前端直接 <img src>);无头像返回 None。
#[tauri::command]
pub async fn auth_get_avatar(state: State<'_, AppState>) -> Result<Option<String>, String> {
    let store = state.store.clone();
    let (status, text) =
        authed_fetch(&store, reqwest::Method::GET, "/v1/auth/avatar", None).await?;
    if !status.is_success() {
        return Err(api_error_text(status, &text));
    }
    let av: AvatarResp = serde_json::from_str(&text).map_err(|e| format!("响应解析失败: {e}"))?;
    Ok(match (av.avatar_base64, av.mime) {
        (Some(b64), Some(mime)) => Some(format!("data:{mime};base64,{b64}")),
        _ => None,
    })
}

/// 移除头像(幂等)。
#[tauri::command]
pub async fn auth_delete_avatar(state: State<'_, AppState>) -> Result<(), String> {
    let store = state.store.clone();
    let (status, text) =
        authed_fetch(&store, reqwest::Method::DELETE, "/v1/auth/avatar", None).await?;
    if !status.is_success() {
        return Err(api_error_text(status, &text));
    }
    Ok(())
}

/// 导出账号全部云端数据到 JSON 文件(注销前备份;path 由前端保存对话框取得)。
#[tauri::command]
pub async fn auth_export_data(path: String, state: State<'_, AppState>) -> Result<(), String> {
    let store = state.store.clone();
    let (status, text) =
        authed_fetch(&store, reqwest::Method::GET, "/v1/auth/export", None).await?;
    if !status.is_success() {
        return Err(api_error_text(status, &text));
    }
    let pretty = serde_json::to_string_pretty(
        &serde_json::from_str::<serde_json::Value>(&text)
            .map_err(|e| format!("响应解析失败: {e}"))?,
    )
    .map_err(|e| format!("格式化失败: {e}"))?;
    // 写盘移到阻塞线程池(2026-09-15 批 4d,导出可能是数 MB JSON)
    tauri::async_runtime::spawn_blocking(move || {
        std::fs::write(&path, pretty).map_err(|e| format!("写文件失败: {e}"))
    })
    .await
    .map_err(|e| format!("写文件失败: {e}"))??;
    Ok(())
}

// === 登录记录(P1d)=========================================================

/// 服务端 LoginLogItem 镜像(serde snake_case)。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LoginLogItem {
    pub created_ms: i64,
    #[allow(dead_code)] // 审计字段,前端展示用 device_name
    pub device_id: String,
    pub device_name: String,
    pub ip: String,
    pub method: String,
    pub ok: bool,
    pub detail: String,
}

/// 本人最近 50 条登录记录(含失败)。
#[tauri::command]
pub async fn auth_get_login_logs(state: State<'_, AppState>) -> Result<Vec<LoginLogItem>, String> {
    let store = state.store.clone();
    let (status, text) =
        authed_fetch(&store, reqwest::Method::GET, "/v1/auth/login-logs", None).await?;
    if !status.is_success() {
        return Err(api_error_text(status, &text));
    }
    serde_json::from_str(&text).map_err(|e| format!("响应解析失败: {e}"))
}

// === 协议合规批:公开协议拉取 + 注册同意透传 + 登录态补报 =====================

/// 服务端 agreement_handlers::parse_type 的 5 slug 同名单(桌面侧复制一份做
/// URL 参数白名单校验;非法 slug 拒绝发请求,防路径注入)。
const AGREEMENT_TYPES: [&str; 5] = [
    "service_agreement",
    "privacy_policy",
    "collection_list",
    "sdk_shared_list",
    "permissions_guide",
];

/// 注册/补报携带的同意项(与服务端 agreement_handlers::AgreedAgreementItem 镜像)。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AgreedAgreementItem {
    pub agreement_type: String,
    pub version: i32,
}

/// 公开协议清单项(GET /api/public/agreements;每 type 只回当前 published 一条)。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AgreementSummary {
    pub agreement_type: String,
    pub version: i32,
    pub title: String,
    /// 英文标题(单版本双渲染;serde default → 对未升级旧 server 兼容,空则回退 title)
    #[serde(default)]
    pub title_en: String,
    /// 服务端声明 Option(理论恒有值);桌面侧原样透传
    pub published_ms: Option<i64>,
}

/// 协议全文(GET /api/public/agreements/{ty};content_html 服务端渲染+净化)。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AgreementDetail {
    pub agreement_type: String,
    pub version: i32,
    pub title: String,
    /// UI 渲染 content_html;md 留作降级展示通道(净化渲染服务端专属)
    #[allow(dead_code)]
    pub content_md: String,
    pub content_html: String,
    /// 英文版(单版本双渲染;serde default → 对未升级旧 server 兼容,空则回退 zh)
    #[serde(default)]
    pub title_en: String,
    #[serde(default)]
    #[allow(dead_code)]
    pub content_md_en: String,
    #[serde(default)]
    pub content_html_en: String,
    pub published_ms: Option<i64>,
}

/// 无鉴权 GET 公开端点(协议要在登录前可读;未配置服务器给出可操作错误)。
async fn public_get<R: serde::de::DeserializeOwned>(
    store: &SqliteStore,
    path: &str,
) -> Result<R, String> {
    let url = effective_server_url(store)?.ok_or("未配置同步服务器(设置 → 数据同步)")?;
    let client = shared_client(false).clone();
    let resp = client
        .get(format!("{url}{path}"))
        .send()
        .await
        .map_err(|e| format!("网络错误: {e}"))?;
    let status = resp.status();
    let text = resp
        .text()
        .await
        .map_err(|e| format!("读取响应失败: {e}"))?;
    if !status.is_success() {
        return Err(api_error_text(status, &text));
    }
    serde_json::from_str(&text).map_err(|e| format!("响应解析失败: {e}"))
}

/// 当前已发布的协议清单(fail-open 数据源:拉取失败/为空 → UI 隐藏勾选行)。
#[tauri::command]
pub async fn agreements_list(state: State<'_, AppState>) -> Result<Vec<AgreementSummary>, String> {
    let store = state.store.clone();
    #[derive(Deserialize)]
    struct ListResp {
        items: Vec<AgreementSummary>,
    }
    let r: ListResp = public_get(&store, "/api/public/agreements").await?;
    Ok(r.items)
}

/// 协议全文(slug 白名单校验后转发公开端点)。
#[tauri::command]
pub async fn agreement_get(
    agreement_type: String,
    state: State<'_, AppState>,
) -> Result<AgreementDetail, String> {
    let store = state.store.clone();
    let ty = agreement_type.trim();
    if !AGREEMENT_TYPES.contains(&ty) {
        return Err(format!("未知协议类型: {ty}"));
    }
    public_get(&store, &format!("/api/public/agreements/{ty}")).await
}

/// 登录态补报同意(注册后协议又发新版时,登录页重勾后补记留痕)。
#[tauri::command]
pub async fn agreement_consent(
    items: Vec<AgreedAgreementItem>,
    state: State<'_, AppState>,
) -> Result<(), String> {
    let store = state.store.clone();
    post_account_authed::<_, serde_json::Value>(
        &store,
        "/v1/auth/agreements/consent",
        &serde_json::json!({ "items": items }),
    )
    .await?;
    Ok(())
}

#[cfg(test)]
mod ownership_guard_tests {
    //! 归属守卫 + 空库自动采纳(2026-12-24):受管桌面全新设备首登死锁的回归防线。
    use super::*;
    use pomoflow_core::model::Task;

    fn tokens_of(user_id: &str) -> AuthTokensResp {
        AuthTokensResp {
            user_id: user_id.into(),
            username: "tester".into(),
            access_token: "access".into(),
            refresh_token: "refresh".into(),
        }
    }

    #[test]
    fn empty_store_adopts_first_account() {
        let store = SqliteStore::open_in_memory().unwrap();
        let st = save_tokens(&store, tokens_of("2741f089-df02-49ac-9c3a-5cabed030ea6")).unwrap();
        assert_eq!(st.user_id, "2741f089-df02-49ac-9c3a-5cabed030ea6");
        // 内存与 meta 同批一致 —— 否则采纳后同会话同步仍带旧 id 被 403
        assert_eq!(
            store.local_user_id().as_str(),
            "2741f089-df02-49ac-9c3a-5cabed030ea6"
        );
        assert_eq!(
            store.get_meta("user_id").unwrap().as_deref(),
            Some("2741f089-df02-49ac-9c3a-5cabed030ea6")
        );
        // 采纳不是一次性:同账号再次落库直接通过
        save_tokens(&store, tokens_of("2741f089-df02-49ac-9c3a-5cabed030ea6")).unwrap();
    }

    #[test]
    fn store_with_data_rejects_foreign_account() {
        let store = SqliteStore::open_in_memory().unwrap();
        store.upsert_task(Task::new("旧数据")).unwrap();
        let err =
            save_tokens(&store, tokens_of("11111111-2222-4333-8444-555555555555")).unwrap_err();
        assert!(err.contains("归属不一致"));
        // 守卫拒绝后本地数据归属不得被改写
        assert_ne!(
            store.local_user_id().as_str(),
            "11111111-2222-4333-8444-555555555555"
        );
    }
}
