import type { ReactNode } from 'react'
import { useT } from '../lib/i18n'
import { PhoneFocusMock } from './mockups/PhoneFocusMock'
import { PhoneJournalMock } from './mockups/PhoneJournalMock'
import { PhoneTasksMock } from './mockups/PhoneTasksMock'
import { ShotFrame } from './mockups/ShotFrame'
import { Reveal } from './Reveal'

type ItemId = 'focus' | 'tasks' | 'stats' | 'sync' | 'journal'

interface ItemMeta {
  id: ItemId
  index: string
  /** kicker 是英文装饰字(Pomodoro / Tasks…),不随界面语言变。 */
  kicker: string
}

/** 段落骨架(序号 + 装饰 kicker)双语同形;文案与配图标题从词典取。 */
const META: readonly ItemMeta[] = [
  { id: 'focus', index: '01', kicker: 'Pomodoro' },
  { id: 'tasks', index: '02', kicker: 'Tasks' },
  { id: 'stats', index: '03', kicker: 'Insights' },
  { id: 'sync', index: '04', kicker: 'Sync' },
  { id: 'journal', index: '05', kicker: 'Journal' },
]

/** 同步徽章(双向箭头 + 脉冲) */
function SyncBadge() {
  return (
    <div className="mk-sync-badge" aria-hidden="true">
      <span className="mk-sync-pulse" />
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
        <path d="M8 3 4 7l4 4" />
        <path d="M4 7h16" />
        <path d="m16 21 4-4-4-4" />
        <path d="M20 17H4" />
      </svg>
    </div>
  )
}

/** 配图(截图窗口标题随品牌走,手机 mockup 与语言无关)。 */
function Visual({ id }: { id: ItemId }): ReactNode {
  const t = useT()
  switch (id) {
    case 'focus':
      return (
        <div className="sc-phone-spot">
          <PhoneFocusMock />
        </div>
      )
    case 'tasks':
      return (
        <div className="sc-shot-wrap">
          <ShotFrame
            src="/screenshots/desktop-tasks.webp"
            title={t.showcase.shots.tasks}
            width={1380}
            height={860}
          />
          <PhoneTasksMock />
        </div>
      )
    case 'stats':
      return (
        <ShotFrame
          src="/screenshots/desktop-stats.webp"
          title={t.showcase.shots.stats}
          width={1768}
          height={1312}
        />
      )
    case 'sync':
      return (
        <div className="mk-sync-stage">
          <div className="mk-sync-row">
            <ShotFrame
              src="/screenshots/desktop-sync.webp"
              title={t.showcase.shots.sync}
              className="mk-sync-desktop"
              width={1800}
              height={1320}
            />
            <SyncBadge />
            <div className="mk-sync-phone">
              <PhoneTasksMock />
            </div>
          </div>
          <div className="mk-sync-platforms">
            <span>Windows</span>
            <span>macOS</span>
            <span>Linux</span>
            <span className="sage">iOS</span>
            <span className="sage">Android</span>
            <span className="sage">{t.showcase.harmony}</span>
          </div>
        </div>
      )
    case 'journal':
      return (
        <div className="sc-shot-wrap">
          <ShotFrame
            src="/screenshots/desktop-journal.webp"
            title={t.showcase.shots.journal}
            width={1864}
            height={1200}
          />
          <PhoneJournalMock />
        </div>
      )
  }
}

export function Showcase() {
  const t = useT()
  return (
    <section id="features" className="section showcase" aria-labelledby="features-heading">
      <div className="container">
        <Reveal className="section-head">
          <span className="section-kicker">Features</span>
          <h2 id="features-heading">{t.showcase.heading}</h2>
          <p className="section-lead">{t.showcase.lead}</p>
        </Reveal>
        <div className="showcase-list">
          {META.map((item, i) => {
            const copy = t.showcase.items[item.id]
            return (
              <Reveal key={item.id} className={`showcase-item ${i % 2 === 1 ? 'reverse' : ''}`}>
                <div className="showcase-copy">
                  <span className="showcase-index">{item.index}</span>
                  <span className="section-kicker">{item.kicker}</span>
                  <h3>{copy.title}</h3>
                  <p>{copy.description}</p>
                  <ul>
                    {copy.bullets.map((bullet) => (
                      <li key={bullet}>{bullet}</li>
                    ))}
                  </ul>
                </div>
                <div className="showcase-visual">
                  <Visual id={item.id} />
                </div>
              </Reveal>
            )
          })}
        </div>
      </div>
    </section>
  )
}
