/**
 * 官网轻量 i18n(时笺批):zh 面 = 时笺,en 面 = PomoFlow。
 *
 * 设计(与桌面端 i18n.svelte.ts 同思路的 React 版):
 * - 模块级 store + useSyncExternalStore,不用 Context(词典对象引用按
 *   lang 稳定,切换时全树一次重渲染)。
 * - 语言仲裁:`?lang=` > localStorage('pomoflow-site-lang') > 浏览器语言
 *   (zh* → zh,其余 en);setLang 落盘并同步 <head>(title / html lang /
 *   meta description / og:*)。og:image、canonical 与语言无关,不动。
 */
import { useSyncExternalStore } from 'react'
import { en } from './i18n-en'
import { zh, type Dict } from './i18n-zh'

export type { Dict } from './i18n-zh'
export type Lang = 'zh' | 'en'

export const DICTS: Record<Lang, Dict> = { zh, en }

export const LANG_STORAGE_KEY = 'pomoflow-site-lang'

/**
 * 纯函数仲裁(便于单测):query / saved 只认 'zh'|'en' 字面值(其余一律
 * 视为无效继续往后落);导航语言按 zh* 前缀归一,其余(含 null)→ en。
 * 优先级:?lang= > localStorage > navigator.language。
 */
export function resolveLangFrom(
  query: string | null,
  saved: string | null,
  navLang: string | null,
): Lang {
  if (query === 'zh' || query === 'en') return query
  if (saved === 'zh' || saved === 'en') return saved
  if (navLang !== null && navLang.toLowerCase().startsWith('zh')) return 'zh'
  return 'en'
}

let current: Lang = 'zh' // boot 前的静态兜底;main.tsx render 前 bootI18n() 校正
const listeners = new Set<() => void>()

export function getLang(): Lang {
  return current
}

/** 把当前语言写进 <head>:title / html lang / description / og 文案。 */
export function applyHead(lang: Lang): void {
  if (typeof document === 'undefined') return
  const dict = DICTS[lang]
  document.title = dict.docTitle
  document.documentElement.lang = lang === 'zh' ? 'zh-CN' : 'en'
  const setMeta = (selector: string, content: string) => {
    document.head.querySelector(selector)?.setAttribute('content', content)
  }
  setMeta('meta[name="description"]', dict.metaDescription)
  setMeta('meta[property="og:site_name"]', dict.brand)
  setMeta('meta[property="og:title"]', dict.docTitle)
  setMeta('meta[property="og:description"]', dict.ogDescription)
}

/** 显式切换语言:更新 store + 落盘 + 同步 <head>。同值调用是 no-op。 */
export function setLang(lang: Lang): void {
  if (lang === current) return
  current = lang
  try {
    localStorage.setItem(LANG_STORAGE_KEY, lang)
  } catch {
    // 隐私模式等存不进就算了:退化为会话级选择
  }
  applyHead(lang)
  for (const listener of listeners) listener()
}

/**
 * 启动仲裁:main.tsx render 前调用一次。三个来源都可显式注入
 * (测试用它钉环境);缺省时从浏览器环境现取。
 */
export function bootI18n(input: {
  query?: string | null
  saved?: string | null
  navLang?: string | null
} = {}): void {
  const query =
    input.query !== undefined
      ? input.query
      : (new URLSearchParams(window.location.search).get('lang') ?? null)
  const saved =
    input.saved !== undefined
      ? input.saved
      : (() => {
          try {
            return localStorage.getItem(LANG_STORAGE_KEY)
          } catch {
            return null
          }
        })()
  const navLang = input.navLang !== undefined ? input.navLang : navigator.language

  current = resolveLangFrom(query, saved, navLang)
  applyHead(current)
}

export function subscribe(listener: () => void): () => void {
  listeners.add(listener)
  return () => {
    listeners.delete(listener)
  }
}

/** 当前语言的词典(useSyncExternalStore 快照按 lang 稳定,不抖渲染)。 */
export function useT(): Dict {
  return useSyncExternalStore(subscribe, () => DICTS[current])
}

/** 当前生效语言(语言切换按钮高亮用)。 */
export function useLang(): Lang {
  return useSyncExternalStore(subscribe, () => current)
}

/** '{size} · 下载' 这类占位符模板的替换 helper(全量替换,不转义)。 */
export function fmt(template: string, vars: Record<string, string | number>): string {
  return Object.entries(vars).reduce(
    (text, [key, value]) => text.split(`{${key}}`).join(String(value)),
    template,
  )
}
