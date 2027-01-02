import { useState } from 'react'
import { QRCodeSVG } from 'qrcode.react'
import { assetDownloadUrl, type PublicAsset, type PublicRelease } from '../api'
import { formatBytes, formatDate } from '../lib/format'
import { fmt, useLang, useT } from '../lib/i18n'
import {
  PLATFORMS,
  detectPlatform,
  isPlatformId,
  supportsQrDownload,
  type PlatformId,
} from '../lib/platforms'
import { PlatformIcon } from './PlatformIcon'

export interface DownloadsState {
  status: 'loading' | 'error' | 'ready'
  releases: PublicRelease[]
}

interface DownloadsProps {
  state: DownloadsState
  onRetry: () => void
}

/** 二维码内容必须是绝对 URL —— 手机扫码时相对路径打不开。
 * 且必须用「最新版直链」而非具体 asset id:手机浏览器可能缓存发布前的
 * 旧页面,旧页面渲染的 QR 会编码旧版 asset id,扫出旧包(2026-12-26
 * 官网扫码双包疑云的根治);download-latest 永远落在当前最新已发布版。 */
function qrDownloadUrl(asset: PublicAsset): string {
  return `${window.location.origin}/api/public/download-latest/${asset.platform}`
}

function PlatformCard({ platform, asset, detected }: {
  platform: PlatformId
  asset: PublicAsset | undefined
  detected: boolean
}) {
  const t = useT()
  const label = t.platform[platform].label
  const qrShown = asset !== undefined && supportsQrDownload(platform)

  const card = asset ? (
    <a
      className={detected ? 'platform-card is-detected' : 'platform-card'}
      href={assetDownloadUrl(asset)}
      download
    >
      <div className="platform-head">
        <span className="platform-label">
          <PlatformIcon id={platform} />
          {label}
        </span>
        {detected && <span className="platform-tag">{t.downloads.currentPlatform}</span>}
      </div>
      <span className="platform-file" title={asset.filename}>
        {asset.filename}
      </span>
      <span className="platform-cta">
        {fmt(t.downloads.downloadCta, { size: formatBytes(asset.size_bytes) })}
        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M12 4v12" />
          <path d="m6 12 6 6 6-6" />
          <path d="M5 21h14" />
        </svg>
      </span>
    </a>
  ) : (
    <div className="platform-card is-unavailable" aria-disabled="true">
      <div className="platform-head">
        <span className="platform-label">
          <PlatformIcon id={platform} />
          {label}
        </span>
        {detected && <span className="platform-tag">{t.downloads.currentPlatform}</span>}
      </div>
      <span className="platform-note">{t.platform[platform].note}</span>
      <span className="platform-cta is-missing">{t.downloads.comingSoon}</span>
    </div>
  )

  return (
    <div className="platform-card-wrap">
      {card}
      {qrShown && asset && (
        <div
          className="qr-popover"
          role="tooltip"
          aria-label={fmt(t.downloads.qrAria, { platform: label })}
          data-url={qrDownloadUrl(asset)}
        >
          <QRCodeSVG value={qrDownloadUrl(asset)} size={124} marginSize={0} />
          <span className="qr-popover-hint">{t.downloads.qrHint}</span>
        </div>
      )}
    </div>
  )
}

function HistoryList({ releases }: { releases: PublicRelease[] }) {
  const t = useT()
  const lang = useLang()
  return (
    <details className="history">
      <summary>{fmt(t.downloads.history, { count: releases.length })}</summary>
      <ul className="history-list">
        {releases.map((release) => (
          <li key={release.id} className="history-item">
            <span className="history-version">v{release.version}</span>
            <span className="history-date">{formatDate(release.published_ms, lang)}</span>
            <span className="history-assets">
              {release.assets
                .filter(
                  (asset): asset is PublicAsset & { platform: PlatformId } =>
                    isPlatformId(asset.platform),
                )
                .map((asset) => (
                  <a key={asset.id} href={assetDownloadUrl(asset)} download>
                    <PlatformIcon id={asset.platform} size={14} />
                    {t.platform[asset.platform].label} · {formatBytes(asset.size_bytes)}
                  </a>
                ))}
            </span>
          </li>
        ))}
      </ul>
    </details>
  )
}

export function Downloads({ state, onRetry }: DownloadsProps) {
  const t = useT()
  const lang = useLang()
  // UA 只在浏览器端可取,惰性初始化保证 SSR/测试环境安全。
  const [detected] = useState(() => detectPlatform(navigator.userAgent))

  return (
    <section id="downloads" className="section section-alt" aria-labelledby="downloads-heading">
      <div className="container">
        <div className="section-head">
          <span className="section-kicker">Downloads</span>
          <h2 id="downloads-heading">{t.downloads.heading}</h2>
          <p className="section-lead">{t.downloads.lead}</p>
        </div>

        {state.status === 'loading' && (
          <div className="platform-grid" aria-hidden="true">
            {PLATFORMS.map((platform) => (
              <div key={platform} className="platform-card skeleton" />
            ))}
          </div>
        )}

        {state.status === 'error' && (
          <div className="state-box state-box-error" role="alert">
            {t.downloads.loadError}
            <br />
            <button type="button" className="btn btn-ghost btn-sm" onClick={onRetry}>
              {t.downloads.retry}
            </button>
          </div>
        )}

        {state.status === 'ready' && state.releases.length === 0 && (
          <div className="state-box">{t.downloads.empty}</div>
        )}

        {state.status === 'ready' && state.releases.length > 0 && (
          <>
            <div className="release-meta">
              <span className="release-version">
                {t.downloads.latest} <code>v{state.releases[0].version}</code>
              </span>
              <span className="release-date">
                {fmt(t.downloads.publishedAt, {
                  date: formatDate(state.releases[0].published_ms, lang),
                })}
              </span>
            </div>
            {state.releases[0].notes.trim() !== '' && (
              <p className="release-notes">{state.releases[0].notes}</p>
            )}

            <div className="platform-grid">
              {PLATFORMS.map((platform) => (
                <PlatformCard
                  key={platform}
                  platform={platform}
                  asset={state.releases[0].assets.find((a) => a.platform === platform)}
                  detected={detected === platform}
                />
              ))}
            </div>

            {state.releases.length > 1 && <HistoryList releases={state.releases.slice(1)} />}
          </>
        )}
      </div>
    </section>
  )
}
