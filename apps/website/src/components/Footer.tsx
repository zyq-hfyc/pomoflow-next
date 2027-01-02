// 模块级取年份:避免渲染期调用 impure Date(oxlint react/purity)
const YEAR = new Date().getFullYear()

export function Footer() {
  return (
    <footer className="footer">
      <div className="container footer-grid">
        <div className="footer-brand-col">
          <span className="footer-brand">
            {/* v14 品牌图标,与桌面端 src/assets/brand-icon.svg 同源 */}
            <img
              className="brand-mark footer-brand-mark"
              src="/brand-icon.svg"
              alt=""
              width="22"
              height="22"
            />
            PomoFlow
          </span>
          <p className="footer-slogan">本地优先的番茄钟与任务管理,数据永远属于你。</p>
        </div>
        <nav className="footer-col" aria-label="站点导航">
          <b>站点</b>
          <a href="#features">功能</a>
          <a href="#downloads">下载</a>
          {/* 合规批(2027-01-02):隐私政策改为服务端动态 view 页 —— 后管
              发布即生效,不再随官网发版;静态 /privacy.html 保留为跳转 stub
              (外链不 404)。生产官网与 /api/public/* 同源托管,零配置。 */}
          <a href="/api/public/agreements/privacy_policy/view">隐私政策</a>
          <a
            href="https://github.com/zyq-hfyc/pomoflow-next"
            target="_blank"
            rel="noopener noreferrer"
          >
            GitHub
          </a>
          {/* 2026-12-21 用户拍板:先用 QQ 个人邮;企业邮上线后换 support@szdcxd.com.cn(与 public/privacy.html 同步) */}
          <a href="mailto:522988349@qq.com">联系我们</a>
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
        <span className="footer-copy">
          © {YEAR} PomoFlow · 专注每一个 25 分钟
        </span>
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
