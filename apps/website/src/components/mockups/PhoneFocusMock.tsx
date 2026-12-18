import { PhoneFrame } from './PhoneFrame'

/**
 * 移动端「专注」页高保真 CSS 模型(手机首屏)。
 * 结构对齐 apps/mobile/lib/pages/focus_page.dart:
 * 标题+副标题+🔔 → 模式胶囊(专注/短休息/长休息)→ 圆环(时间+「专注中」+
 * x/y 番茄)→ 任务 chip(优先级点+项目+切换)→ 主按钮 → 今日已完成 pill → 座右铭卡。
 */
const R = 84
const C = 2 * Math.PI * R

export function PhoneFocusMock() {
  return (
    <PhoneFrame active="focus">
      <div className="mk-m-head">
        <div className="mk-m-head-text">
          <b>专注</b>
          <span>保持节奏,一次只做一件事</span>
        </div>
        <i className="mk-m-pillbtn">🔔</i>
      </div>
      <div className="mk-m-caps">
        <span className="on">专注</span>
        <span>短休息</span>
        <span>长休息</span>
      </div>
      <div className="mk-m-ring">
        <svg viewBox="0 0 200 200">
          <circle cx="100" cy="100" r={R} fill="none" stroke="var(--mb-brand100)" strokeWidth="10" />
          <circle
            cx="100"
            cy="100"
            r={R}
            fill="none"
            stroke="var(--mb-brand)"
            strokeWidth="10"
            strokeLinecap="round"
            strokeDasharray={C}
            strokeDashoffset={C * (1 - 0.62)}
            transform="rotate(-90 100 100)"
          />
        </svg>
        <div className="mk-m-ring-center">
          <b>09:32</b>
          <span>专注中</span>
          <em>1/4 番茄</em>
        </div>
      </div>
      <div className="mk-m-taskchip">
        <i className="mk-m-prio high" />
        <div className="mk-m-taskchip-text">
          <b>写官网落地页文案</b>
          <span>项目 · 网站改版项目</span>
        </div>
        <em>切换 ▾</em>
      </div>
      <div className="mk-m-primary">▶ 开始专注</div>
      <div className="mk-m-todaypill">
        <i />
        今日已完成 <b>3</b> 个番茄钟
      </div>
      <div className="mk-m-motto">
        <p>“骐骥一跃,不能十步;驽马十驾,功在不舍。”</p>
        <span>—— 荀子</span>
      </div>
    </PhoneFrame>
  )
}
