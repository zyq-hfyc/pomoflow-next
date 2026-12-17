/**
 * 展示带用 · 手账与随手记模型(纯装饰)。
 * 结构参照桌面端 NotesView / 移动端手账页:日期头 + 笔记卡片 + 日复盘条。
 */
export function JournalMock() {
  return (
    <div className="mk-window mk-journal" aria-hidden="true">
      <div className="mk-window-bar">
        <i className="mk-dot" />
        <i className="mk-dot" />
        <i className="mk-dot" />
        <span className="mk-window-title">PomoFlow · 手账</span>
      </div>
      <div className="mk-window-body mk-journal-body">
        <div className="mk-journal-date">
          <b>12 月 17 日</b>
          <span>周三 · 大雪</span>
        </div>
        <div className="mk-note-card">
          <div className="mk-note-head">
            <span className="mk-tag">灵感</span>
            <span className="mk-note-time">14:20</span>
          </div>
          <p>年度复盘可以做成一张可分享的海报,番茄热力图铺满全年。</p>
        </div>
        <div className="mk-note-card">
          <div className="mk-note-head">
            <span className="mk-tag sage">生活</span>
            <span className="mk-note-time">09:05</span>
          </div>
          <p>晨跑 5 公里,回来后第一个番茄效率最高。</p>
        </div>
        <div className="mk-review-strip">
          <b>今日复盘</b>
          <span>完成 6 个番茄,周报进度比预期快半天,明天继续保持。</span>
        </div>
        <div className="mk-motto">
          “种一棵树最好的时间是十年前,其次是现在。”
        </div>
      </div>
    </div>
  )
}
