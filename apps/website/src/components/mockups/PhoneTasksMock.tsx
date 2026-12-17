/**
 * 移动端「任务」页高保真 CSS 模型(手机框)。
 * 结构参照 apps/mobile 任务页 + 底部 Dock(专注/任务/新建/手账/我的)。
 * 纯装饰:整块 aria-hidden。
 */
export function PhoneTasksMock() {
  return (
    <div className="mk-phone" aria-hidden="true">
      <div className="mk-phone-screen">
        <div className="mk-phone-head">
          <b>任务</b>
          <span>今天 12/17</span>
        </div>
        <div className="mk-chip-row">
          <span className="on">今天</span>
          <span>全部</span>
          <span>已完成</span>
        </div>
        <div className="mk-phone-task">
          <i className="mk-check on" />
          <div>
            <b>写产品周报</b>
            <span className="mk-phone-task-meta">工作 · 预计 4 番茄</span>
          </div>
        </div>
        <div className="mk-phone-task">
          <i className="mk-check" />
          <div>
            <b>回复社区反馈</b>
            <span className="mk-phone-task-meta">运营 · 截止明天</span>
          </div>
        </div>
        <div className="mk-phone-task done">
          <i className="mk-check done" />
          <div>
            <b>晨间规划</b>
            <span className="mk-phone-task-meta">已完成 2 番茄</span>
          </div>
        </div>
        <div className="mk-tabbar">
          <span>专注</span>
          <span className="on">任务</span>
          <span className="mk-tabbar-plus">＋</span>
          <span>手账</span>
          <span>我的</span>
        </div>
      </div>
    </div>
  )
}
