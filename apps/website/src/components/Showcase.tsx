import type { ReactNode } from 'react'
import { FocusDialMock } from './mockups/FocusDialMock'
import { JournalMock } from './mockups/JournalMock'
import { StatsMock } from './mockups/StatsMock'
import { SyncMock } from './mockups/SyncMock'
import { TasksMock } from './mockups/TasksMock'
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

const ITEMS: ShowcaseItem[] = [
  {
    id: 'focus',
    index: '01',
    kicker: 'Pomodoro',
    title: '番茄钟专注',
    description: '可定制的专注与休息节奏,白噪音与桌面提醒齐备,让「开始」变得毫不费力。',
    bullets: ['专注 / 短休 / 长休节奏自由调节', '运行中切任务不打断心流', '关联任务自动累计番茄数'],
    visual: <FocusDialMock />,
  },
  {
    id: 'tasks',
    index: '02',
    kicker: 'Tasks',
    title: '任务与项目管理',
    description: '项目三层嵌套、标签、子任务、重复任务与拖拽排序,复杂计划也能轻装上阵。',
    bullets: ['项目树三层嵌套,拖拽即排序', '子任务拆解 + 标签交叉筛选', '重复任务引擎:日报、周计划一次设置'],
    visual: <TasksMock />,
  },
  {
    id: 'stats',
    index: '03',
    kicker: 'Insights',
    title: '统计与年度复盘',
    description: '趋势、分布、总览一目了然;年末还有一份专属于你的年度报告。',
    bullets: ['近七天趋势与项目分布实时更新', '月复盘 / 年度复盘回顾每一步成长', '数据随时一键导出,永远属于你'],
    visual: <StatsMock />,
  },
  {
    id: 'sync',
    index: '04',
    kicker: 'Sync',
    title: '多端云同步',
    description: 'Windows / macOS / Linux / iOS / Android / 鸿蒙全端覆盖,登录账号即同步。',
    bullets: ['本地优先:断网可用,联网即同步', '冲突自动合并,永不丢数据', '同一账号,六端无缝接力'],
    visual: <SyncMock />,
  },
  {
    id: 'journal',
    index: '05',
    kicker: 'Journal',
    title: '手账与随手记',
    description: '灵感随手记下、关联任务;月历与日复盘,把每一天过成可以翻阅的手账。',
    bullets: ['随手记支持标签与任务关联', '日复盘与专注记录同屏', '座右铭卡片,陪你度过每个 25 分钟'],
    visual: <JournalMock />,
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
