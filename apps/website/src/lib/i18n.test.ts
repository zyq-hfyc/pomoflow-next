import { beforeEach, describe, expect, it } from 'vitest'
import {
  applyHead,
  bootI18n,
  fmt,
  getLang,
  LANG_STORAGE_KEY,
  resolveLangFrom,
  setLang,
} from './i18n'
import { en } from './i18n-en'
import { zh } from './i18n-zh'

/** jsdom 是空白文档(index.html 不参与),applyHead 的 meta 目标按需补齐。 */
function ensureMeta(attr: 'name' | 'property', key: string): void {
  const selector = `meta[${attr}="${key}"]`
  if (document.head.querySelector(selector)) return
  const el = document.createElement('meta')
  el.setAttribute(attr, key)
  document.head.appendChild(el)
}

/** 每个用例从「无存值 + 宿主 zh-CN」的干净仲裁态出发。 */
function reset(): void {
  localStorage.clear()
  for (const key of ['description', 'og:site_name', 'og:title', 'og:description']) {
    ensureMeta(key.startsWith('og:') ? 'property' : 'name', key)
  }
  bootI18n({ query: null, saved: null, navLang: 'zh-CN' })
}

describe('resolveLangFrom 仲裁优先级(?lang= > 存值 > 浏览器语言)', () => {
  it('?lang= 最高,合法字面值直接生效', () => {
    expect(resolveLangFrom('en', 'zh', 'zh-CN')).toBe('en')
    expect(resolveLangFrom('zh', 'en', 'en-US')).toBe('zh')
  })

  it('?lang= 非法值(zh-CN/fr/空串)视为无效,继续往后落', () => {
    expect(resolveLangFrom('zh-CN', 'en', 'en-US')).toBe('en')
    expect(resolveLangFrom('fr', 'en', 'zh-CN')).toBe('en')
    expect(resolveLangFrom('', null, 'zh-CN')).toBe('zh')
  })

  it('其次 localStorage 存值(显式选择覆盖浏览器语言)', () => {
    expect(resolveLangFrom(null, 'en', 'zh-CN')).toBe('en')
    expect(resolveLangFrom(null, 'zh', 'en-US')).toBe('zh')
    expect(resolveLangFrom(null, 'xx', 'zh-CN')).toBe('zh')
  })

  it('最后浏览器语言:zh* 全变体归一 zh,其余(含 null)en', () => {
    expect(resolveLangFrom(null, null, 'zh-CN')).toBe('zh')
    expect(resolveLangFrom(null, null, 'zh-TW')).toBe('zh')
    expect(resolveLangFrom(null, null, 'en-US')).toBe('en')
    expect(resolveLangFrom(null, null, 'ja-JP')).toBe('en')
    expect(resolveLangFrom(null, null, null)).toBe('en')
  })
})

describe('bootI18n 启动仲裁', () => {
  beforeEach(reset)

  it('?lang=en 直链:语言、title、html lang、meta/og 全切英文', () => {
    bootI18n({ query: 'en', saved: null, navLang: 'zh-CN' })
    expect(getLang()).toBe('en')
    expect(document.title).toContain('PomoFlow')
    expect(document.documentElement.lang).toBe('en')
    expect(document.querySelector('meta[name="description"]')?.getAttribute('content')).toContain(
      'PomoFlow',
    )
    expect(document.querySelector('meta[property="og:site_name"]')?.getAttribute('content')).toBe(
      'PomoFlow',
    )
    expect(document.querySelector('meta[property="og:title"]')?.getAttribute('content')).toContain(
      'PomoFlow',
    )
    expect(
      document.querySelector('meta[property="og:description"]')?.getAttribute('content'),
    ).toContain('local-first')
  })

  it('无直链时读 localStorage 存值(saved 缺省走真实 storage)', () => {
    localStorage.setItem(LANG_STORAGE_KEY, 'en')
    bootI18n({ query: null, navLang: 'zh-CN' })
    expect(getLang()).toBe('en')
    expect(document.documentElement.lang).toBe('en')
  })

  it('全缺省按浏览器语言(zh-CN → zh,title 时笺)', () => {
    expect(getLang()).toBe('zh')
    expect(document.title).toContain('时笺')
    expect(document.documentElement.lang).toBe('zh-CN')
  })
})

describe('setLang 切换', () => {
  beforeEach(reset)

  it('切 en:落盘 + head 同步;切回 zh:恢复时笺面', () => {
    setLang('en')
    expect(getLang()).toBe('en')
    expect(localStorage.getItem(LANG_STORAGE_KEY)).toBe('en')
    expect(document.title).toContain('PomoFlow')
    expect(document.documentElement.lang).toBe('en')
    expect(document.querySelector('meta[property="og:site_name"]')?.getAttribute('content')).toBe(
      'PomoFlow',
    )

    setLang('zh')
    expect(localStorage.getItem(LANG_STORAGE_KEY)).toBe('zh')
    expect(document.title).toContain('时笺')
    expect(document.querySelector('meta[property="og:site_name"]')?.getAttribute('content')).toBe(
      '时笺',
    )
  })

  it('同值调用是 no-op,不产生落盘副作用', () => {
    setLang('zh') // 当前已是 zh
    expect(localStorage.getItem(LANG_STORAGE_KEY)).toBeNull()
  })

  it('applyHead 可独立重放(og:image / canonical 不受影响)', () => {
    const img = document.createElement('meta')
    img.setAttribute('property', 'og:image')
    img.setAttribute('content', '/og-image.png')
    document.head.appendChild(img)

    applyHead('en')
    expect(document.querySelector('meta[property="og:image"]')?.getAttribute('content')).toBe(
      '/og-image.png',
    )
  })
})

describe('词典同构(typeof Dict 锁形状,bullets 长度此处补锁)', () => {
  it('zh/en 键树完全一致', () => {
    expect(keyTree(en)).toEqual(keyTree(zh))
  })

  it('五组功能 bullets 恒 3 条(en 翻译增删条目会在这里红)', () => {
    for (const dict of [zh, en]) {
      for (const item of Object.values(dict.showcase.items)) {
        expect(item.bullets).toHaveLength(3)
      }
    }
  })
})

it('fmt 替换全部占位符(同占位符多处出现)', () => {
  expect(fmt('{size} · 下载', { size: '1.5 MB' })).toBe('1.5 MB · 下载')
  expect(fmt('{a}-{b}-{a}', { a: 1, b: 'x' })).toBe('1-x-1')
})

/** 对象键树扁平化(数组按下标成键),用于同构断言。 */
function keyTree(node: unknown, prefix = ''): string[] {
  if (node === null || typeof node !== 'object') return [prefix]
  return Object.entries(node).flatMap(([key, value]) =>
    keyTree(value, prefix ? `${prefix}.${key}` : key),
  )
}
