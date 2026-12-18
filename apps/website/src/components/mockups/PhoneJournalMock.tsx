import { PhoneFrame } from './PhoneFrame'

/**
 * 移动端「手账 · 月历」高保真 CSS 模型。
 * 结构对齐 apps/mobile/lib/pages/journal_page(+/month_view.dart):
 * 标题「手账」+ 副标题 + 🔍 → 胶囊分段(📅 月历 / ✍️ 记录 / 🪞 复盘)→
 * 月历卡(周一列首 42 格,今日 = 品牌底白字,选中 = 品牌描边,
 * 点色:绿 = 全完成/有复盘,红 = 有未完成,无点 = 空)→
 * 选中日分组卡(☑️ 待办 / 📋 任务 / 🪞 复盘)。
 * 月历按 2026 年 12 月真实排布(12/1 周二起,今日 18,选中 17)。
 */
const GREEN = new Set([1, 2, 4, 7, 8, 10, 14, 15])
const RED = new Set([3, 9, 16, 18])

const CELLS = Array.from({ length: 42 }, (_, i) => {
  const d = new Date(2026, 10, 30 + i) // 2026-11-30(周一)起 42 格
  const day = d.getDate()
  const inMonth = d.getMonth() === 11
  const status = !inMonth ? '' : GREEN.has(day) ? 'green' : RED.has(day) ? 'red' : ''
  const cls = [
    'mk-m-calday',
    inMonth ? '' : 'dim',
    status,
    day === 18 && inMonth ? 'today' : '',
    day === 17 && inMonth ? 'selected' : '',
  ]
    .filter(Boolean)
    .join(' ')
  return { key: i, day, cls }
})

export function PhoneJournalMock() {
  return (
    <PhoneFrame active="journal">
      <div className="mk-m-head">
        <div className="mk-m-head-text">
          <b>手账</b>
          <span>记录你的节奏 · 月历 / 记录 / 复盘</span>
        </div>
        <i className="mk-m-pillbtn">🔍</i>
      </div>
      <div className="mk-m-caps">
        <span className="on">📅 月历</span>
        <span>✍️ 记录</span>
        <span>🪞 复盘</span>
      </div>
      <div className="mk-m-cal">
        <div className="mk-m-calhead">
          <span>‹</span>
          <b>2026 年 12 月</b>
          <span>›</span>
        </div>
        <div className="mk-m-calgrid">
          {['一', '二', '三', '四', '五', '六', '日'].map((w) => (
            <span key={w} className="mk-m-calweek">
              {w}
            </span>
          ))}
          {CELLS.map((c) => (
            <span key={c.key} className={c.cls}>
              {c.day}
            </span>
          ))}
        </div>
      </div>
      <div className="mk-m-groups">
        <div className="mk-m-group">
          <b>☑️ 待办(2)</b>
          <div className="mk-m-todo done">
            <i />
            <span>买周末食材</span>
          </div>
          <div className="mk-m-todo">
            <i />
            <span>给妈妈回电话</span>
          </div>
        </div>
        <div className="mk-m-group">
          <b>📋 任务(1)</b>
          <div className="mk-m-gtask">
            <i className="mk-m-prio high" />
            <span>写官网落地页文案</span>
            <em>网站改版项目</em>
          </div>
        </div>
        <div className="mk-m-group">
          <b>🪞 复盘(1)</b>
          <p className="mk-m-review">今天把官网展示带的真实截图跑通了,明天继续打磨文案…</p>
        </div>
      </div>
    </PhoneFrame>
  )
}
