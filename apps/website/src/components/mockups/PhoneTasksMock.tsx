import { PhoneFrame } from './PhoneFrame'

/**
 * 移动端「任务」页高保真 CSS 模型。
 * 结构对齐 apps/mobile/lib/pages/tasks_page.dart:
 * 顶栏(任务/统计 分段 + 🔍)→ 视图 chips(今天/明天/本周/计划/已完成/重复)→
 * 4 统计格(预计分钟/进行中/已专注/已完成)→ 筛选 chip(项目/优先级/标签)→
 * 任务卡(勾选框 + 优先级点 + 项目 pill + 到期日 + ▶ 快捷专注)。
 */
export function PhoneTasksMock() {
  return (
    <PhoneFrame active="tasks">
      <div className="mk-m-btabs">
        <div className="mk-m-btabs-seg">
          <span className="on">✓ 任务</span>
          <span>📊 统计</span>
        </div>
        <i className="mk-m-pillbtn">🔍</i>
      </div>
      <div className="mk-m-chips">
        <span className="on">今天</span>
        <span>明天</span>
        <span>本周</span>
        <span>计划</span>
        <span>已完成</span>
        <span>重复</span>
      </div>
      <div className="mk-m-stats">
        <div>
          <b>125</b>
          <span>预计分钟</span>
        </div>
        <div>
          <b>4</b>
          <span>进行中</span>
        </div>
        <div>
          <b>75</b>
          <span>已专注</span>
        </div>
        <div>
          <b>1</b>
          <span>已完成</span>
        </div>
      </div>
      <div className="mk-m-filters">
        <span>📁 全部项目</span>
        <span>🔥 优先级</span>
        <span>🏷 标签</span>
      </div>
      <div className="mk-m-task">
        <i className="mk-m-check" />
        <div className="mk-m-task-main">
          <b>
            <i className="mk-m-prio high" />
            写官网落地页文案
          </b>
          <div className="mk-m-task-meta">
            <span className="mk-m-projpill">网站改版项目</span>
            <span>· 到期 2026-12-18</span>
          </div>
        </div>
        <em className="mk-m-play">▶</em>
      </div>
      <div className="mk-m-task">
        <i className="mk-m-check" />
        <div className="mk-m-task-main">
          <b>
            <i className="mk-m-prio mid" />
            回复社区反馈
          </b>
          <div className="mk-m-task-meta">
            <span>· 到期 2026-12-19</span>
          </div>
        </div>
        <em className="mk-m-play">▶</em>
      </div>
      <div className="mk-m-task done">
        <i className="mk-m-check on" />
        <div className="mk-m-task-main">
          <b>
            <i className="mk-m-prio none" />
            晨间规划
          </b>
          <div className="mk-m-task-meta">
            <span>· 到期 2026-12-18</span>
          </div>
        </div>
      </div>
    </PhoneFrame>
  )
}
