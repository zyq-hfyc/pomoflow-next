import { useEffect, useState } from 'react'
import { assetDownloadUrl } from '../api'
import { fmt, useT } from '../lib/i18n'
import { detectPlatform } from '../lib/platforms'
import type { DownloadsState } from './Downloads'
import { LangSwitch } from './LangSwitch'

export function TopBar({ state }: { state: DownloadsState }) {
  const t = useT()
  // P0-1:≤900px 横向链接隐藏,汉堡按钮开合下拉抽屉;Esc 收起。
  const [open, setOpen] = useState(false)
  // P2-16:滚动超过 8px 加 .is-scrolled(阴影加深 + 底色提到 88% 白)。
  const [scrolled, setScrolled] = useState(false)
  // 主 CTA 直下:UA 探测到「最新版已有资产」的平台时,「立即下载」直接下包;
  // 无资产平台 / 版本列表未就绪回退滚到 #downloads 看版本卡片。
  const [platform] = useState(() =>
    typeof navigator === 'undefined' ? null : detectPlatform(navigator.userAgent),
  )
  const latest = state.status === 'ready' ? state.releases[0] : undefined
  const directAsset = platform
    ? latest?.assets.find((a) => a.platform === platform)
    : undefined

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false)
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [])

  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 8)
    onScroll()
    window.addEventListener('scroll', onScroll, { passive: true })
    return () => window.removeEventListener('scroll', onScroll)
  }, [])

  return (
    <header className={scrolled ? 'topbar is-scrolled' : 'topbar'}>
      <nav className="container topbar-nav" aria-label={t.nav.ariaLabel}>
        <a className="brand" href="#top">
          {/* v14 品牌图标,与桌面端 src/assets/brand-icon.svg 同源 */}
          <img className="brand-mark" src="/brand-icon.svg" alt="" width="30" height="30" />
          {t.brand}
        </a>
        <div className="topbar-links" id="topbar-links">
          <a href="#features" onClick={() => setOpen(false)}>
            {t.nav.features}
          </a>
          <a href="#downloads" onClick={() => setOpen(false)}>
            {t.nav.downloads}
          </a>
        </div>
        <LangSwitch />
        <a
          className="btn btn-primary btn-sm"
          href={directAsset ? assetDownloadUrl(directAsset) : '#downloads'}
          download={directAsset ? true : undefined}
          title={directAsset ? fmt(t.nav.directDownload, { file: directAsset.filename }) : undefined}
        >
          {t.nav.cta}
        </a>
        <button
          type="button"
          className="topbar-menu"
          aria-expanded={open}
          aria-controls="topbar-links"
          aria-label={open ? t.nav.closeMenu : t.nav.openMenu}
          onClick={() => setOpen((v) => !v)}
        >
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
            {open ? (
              <>
                <path d="M6 6l12 12" />
                <path d="M18 6L6 18" />
              </>
            ) : (
              <>
                <path d="M4 7h16" />
                <path d="M4 12h16" />
                <path d="M4 17h16" />
              </>
            )}
          </svg>
        </button>
      </nav>
      {open && (
        <div className="topbar-dropdown container">
          <a href="#features" onClick={() => setOpen(false)}>
            {t.nav.features}
          </a>
          <a href="#downloads" onClick={() => setOpen(false)}>
            {t.nav.downloads}
          </a>
          {/* ≤900px 桌面行里的切换器隐藏,抽屉底部兜底 */}
          <LangSwitch />
        </div>
      )}
    </header>
  )
}
