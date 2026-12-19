export function Footer() {
  return (
    <footer className="footer">
      <div className="container footer-grid">
        <div className="footer-brand-col">
          <span className="footer-brand">
            <svg width="18" height="18" viewBox="0 0 32 32" fill="none" aria-hidden="true">
              <path
                d="M13.2 6.4c.6-1.5 2-2.4 2.8-2.4s2.2.9 2.8 2.4"
                stroke="var(--accent-500)"
                strokeWidth="2.4"
                strokeLinecap="round"
              />
              <circle cx="16" cy="18" r="10.5" stroke="var(--accent-500)" strokeWidth="2.6" />
              <path
                d="M16 13v5l3.4 2"
                stroke="var(--accent-500)"
                strokeWidth="2.6"
                strokeLinecap="round"
              />
            </svg>
            PomoFlow
          </span>
          <p className="footer-slogan">本地优先的番茄钟与任务管理,数据永远属于你。</p>
        </div>
        <nav className="footer-col" aria-label="站点导航">
          <b>站点</b>
          <a href="#features">功能</a>
          <a href="#downloads">下载</a>
          <a href="#top">回到顶部</a>
        </nav>
        <nav className="footer-col" aria-label="平台">
          <b>平台</b>
          <span>Windows · macOS · Linux</span>
          <span>iOS · Android · 鸿蒙</span>
        </nav>
        <div className="footer-col">
          <b>理念</b>
          <span>本地优先 · 数据自主</span>
          <span>多端同步 · 一键导出</span>
        </div>
      </div>
      <div className="container footer-bottom">
        <span className="footer-copy">© 2026 PomoFlow · 专注每一个 25 分钟</span>
        <a
          className="footer-beian"
          href="https://beian.miit.gov.cn/"
          target="_blank"
          rel="noopener noreferrer"
        >
          粤ICP备2026210814号
        </a>
      </div>
    </footer>
  )
}
