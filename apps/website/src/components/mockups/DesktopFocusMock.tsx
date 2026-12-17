/**
 * 桌面端「专注」视图高保真 CSS 模型。
 * 结构参照 apps/desktop/ui/src/pages/TimerPage.svelte:
 * 模式 tab → 任务选择 → 渐变描边圆环(时间 + 模式 + 番茄计数)→ 控制按钮 → 今日统计;
 * 右列参照 TimerRightSidebar 的任务清单。
 * 纯装饰:整块 aria-hidden。
 */

const RING_R = 84
const RING_C = 2 * Math.PI * RING_R
// 展示态:本个番茄进行到 ~62%(剩 09:32)
const RING_OFFSET = RING_C * (1 - 0.62)

export function DesktopFocusMock() {
  return (
    <div className="mk-window mk-focus" aria-hidden="true">
      <div className="mk-window-bar">
        <i className="mk-dot" />
        <i className="mk-dot" />
        <i className="mk-dot" />
        <span className="mk-window-title">PomoFlow · 专注</span>
      </div>
      <div className="mk-window-body mk-focus-body">
        <div className="mk-focus-main">
          <div className="mk-mode-tabs">
            <span className="on">专注</span>
            <span>短休</span>
            <span>长休</span>
          </div>
          <div className="mk-task-pill">
            <i className="mk-task-pill-dot" />
            写产品周报
            <span className="mk-task-pill-caret">▾</span>
          </div>
          <div className="mk-ring">
            <svg viewBox="0 0 200 200">
              <defs>
                <linearGradient id="mk-ring-grad" x1="0%" y1="0%" x2="100%" y2="100%">
                  <stop offset="0%" stopColor="var(--accent-400)" />
                  <stop offset="100%" stopColor="var(--accent-600)" />
                </linearGradient>
              </defs>
              <circle
                cx="100"
                cy="100"
                r={RING_R}
                fill="none"
                stroke="var(--accent-100)"
                strokeWidth="10"
              />
              <circle
                className="mk-ring-progress"
                cx="100"
                cy="100"
                r={RING_R}
                fill="none"
                stroke="url(#mk-ring-grad)"
                strokeWidth="10"
                strokeLinecap="round"
                strokeDasharray={RING_C}
                strokeDashoffset={RING_OFFSET}
                transform="rotate(-90 100 100)"
              />
            </svg>
            <div className="mk-ring-center">
              <b>09:32</b>
              <span>专注中 · 2/4 番茄</span>
            </div>
          </div>
          <div className="mk-focus-controls">
            <span className="mk-btn mk-btn-primary">暂停</span>
            <span className="mk-btn mk-btn-ghost">跳过</span>
          </div>
          <div className="mk-today">
            <i />
            今日已完成 <b>6</b> 个番茄
          </div>
        </div>
        <div className="mk-focus-side">
          <div className="mk-side-title">今日任务</div>
          <div className="mk-side-task on">
            <i className="mk-check on" />
            <span>写产品周报</span>
          </div>
          <div className="mk-side-task">
            <i className="mk-check" />
            <span>评审新版图标</span>
          </div>
          <div className="mk-side-task">
            <i className="mk-check" />
            <span>回复社区反馈</span>
          </div>
          <div className="mk-side-task done">
            <i className="mk-check done" />
            <span>晨间规划</span>
          </div>
        </div>
      </div>
    </div>
  )
}
