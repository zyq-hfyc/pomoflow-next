import { useState } from 'react'
import { fmt, useT } from '../lib/i18n'
import { detectPlatform } from '../lib/platforms'
import { PhoneFocusMock } from './mockups/PhoneFocusMock'
import { ShotFrame } from './mockups/ShotFrame'
import { Reveal } from './Reveal'

export function Hero() {
  const t = useT()
  // P1-9:主 CTA 复用下载区同款 UA 探测;惰性初始化保证测试/jsdom 环境安全。
  const [platform] = useState(() =>
    typeof navigator === 'undefined' ? null : detectPlatform(navigator.userAgent),
  )

  return (
    <section className="hero" aria-labelledby="hero-heading">
      <div className="container hero-grid">
        <div className="hero-blob hero-blob-1" aria-hidden="true" />
        <div className="hero-blob hero-blob-2" aria-hidden="true" />
        <Reveal className="hero-copy">
          <span className="hero-badge">{t.hero.badge}</span>
          <h1 id="hero-heading">
            {t.hero.titleLine1}
            <br />
            <em>{t.hero.titleEm}</em>
          </h1>
          <p className="hero-lead">{t.hero.lead}</p>
          <div className="hero-actions">
            <a className="btn btn-primary btn-lg" href="#downloads">
              {platform
                ? fmt(t.hero.downloadPlatform, { platform: t.platform[platform].label })
                : t.hero.freeDownload}
            </a>
            <a className="btn btn-ghost btn-lg" href="#features">
              {t.hero.exploreFeatures}
            </a>
          </div>
          <p className="hero-platforms">{t.hero.platformsLine}</p>
        </Reveal>
        <Reveal className="hero-visual">
          <ShotFrame
            src="/screenshots/desktop-timer.webp"
            title={t.hero.shotTimer}
            priority
            width={1408}
            height={940}
          />
          <div className="hero-phone">
            <PhoneFocusMock />
          </div>
        </Reveal>
      </div>
    </section>
  )
}
