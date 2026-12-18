/**
 * 桌面端真实截图 + 应用窗口框(圆点 + 标题)。
 * 截图来自 apps/desktop mock 模式(MOCK_TAURI=1)无头浏览器实拍,
 * 存于 public/screenshots/;UI 改版后用 .dev-bin/shoot.mjs 重拍。
 */
interface ShotFrameProps {
  src: string
  title: string
  className?: string
}

export function ShotFrame({ src, title, className }: ShotFrameProps) {
  return (
    <div className={`mk-window mk-shot${className ? ` ${className}` : ''}`}>
      <div className="mk-window-bar">
        <i className="mk-dot" />
        <i className="mk-dot" />
        <i className="mk-dot" />
        <span className="mk-window-title">{title}</span>
      </div>
      <img className="mk-shot-img" src={src} alt="" loading="lazy" />
    </div>
  )
}
