export function TopBar() {
  return (
    <header className="topbar">
      <nav className="container topbar-nav" aria-label="主导航">
        <a className="brand" href="#top">
          <span className="brand-mark" aria-hidden="true">
            {/* 番茄钟:对齐 v14 品牌图标(番茄 + 指针) */}
            <svg width="18" height="18" viewBox="0 0 32 32" fill="none">
              <path
                d="M13.2 6.4c.6-1.5 2-2.4 2.8-2.4s2.2.9 2.8 2.4"
                stroke="currentColor"
                strokeWidth="2.4"
                strokeLinecap="round"
              />
              <circle cx="16" cy="18" r="10.5" fill="currentColor" opacity="0.16" />
              <circle cx="16" cy="18" r="10.5" stroke="currentColor" strokeWidth="2.6" />
              <path
                d="M16 13v5l3.4 2"
                stroke="currentColor"
                strokeWidth="2.6"
                strokeLinecap="round"
              />
            </svg>
          </span>
          PomoFlow
        </a>
        <div className="topbar-links">
          <a href="#features">功能</a>
          <a href="#downloads">下载</a>
        </div>
        <a className="btn btn-primary btn-sm" href="#downloads">
          立即下载
        </a>
      </nav>
    </header>
  )
}
