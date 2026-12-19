import { useState } from 'react'
import { detectPlatform, platformLabel } from '../lib/platforms'
import { PhoneFocusMock } from './mockups/PhoneFocusMock'
import { ShotFrame } from './mockups/ShotFrame'
import { Reveal } from './Reveal'

export function Hero() {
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
          <span className="hero-badge">本地优先 · 多端云同步</span>
          <h1 id="hero-heading">
            专注每一个
            <br />
            <em>25 分钟</em>
          </h1>
          <p className="hero-lead">
            PomoFlow 把番茄钟、任务管理和年度复盘装进一个安静的应用。
            数据留在你手里,桌面与手机之间无缝同步。
          </p>
          <div className="hero-actions">
            <a className="btn btn-primary btn-lg" href="#downloads">
              {platform ? `下载 ${platformLabel(platform)} 版` : '免费下载'}
            </a>
            <a className="btn btn-ghost btn-lg" href="#features">
              了解功能
            </a>
          </div>
          <p className="hero-platforms">
            Windows · macOS · Linux · iOS · Android · 鸿蒙
          </p>
        </Reveal>
        <Reveal className="hero-visual">
          <ShotFrame
            src="/screenshots/desktop-timer.webp"
            title="PomoFlow · 番茄钟"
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
