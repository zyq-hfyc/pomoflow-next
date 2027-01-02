//! PomoFlow 桌面端核心逻辑。
//!
//! P1.3:注册 Tauri commands + 启动时初始化 SQLite。
//! P1.4:init notification / autostart 插件 + 构建系统托盘。
//! P1.5:`SqliteStore` 已迁入 `pomoflow-core`,桌面端只 re-use。

use log::{error, info, warn};
use pomoflow_core::store::{migrate, SqliteStore};
use tauri_plugin_autostart::MacosLauncher;

use crate::commands::{ensure_parent, store_path, AppState};

pub mod commands;
pub mod display;
pub mod export;
pub mod migration;
pub mod notify;
pub mod repeat_service;
pub mod sync_client;
pub mod tray;

/// 迁移前把 db 复制为 `store.db.<YYYYmmdd_HHMMSS>.bak`(v1 `database.py::_backup_db` 对齐)。
///
/// 失败只告警不阻断 —— 备份是保险措施,不应阻止应用启动。
fn backup_store_file(path: &std::path::Path) {
    // WAL 模式下最近提交可能还在 <path>-wal 里:先 checkpoint 合并回主文件,
    // 保证 .bak 单文件即完整快照(2026-09-14 随 WAL 启用补上)。
    if let Err(e) = SqliteStore::checkpoint_wal_file(path) {
        warn!("store wal checkpoint failed (continuing): {e}");
    }
    let stamp = chrono::Local::now().format("%Y%m%d_%H%M%S");
    let backup = path.with_extension(format!("db.{stamp}.bak"));
    match std::fs::copy(path, &backup) {
        Ok(bytes) => info!(
            "store backed up to {} ({} bytes) before migration",
            backup.display(),
            bytes
        ),
        Err(e) => warn!("store backup failed (continuing): {e}"),
    }
}

/// Tauri app 启动入口。
pub fn run() {
    env_logger::Builder::from_env(env_logger::Env::default().default_filter_or("info"))
        .format_timestamp_millis()
        .init();

    info!("PomoFlow desktop starting (P1.4 tray + notification + autostart)...");

    // 展示语言(品牌名 时笺/PomoFlow,见 display.rs):读上次落盘的生效语言,
    // 让托盘/AUMID/损库通知从 t=0 就用正确语言;UI 起来后经 set_display_lang 推送
    let display_lang = display::load_lang();

    // managed 构建防呆(2026-11-20):烘焙地址缺失 = 发布流水线 secret 漏配,
    // 会产出「UI 隐藏配置但无地址可用」的废包 → 直接拒绝启动
    if sync_client::MANAGED_BUILD && sync_client::BAKED_SERVER_URL.is_none() {
        panic!("managed 构建缺少 POMOFLOW_DEFAULT_SERVER_URL(发布流水线 secret 漏配)");
    }

    // 1. 打开 SQLite(失败就直接 panic —— 桌面端存储是必要前提)。
    //    结构有版本化迁移:执行前先做 .bak 备份(v1 行为对齐)。
    let path = store_path();
    ensure_parent(&path);
    info!("opening store at {}", path.display());
    if migrate::needs_migration(&path) {
        backup_store_file(&path);
    }
    let store = match SqliteStore::open(&path) {
        Ok(s) => s,
        Err(e) => {
            // 自愈(2026-09-14):此前损坏的 DB 直接 panic,应用无法启动且无
            // 恢复路径。把损坏文件(连同 -wal/-shm)挪成 .corrupt-<时间戳>
            // 留作手工恢复,用全新库启动并发系统通知告知用户。
            error!("open sqlite store failed: {e}");
            let stamp = chrono::Local::now().format("%Y%m%d_%H%M%S");
            for suffix in ["", "-wal", "-shm"] {
                let mut from = path.clone().into_os_string();
                from.push(suffix);
                let from = std::path::PathBuf::from(from);
                if from.exists() {
                    let mut to = from.clone().into_os_string();
                    to.push(format!(".corrupt-{stamp}"));
                    let to = std::path::PathBuf::from(to);
                    match std::fs::rename(&from, &to) {
                        Ok(()) => warn!("corrupt store moved to {}", to.display()),
                        Err(re) => warn!("move corrupt store failed: {re}"),
                    }
                }
            }
            let (summary, body) = match display_lang {
                display::DisplayLang::En => (
                    display_lang.brand(),
                    "Data file error; started with a fresh database. The original file was kept (store.db.corrupt-*) and can be restored manually.",
                ),
                display::DisplayLang::Zh => (
                    display_lang.brand(),
                    "数据文件异常，已用全新数据库启动；原文件已保留（store.db.corrupt-*），可尝试手动恢复。",
                ),
            };
            let _ = notify_rust::Notification::new()
                .summary(summary)
                .body(body)
                .show();
            SqliteStore::open(&path).expect("open sqlite store after corruption recovery")
        }
    };
    // 手动/后台同步共用的串行化锁(P1b;锁本体随 setup 移交后台任务)
    let sync_lock = std::sync::Arc::new(tokio::sync::Mutex::new(()));
    let state = AppState {
        store: store.clone(),
        sync_lock: sync_lock.clone(),
    };

    // 2. 启动 Tauri + 注入 state + 注册 command handler + 加载插件
    tauri::Builder::default()
        .manage(state)
        .manage(display::DisplayLangState(std::sync::Mutex::new(
            display_lang,
        )))
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_dialog::init())
        // 检查更新(2026-11-22 批):updater 检查/下载/验签/静默安装,
        // process 提供 relaunch —— JS 侧编排腾讯式「静默下载 → 就绪提示 →
        // 用户决定重启」;dev 模式插件本身禁用 updater(不进启动路径)。
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_process::init())
        .plugin(tauri_plugin_autostart::init(
            MacosLauncher::LaunchAgent,
            // 静默启动:开机时不抢焦点,常驻托盘
            Some(vec!["--silent"]),
        ))
        .invoke_handler(tauri::generate_handler![
            commands::list_tasks,
            commands::get_task,
            commands::upsert_task,
            commands::delete_task,
            commands::list_deleted_tasks,
            commands::restore_task,
            commands::purge_task,
            commands::complete_task,
            commands::reopen_task,
            commands::list_projects,
            commands::upsert_project,
            commands::delete_project,
            commands::set_project_closed,
            commands::reorder_projects,
            commands::list_tags,
            commands::upsert_tag,
            commands::delete_tag,
            commands::reorder_tags,
            commands::list_tags_for_task,
            commands::set_tags_for_task,
            commands::start_pomodoro,
            commands::stop_pomodoro,
            commands::list_pomodoros,
            commands::get_daily_review,
            commands::upsert_daily_review,
            commands::list_daily_reviews,
            commands::delete_daily_review,
            commands::get_weekly_review,
            commands::upsert_weekly_review,
            commands::list_weekly_reviews,
            commands::delete_weekly_review,
            commands::get_monthly_review,
            commands::upsert_monthly_review,
            commands::delete_monthly_review,
            commands::get_yearly_review,
            commands::upsert_yearly_review,
            commands::delete_yearly_review,
            commands::list_subtasks_for_task,
            commands::upsert_subtask,
            commands::delete_subtask,
            commands::list_mottos,
            commands::upsert_motto,
            commands::delete_motto,
            commands::list_journals,
            commands::upsert_journal,
            commands::toggle_journal,
            commands::delete_journal,
            commands::get_notification_template,
            commands::upsert_notification_template,
            commands::today_completed_minutes,
            commands::stats_range,
            commands::stats_overview,
            commands::list_conflicts,
            commands::count_conflicts,
            commands::clear_conflicts,
            notify::send_notification,
            sync_client::get_sync_config,
            sync_client::set_sync_config,
            sync_client::get_sync_identity,
            sync_client::sync_now,
            sync_client::auth_register,
            sync_client::auth_login,
            sync_client::auth_logout,
            sync_client::auth_change_password,
            sync_client::auth_list_sessions,
            sync_client::auth_revoke_session,
            sync_client::auth_revoke_others,
            sync_client::auth_send_email_code,
            sync_client::auth_register_email,
            sync_client::auth_login_email,
            sync_client::auth_reset_password,
            sync_client::auth_bind_email,
            sync_client::auth_get_profile,
            sync_client::auth_update_profile,
            sync_client::auth_request_deletion,
            sync_client::auth_cancel_deletion,
            sync_client::auth_set_avatar,
            sync_client::auth_get_avatar,
            sync_client::auth_delete_avatar,
            sync_client::auth_export_data,
            sync_client::auth_get_login_logs,
            sync_client::auth_update_username,
            sync_client::agreements_list,
            sync_client::agreement_get,
            sync_client::agreement_consent,
            export::export_tasks_xlsx,
            migration::export_migration_json,
            migration::export_migration_xlsx,
            migration::import_migration,
            display::set_display_lang,
            display::set_window_title,
        ])
        .setup(move |app| {
            // 注册通知 AUMID 显示名:dev 模式下插件不给 toast 设 AUMID,
            // Windows 回落 PowerShell 标识 → 通知签名显示错误(见 notify.rs);
            // 显示名按展示语言(时笺/PomoFlow)
            notify::register_aumid(&app.config().identifier, display_lang.brand());
            info!("Tauri app setup complete, building tray...");
            tray::build(app, display_lang)?;
            // P1b:后台自动同步 —— 启动 3 秒后一次,之后每 30s 读配置、按间隔到期执行;
            // 开关/间隔改 meta 即生效(≤30s),无需重启
            sync_client::spawn_auto_sync(app.handle().clone(), store, sync_lock);
            info!("auto sync background task spawned");
            Ok(())
        })
        .run(tauri::generate_context!())
        .map_err(|e| error!("failed to run Tauri app: {e}"))
        .expect("error while running PomoFlow desktop");
}
