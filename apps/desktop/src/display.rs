//! 展示语言(品牌名)集中管理。
//!
//! 品牌名跟随 app 当前语言:zh 显示「时笺」,en 显示 PomoFlow。语言真相源在
//! UI(设置页三选:跟随系统/中文/English),生效语言经 `set_display_lang`
//! 命令推给 Rust;Rust 另把上次生效语言落盘(`display_lang` 文件,store 同
//! 目录),让托盘菜单 / AUMID 通知签名 / 损库通知从 t=0 就用正确语言(en
//! 用户不闪中文托盘)。文件缺失/非法回落 Zh(zh 为主市场)。
//!
//! 窗口标题不走这里:每页 `svelte:head` 的 document.title 经 App.svelte 的
//! MutationObserver 调 `set_window_title` 同步(tauri 2 的
//! `on_document_title_changed` 只有构建器方法,conf 创建的主窗口拿不到)。

use tauri::menu::{Menu, MenuItem};
use tauri::{AppHandle, Manager, State};

use crate::tray::TRAY_ID;

/// 展示语言(生效值,非设置值:「跟随系统」在 UI 侧解析后再推送)。
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum DisplayLang {
    Zh,
    En,
}

impl DisplayLang {
    pub fn parse(s: &str) -> Option<Self> {
        match s.trim() {
            "zh" => Some(Self::Zh),
            "en" => Some(Self::En),
            _ => None,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Zh => "zh",
            Self::En => "en",
        }
    }

    /// 品牌名:zh「时笺」/ en「PomoFlow」。
    pub fn brand(self) -> &'static str {
        match self {
            Self::Zh => "时笺",
            Self::En => "PomoFlow",
        }
    }

    /// 托盘「显示窗口」菜单文案。
    pub fn show_label(self) -> &'static str {
        match self {
            Self::Zh => "显示窗口",
            Self::En => "Show Window",
        }
    }

    /// 托盘「退出」菜单文案。
    pub fn quit_label(self) -> &'static str {
        match self {
            Self::Zh => "退出",
            Self::En => "Quit",
        }
    }
}

/// managed 状态:当前生效展示语言(`set_display_lang` 更新)。
pub struct DisplayLangState(pub std::sync::Mutex<DisplayLang>);

/// 持久化文件:store.db 同目录的 `display_lang`(内容 "zh"/"en")。
fn lang_file_path() -> std::path::PathBuf {
    crate::commands::store_path().with_file_name("display_lang")
}

/// 启动读取落盘的生效语言(只读不写;缺失/非法回落 Zh)。
pub fn load_lang() -> DisplayLang {
    std::fs::read_to_string(lang_file_path())
        .ok()
        .and_then(|s| DisplayLang::parse(&s))
        .unwrap_or(DisplayLang::Zh)
}

fn save_lang(lang: DisplayLang) {
    let path = lang_file_path();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    if let Err(e) = std::fs::write(&path, lang.as_str()) {
        log::warn!("save display_lang failed (continuing): {e}");
    }
}

/// 托盘菜单/tooltip 按语言重建(`set_menu` 替换 Menu 实例;事件按 id 路由,
/// `on_menu_event` 仍挂在 TrayIcon 上,不受实例替换影响)。
pub fn apply_tray(app: &AppHandle, lang: DisplayLang) -> tauri::Result<()> {
    let Some(tray) = app.tray_by_id(TRAY_ID) else {
        // 托盘尚未构建(启动早期推送):静默跳过,setup 会按 load_lang 建好
        return Ok(());
    };
    let show = MenuItem::with_id(app, "tray_show", lang.show_label(), true, None::<&str>)?;
    let quit = MenuItem::with_id(app, "tray_quit", lang.quit_label(), true, None::<&str>)?;
    let menu = Menu::with_items(app, &[&show, &quit])?;
    tray.set_menu(Some(menu))?;
    tray.set_tooltip(Some(lang.brand()))?;
    Ok(())
}

/// AUMID 通知签名显示名按语言重写(HKCU 覆盖写,失败仅告警,见 notify.rs)。
pub fn apply_aumid(app: &AppHandle, lang: DisplayLang) {
    crate::notify::register_aumid(&app.config().identifier, lang.brand());
}

/// UI 推送生效语言(启动 + 语言设置变化时调用):更新状态 + 落盘 +
/// 托盘/AUMID 即时刷新。
#[tauri::command]
pub fn set_display_lang(
    lang: String,
    app: AppHandle,
    state: State<'_, DisplayLangState>,
) -> Result<(), String> {
    let l = DisplayLang::parse(&lang).ok_or_else(|| format!("invalid display lang: {lang}"))?;
    *state.0.lock().expect("display lang mutex poisoned") = l;
    save_lang(l);
    apply_tray(&app, l).map_err(|e| format!("apply tray failed: {e}"))?;
    apply_aumid(&app, l);
    Ok(())
}

/// UI 推送原生窗口标题(document.title 变化时同步到任务栏/alt-tab)。
#[tauri::command]
pub fn set_window_title(app: AppHandle, title: String) {
    if let Some(w) = app.get_webview_window("main") {
        if let Err(e) = w.set_title(&title) {
            log::warn!("set window title failed: {e}");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::DisplayLang;

    #[test]
    fn parse_roundtrip_and_rejects_unknown() {
        assert_eq!(DisplayLang::parse("zh"), Some(DisplayLang::Zh));
        assert_eq!(DisplayLang::parse("en"), Some(DisplayLang::En));
        assert_eq!(DisplayLang::parse(" en \n"), Some(DisplayLang::En));
        assert_eq!(DisplayLang::parse("fr"), None);
        assert_eq!(DisplayLang::parse(""), None);
        for l in [DisplayLang::Zh, DisplayLang::En] {
            assert_eq!(DisplayLang::parse(l.as_str()), Some(l));
        }
    }

    #[test]
    fn brand_and_labels_follow_lang() {
        assert_eq!(DisplayLang::Zh.brand(), "时笺");
        assert_eq!(DisplayLang::En.brand(), "PomoFlow");
        assert_eq!(DisplayLang::Zh.show_label(), "显示窗口");
        assert_eq!(DisplayLang::En.show_label(), "Show Window");
        assert_eq!(DisplayLang::Zh.quit_label(), "退出");
        assert_eq!(DisplayLang::En.quit_label(), "Quit");
    }
}
