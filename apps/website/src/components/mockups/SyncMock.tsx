/**
 * 展示带用 · 多端云同步模型(纯装饰)。
 * 桌面小窗 + 手机小框,中间同步徽章(脉冲);底部六端 chip 行。
 */
export function SyncMock() {
  return (
    <div className="mk-sync-stage" aria-hidden="true">
      <div className="mk-sync-devices">
        <div className="mk-window mk-sync-desktop">
          <div className="mk-window-bar">
            <i className="mk-dot" />
            <i className="mk-dot" />
            <i className="mk-dot" />
          </div>
          <div className="mk-sync-desktop-body">
            <i className="mk-check on" />
            <div>
              <b>写产品周报</b>
              <span>刚刚在电脑完成 2 个番茄</span>
            </div>
          </div>
        </div>
        <div className="mk-sync-badge">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2"
            strokeLinecap="round" strokeLinejoin="round">
            <path d="M21 12a9 9 0 0 1-15.5 6.2" />
            <path d="M3 12A9 9 0 0 1 18.5 5.8" />
            <path d="M18.5 2v4h-4" />
            <path d="M5.5 22v-4h4" />
          </svg>
          <i className="mk-sync-pulse" />
        </div>
        <div className="mk-phone mk-sync-phone">
          <div className="mk-phone-screen">
            <div className="mk-sync-phone-body">
              <i className="mk-check on" />
              <div>
                <b>写产品周报</b>
                <span>已同步 · 刚刚</span>
              </div>
            </div>
          </div>
        </div>
      </div>
      <div className="mk-sync-platforms">
        <span>Windows</span>
        <span>macOS</span>
        <span>Linux</span>
        <span>iOS</span>
        <span>Android</span>
        <span className="sage">鸿蒙</span>
      </div>
    </div>
  )
}
