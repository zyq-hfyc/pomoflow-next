/**
 * 展示带用 · 统计与年度复盘模型(纯装饰)。
 * 结构参照桌面端 StatsPage:统计卡片行 + 趋势柱状(TrendBarChart)+ 项目分布环(DonutChart)。
 */
const BARS = [35, 55, 40, 70, 62, 88, 76]
const WEEKDAYS = ['一', '二', '三', '四', '五', '六', '日']

// 项目分布环:工作 45% / 学习 30% / 生活 25%(stroke-dasharray 分段)
const DONUT_R = 54
const DONUT_C = 2 * Math.PI * DONUT_R

export function StatsMock() {
  return (
    <div className="mk-window mk-stats" aria-hidden="true">
      <div className="mk-window-bar">
        <i className="mk-dot" />
        <i className="mk-dot" />
        <i className="mk-dot" />
        <span className="mk-window-title">PomoFlow · 统计</span>
      </div>
      <div className="mk-window-body mk-stats-body">
        <div className="mk-stat-cards">
          <div className="mk-stat-card">
            <span>今日番茄</span>
            <b>6</b>
          </div>
          <div className="mk-stat-card">
            <span>本周专注</span>
            <b>32</b>
          </div>
          <div className="mk-stat-card sage">
            <span>连续坚持</span>
            <b>12 天</b>
          </div>
        </div>
        <div className="mk-stats-charts">
          <div className="mk-bars">
            <div className="mk-chart-title">近七天趋势</div>
            <div className="mk-bars-row">
              {BARS.map((h, i) => (
                <div key={WEEKDAYS[i]} className="mk-bar-col">
                  <i style={{ height: `${h}%` }} />
                  <span>{WEEKDAYS[i]}</span>
                </div>
              ))}
            </div>
          </div>
          <div className="mk-donut">
            <div className="mk-chart-title">项目分布</div>
            <div className="mk-donut-wrap">
              <svg viewBox="0 0 140 140">
                <circle cx="70" cy="70" r={DONUT_R} fill="none" stroke="var(--neutral-100)" strokeWidth="18" />
                <circle cx="70" cy="70" r={DONUT_R} fill="none" stroke="var(--accent-500)" strokeWidth="18"
                  strokeDasharray={`${DONUT_C * 0.45} ${DONUT_C * 0.55}`} transform="rotate(-90 70 70)" />
                <circle cx="70" cy="70" r={DONUT_R} fill="none" stroke="var(--sage-500)" strokeWidth="18"
                  strokeDasharray={`${DONUT_C * 0.3} ${DONUT_C * 0.7}`} strokeDashoffset={-DONUT_C * 0.45}
                  transform="rotate(-90 70 70)" />
                <circle cx="70" cy="70" r={DONUT_R} fill="none" stroke="var(--warning)" strokeWidth="18"
                  strokeDasharray={`${DONUT_C * 0.25} ${DONUT_C * 0.75}`} strokeDashoffset={-DONUT_C * 0.75}
                  transform="rotate(-90 70 70)" />
              </svg>
              <div className="mk-donut-legend">
                <span><i style={{ background: 'var(--accent-500)' }} />工作 45%</span>
                <span><i style={{ background: 'var(--sage-500)' }} />学习 30%</span>
                <span><i style={{ background: 'var(--warning)' }} />生活 25%</span>
              </div>
            </div>
          </div>
        </div>
        <div className="mk-year-strip">
          <b>2026 年度复盘</b>
          <span>全年 1,204 个番茄 · 最长连续 46 天 · 已生成 →</span>
        </div>
      </div>
    </div>
  )
}
