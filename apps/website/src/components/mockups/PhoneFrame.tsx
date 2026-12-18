import type { ReactNode } from 'react'

/**
 * 手机框 + 系统状态栏 + 底部悬浮胶囊 Dock(各移动端页面模型共用)。
 * 结构 1:1 对齐 apps/mobile:Dock 四 Tab(专注/任务/手账/我的)+
 * 中间凸起「新建」主按钮,选中 Tab 被品牌色胶囊包住(dock_nav.dart)。
 * 内部尺寸全部用 em,靠 .mk-phone 的 font-size 整体缩放。
 * 纯装饰:整块 aria-hidden。
 */
const TABS = [
  { key: 'focus', emoji: '⏱', label: '专注' },
  { key: 'tasks', emoji: '✓', label: '任务' },
  { key: 'journal', emoji: '📓', label: '手账' },
  { key: 'me', emoji: '👤', label: '我的' },
] as const

export type PhoneTab = (typeof TABS)[number]['key']

export function PhoneFrame({ active, children }: { active: PhoneTab; children: ReactNode }) {
  return (
    <div className="mk-phone" aria-hidden="true">
      <div className="mk-phone-screen">
        <div className="mk-statusbar">
          <span>9:41</span>
          <span>📶 🔋</span>
        </div>
        <div className="mk-phone-body">{children}</div>
        <div className="mk-dock">
          <div className="mk-dock-capsule">
            {TABS.slice(0, 2).map((t) => (
              <span key={t.key} className={`mk-dock-tab${active === t.key ? ' on' : ''}`}>
                <em>{t.emoji}</em>
                <i>{t.label}</i>
              </span>
            ))}
            <span className="mk-dock-gap" />
            {TABS.slice(2).map((t) => (
              <span key={t.key} className={`mk-dock-tab${active === t.key ? ' on' : ''}`}>
                <em>{t.emoji}</em>
                <i>{t.label}</i>
              </span>
            ))}
          </div>
          <div className="mk-dock-plus">
            <b>＋</b>
            <i>新建</i>
          </div>
        </div>
      </div>
    </div>
  )
}
