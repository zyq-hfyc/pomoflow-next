/**
 * 展示带用 · 番茄钟盘特写模型(纯装饰)。
 * 与桌面端 TimerPage 同一语义:渐变描边环 + 中心时间 + 模式胶囊。
 */
const R = 96
const C = 2 * Math.PI * R

export function FocusDialMock() {
  return (
    <div className="mk-dial-stage" aria-hidden="true">
      <div className="mk-dial-card">
        <div className="mk-mode-tabs">
          <span className="on">专注 25</span>
          <span>短休 5</span>
          <span>长休 15</span>
        </div>
        <div className="mk-dial">
          <svg viewBox="0 0 220 220">
            <defs>
              <linearGradient id="mk-dial-grad" x1="0%" y1="0%" x2="100%" y2="100%">
                <stop offset="0%" stopColor="var(--accent-400)" />
                <stop offset="100%" stopColor="var(--accent-600)" />
              </linearGradient>
            </defs>
            <circle cx="110" cy="110" r={R} fill="none" stroke="var(--accent-100)" strokeWidth="12" />
            <circle
              className="mk-dial-progress"
              cx="110"
              cy="110"
              r={R}
              fill="none"
              stroke="url(#mk-dial-grad)"
              strokeWidth="12"
              strokeLinecap="round"
              strokeDasharray={C}
              strokeDashoffset={C * (1 - 0.75)}
              transform="rotate(-90 110 110)"
            />
          </svg>
          <div className="mk-dial-center">
            <b>06:15</b>
            <span>深度专注中</span>
          </div>
        </div>
        <div className="mk-dial-foot">
          <span className="mk-mini-badge">白噪音 · 雨声</span>
          <span className="mk-mini-badge sage">完成自动复盘</span>
        </div>
      </div>
    </div>
  )
}
