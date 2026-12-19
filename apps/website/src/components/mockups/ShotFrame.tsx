/**
 * 桌面端真实截图 + 应用窗口框(圆点 + 标题)。
 * 截图来自 apps/desktop mock 模式(MOCK_TAURI=1)无头浏览器实拍,
 * 存于 public/screenshots/;UI 改版后用 .dev-bin/shoot.mjs 重拍。
 * priority=true 供首屏 LCP 实例(Hero)关闭懒加载并提权重;
 * width/height 传截图原始像素尺寸,配合 CSS height:auto 防 CLS。
 */
interface ShotFrameProps {
  src: string
  title: string
  className?: string
  priority?: boolean
  width?: number
  height?: number
}

export function ShotFrame({ src, title, className, priority = false, width, height }: ShotFrameProps) {
  return (
    <div className={`mk-window mk-shot${className ? ` ${className}` : ''}`}>
      <div className="mk-window-bar">
        <i className="mk-dot" />
        <i className="mk-dot" />
        <i className="mk-dot" />
        <span className="mk-window-title">{title}</span>
      </div>
      <img
        className="mk-shot-img"
        src={src}
        alt=""
        width={width}
        height={height}
        loading={priority ? 'eager' : 'lazy'}
        fetchPriority={priority ? 'high' : 'auto'}
      />
    </div>
  )
}
