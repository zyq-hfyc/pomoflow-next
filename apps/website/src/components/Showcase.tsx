import type { ReactNode } from 'react'
import { PhoneFocusMock } from './mockups/PhoneFocusMock'
import { PhoneJournalMock } from './mockups/PhoneJournalMock'
import { PhoneTasksMock } from './mockups/PhoneTasksMock'
import { ShotFrame } from './mockups/ShotFrame'
import { Reveal } from './Reveal'

interface ShowcaseItem {
  id: string
  index: string
  kicker: string
  title: string
  description: string
  bullets: string[]
  visual: ReactNode
}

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

const ITEMS: ShowcaseItem[] = [
  {
    id: 'focus',
    index: '01',
    kicker: 'Pomodoro',
    title: '番茄钟专注',
    description: '可定制的专注与休息节奏,任务到点系统通知提醒,让「开始」变得毫不费力。',
    bullets: ['专注 / 短休 / 长休节奏自由调节', '任务提醒到点弹出系统通知', '今日复盘与座右铭卡片就在钟下'],
    visual: (
      <div className="sc-phone-spot">
        <PhoneFocusMock />
      </div>
    ),
  },
  {
    id: 'tasks',
    index: '02',
    kicker: 'Tasks',
    title: '任务与项目管理',
    description: '项目三层嵌套、标签、子任务、重复任务与拖拽排序,复杂计划也能轻装上阵。',
    bullets: ['项目树三层嵌套,拖拽即排序', '子任务拆解 + 标签交叉筛选', '重复任务引擎:日报、周计划一次设置'],
    visual: (
      <div className="sc-shot-wrap">
        <ShotFrame
          src="/screenshots/desktop-tasks.webp"
          title="PomoFlow · 任务清单"
          width={1380}
          height={860}
        />
        <PhoneTasksMock />
      </div>
    ),
  },
  {
    id: 'stats',
    index: '03',
    kicker: 'Insights',
    title: '统计与年度复盘',
    description: '趋势、分布、亮点一目了然;年末还有一份专属于你的年度报告。',
    bullets: ['今日 / 本周 / 本月 / 季度 / 半年 / 年,六种维度切换', '趋势柱状与项目分布环图,跟随主题统一配色', '年度复盘一键生成,数据随时导出'],
    visual: (
      <ShotFrame
        src="/screenshots/desktop-stats.webp"
        title="PomoFlow · 统计"
        width={1768}
        height={1312}
      />
    ),
  },
  {
    id: 'sync',
    index: '04',
    kicker: 'Sync',
    title: '多端云同步',
    description: 'Windows / macOS / Linux / iOS / Android / 鸿蒙全端覆盖,登录账号即同步。',
    bullets: ['本地优先:断网可用,联网即同步', '冲突自动合并,永不丢数据', '同一账号,六端无缝接力'],
    visual: (
      <div className="mk-sync-stage">
        <div className="mk-sync-row">
          <ShotFrame
            src="/screenshots/desktop-sync.webp"
            title="PomoFlow · Windows"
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
          <span className="sage">鸿蒙</span>
        </div>
      </div>
    ),
  },
  {
    id: 'journal',
    index: '05',
    kicker: 'Journal',
    title: '手账与随手记',
    description: '月历点色一眼看穿完成度,选中日把待办、任务、复盘收拢在一屏。',
    bullets: ['月历点色:绿全完成 · 红有欠账 · 灰空白', '选中日分组展示待办 / 任务 / 复盘', '随手记支持标签,周复盘月复盘随手可写'],
    visual: (
      <div className="sc-shot-wrap">
        <ShotFrame
          src="/screenshots/desktop-journal.webp"
          title="PomoFlow · 手账"
          width={1864}
          height={1200}
        />
        <PhoneJournalMock />
      </div>
    ),
  },
]

export function Showcase() {
  return (
    <section id="features" className="section showcase" aria-labelledby="features-heading">
      <div className="container">
        <Reveal className="section-head">
          <span className="section-kicker">Features</span>
          <h2 id="features-heading">从拆解到复盘,走完专注的完整循环</h2>
          <p className="section-lead">
            不只是计时器——任务、专注、记录、回顾,PomoFlow 陪你走完每一个环节。
          </p>
        </Reveal>
        <div className="showcase-list">
          {ITEMS.map((item, i) => (
            <Reveal key={item.id} className={`showcase-item ${i % 2 === 1 ? 'reverse' : ''}`}>
              <div className="showcase-copy">
                <span className="showcase-index">{item.index}</span>
                <span className="section-kicker">{item.kicker}</span>
                <h3>{item.title}</h3>
                <p>{item.description}</p>
                <ul>
                  {item.bullets.map((bullet) => (
                    <li key={bullet}>{bullet}</li>
                  ))}
                </ul>
              </div>
              <div className="showcase-visual">{item.visual}</div>
            </Reveal>
          ))}
        </div>
      </div>
    </section>
  )
}
