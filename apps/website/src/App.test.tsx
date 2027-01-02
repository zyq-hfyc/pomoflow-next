import { fireEvent, render, screen } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { App } from './App'
import { bootI18n } from './lib/i18n'

// 只给两个平台资产:验证「缺资产置灰敬请期待」与「下载链接构造」两条链路。
vi.mock('./api', () => ({
  assetDownloadUrl: (asset: { id: string }) => `/api/public/download/${asset.id}`,
  fetchPublicReleases: vi.fn(async () => [
    {
      id: 'r-latest',
      version: '0.3.0',
      notes: '新增年度复盘与随手记。',
      published_ms: Date.UTC(2026, 0, 15, 12),
      assets: [
        {
          id: 'asset-win',
          platform: 'windows',
          filename: 'PomoFlow_0.3.0_x64.exe',
          size_bytes: 24_117_248,
          download_count: 3,
        },
        {
          id: 'asset-apk',
          platform: 'android',
          filename: 'PomoFlow_0.3.0.apk',
          size_bytes: 18_874_368,
          download_count: 9,
        },
      ],
    },
    {
      id: 'r-old',
      version: '0.2.0',
      notes: '',
      published_ms: Date.UTC(2025, 11, 1, 12),
      assets: [],
    },
  ]),
}))

describe('App 官网单页', () => {
  // 时笺批:每用例把 i18n 模块态拨回「无存值 + zh-CN 宿主」(上一用例的
  // 语言切换会改模块级 current,不重置会串染)。
  beforeEach(() => {
    bootI18n({ query: null, saved: null, navLang: 'zh-CN' })
  })

  it('渲染主标题、功能展示带与下载分区', async () => {
    render(<App />)
    expect(
      screen.getByRole('heading', { level: 1, name: /专注每一个/ }),
    ).toBeInTheDocument()
    expect(
      screen.getByRole('heading', { level: 2, name: '从拆解到复盘,走完专注的完整循环' }),
    ).toBeInTheDocument()
    // 展示带五个功能段落
    for (const title of ['番茄钟专注', '任务与项目管理', '统计与年度复盘', '多端云同步', '手账与随手记']) {
      expect(screen.getByRole('heading', { level: 3, name: title })).toBeInTheDocument()
    }
    expect(await screen.findByText('PomoFlow_0.3.0_x64.exe')).toBeInTheDocument()
  })

  it('最新版缺资产的四个平台置灰「敬请期待」', async () => {
    render(<App />)
    await screen.findByText('PomoFlow_0.3.0_x64.exe')
    expect(screen.getAllByText('敬请期待')).toHaveLength(4)
  })

  it('下载链接指向公开下载端点', async () => {
    render(<App />)
    const link = await screen.findByRole('link', { name: /PomoFlow_0\.3\.0\.apk/ })
    expect(link).toHaveAttribute('href', '/api/public/download/asset-apk')
  })

  it('历史版本列出旧版与平台链接', async () => {
    render(<App />)
    expect(await screen.findByText('历史版本(1)')).toBeInTheDocument()
    expect(screen.getByText('v0.2.0')).toBeInTheDocument()
  })

  it('顶栏主 CTA 对已探测且有资产的平台直接下载', async () => {
    // jsdom 默认 UA 随宿主 OS 变化(Windows 本机 / Linux CI runner)。
    // 本用例断言「探测为 windows 且最新版有 windows 资产 → 直下」链路,
    // 必须显式桩定 Windows UA,否则在 CI(Linux)上探测结果不同、断言必挂
    // (2026-12-21:v0.2.1 打 tag 前 CI 红就是这个宿主依赖)。
    const uaSpy = vi
      .spyOn(Navigator.prototype, 'userAgent', 'get')
      .mockReturnValue(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      )
    try {
      render(<App />)
      await screen.findByText('PomoFlow_0.3.0_x64.exe')
      const cta = screen.getByRole('link', { name: '立即下载' })
      expect(cta).toHaveAttribute('href', '/api/public/download/asset-win')
      expect(cta).toHaveAttribute('download')
    } finally {
      uaSpy.mockRestore()
    }
  })

  it('Android 卡片带悬停扫码二维码浮层(绝对地址),桌面平台没有', async () => {
    render(<App />)
    await screen.findByText('PomoFlow_0.3.0.apk')
    const androidWrap = screen
      .getByText('PomoFlow_0.3.0.apk')
      .closest('.platform-card-wrap')
    expect(androidWrap).not.toBeNull()
    const popover = androidWrap!.querySelector('.qr-popover')
    expect(popover).not.toBeNull()
    expect(popover!.querySelector('svg')).not.toBeNull()
    expect(popover!.getAttribute('data-url')).toBe(
      `${window.location.origin}/api/public/download-latest/android`,
    )
    const windowsWrap = screen
      .getByText('PomoFlow_0.3.0_x64.exe')
      .closest('.platform-card-wrap')
    expect(windowsWrap!.querySelector('.qr-popover')).toBeNull()
  })

  it('语言切换:EN 面 = PomoFlow 品牌全文案英文,切回中文恢复时笺', async () => {
    render(<App />)
    await screen.findByText('PomoFlow_0.3.0_x64.exe') // 版本数据就绪再切

    fireEvent.click(screen.getByRole('button', { name: 'EN' }))
    // head 同步 + 品牌位
    expect(document.title).toBe('PomoFlow · Focus on every 25 minutes')
    expect(screen.getByRole('link', { name: 'PomoFlow' })).toBeInTheDocument()
    expect(
      screen.getByRole('heading', { level: 1, name: /Focus on every/ }),
    ).toBeInTheDocument()
    expect(
      screen.getByRole('heading', { level: 2, name: /one complete focus loop/ }),
    ).toBeInTheDocument()
    expect(screen.getAllByText('Coming soon')).toHaveLength(4)
    expect(screen.getByText(/Version history \(1\)/)).toBeInTheDocument()
    // 鸿蒙卡在 en 面显示 HarmonyOS + HAP note
    expect(screen.getByText('HAP package')).toBeInTheDocument()
    expect(localStorage.getItem('pomoflow-site-lang')).toBe('en')

    // 切回中文:恢复时笺面 + 落盘 zh
    fireEvent.click(screen.getByRole('button', { name: '中文' }))
    expect(document.title).toContain('时笺')
    expect(
      screen.getByRole('heading', { level: 1, name: /专注每一个/ }),
    ).toBeInTheDocument()
    expect(localStorage.getItem('pomoflow-site-lang')).toBe('zh')
  })
})
