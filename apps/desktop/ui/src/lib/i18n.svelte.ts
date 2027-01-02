//! i18n 语言 store —— 「跟随系统 / 中文 / English」三选。localStorage 持久化,Svelte 5 runes。
//!
//! 设计要点(参照 settings.svelte.ts 模式,平移 v1 LanguageContext + useT() 语义):
//! - 模块级 `$state` 持有「语言设置」与「生效语言」两个值:设置是存储值
//!   (`'system' | 'zh' | 'en'`,设置页高亮用),生效语言是解析结果
//!   (`'zh' | 'en'`,词典查找用)。存值 `system` 时每次 setLang / 启动都按
//!   当前系统语言重新解析,不缓存系统快照。
//! - localStorage key 与 v1 相同(`pomoflow-lang`)。**缺值/非法 → `system`**
//!   (新默认;已存 zh/en 的存量用户不受影响,显式选择永久生效)。
//! - setLang 同步 `document.documentElement.lang`,便于辅助技术与浏览器。
//! - `fmt(tpl, vars)` 是 v1 同款占位符替换(字面替换 `{key}` 的所有出现),
//!   供 journal/monthPanel/colorAria 等带参文案使用。

import { DEFAULT_LANG, DICTS, type Dict, type Lang } from "./i18n";

const STORAGE_KEY = "pomoflow-lang";

/** 语言设置(存储值):跟随系统 / 中文 / English。 */
export type LangSetting = "system" | Lang;

/// 检测系统语言:navigator.language 以 zh 开头(zh-CN/zh-TW/…)→ zh,否则 en。
/// navigator 不可用(异常环境)回落 DEFAULT_LANG。
export function detectSystemLang(): Lang {
  try {
    if (typeof navigator !== "undefined" && navigator.language) {
      return navigator.language.toLowerCase().startsWith("zh") ? "zh" : "en";
    }
  } catch {
    /* ignore */
  }
  return DEFAULT_LANG;
}

function loadSetting(): LangSetting {
  if (typeof localStorage === "undefined") return "system";
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (raw === "system" || raw === "en" || raw === "zh") return raw;
  } catch {
    /* ignore */
  }
  return "system";
}

function resolve(setting: LangSetting): Lang {
  return setting === "system" ? detectSystemLang() : setting;
}

// 模块加载时:读设置 → 解析生效语言(两个都是响应式源)。
const initialSetting = loadSetting();
let _setting = $state<LangSetting>(initialSetting);
let _lang = $state<Lang>(resolve(initialSetting));

/// 当前语言设置(存储值,含 `'system'`)。设置页高亮当前卡片用。
export function getLangSetting(): LangSetting {
  return _setting;
}

/// 生效语言(zh/en):`system` 设置下 = 检测到的系统语言。
export function getLang(): Lang {
  return _lang;
}

/// 设置语言:更新两个响应式状态 + 落盘 + 同步 `<html lang>`。
/// `system` 每次都按当前系统语言重新解析(不缓存快照)。
export function setLang(s: LangSetting): void {
  _setting = s;
  _lang = resolve(s);
  if (typeof localStorage !== "undefined") {
    try {
      localStorage.setItem(STORAGE_KEY, s);
    } catch {
      /* ignore */
    }
  }
  if (typeof document !== "undefined") {
    document.documentElement.lang = _lang;
  }
}

/// 当前词典对象。组件里 `const t = $derived(getDict())`。
export function getDict(): Dict {
  return DICTS[_lang];
}

/// t() = getDict() 的短别名(对应 v1 useT() 习惯):`const t = $derived(t())`。
export const t = getDict;

/// 模板占位符替换:fmt("颜色 {color}", { color: "#fff" }) → "颜色 #fff"。
/// v1 同款语义:按 `{key}` 字面替换所有出现,值支持 string | number。
export function fmt(tpl: string, vars: Record<string, string | number>): string {
  return Object.entries(vars).reduce(
    (s, [k, v]) => s.split(`{${k}}`).join(String(v)),
    tpl,
  );
}

// 模块加载时同步一次 `<html lang>`(v1 由 Provider 挂载时的 effect 完成)。
if (typeof document !== "undefined") {
  document.documentElement.lang = _lang;
}
