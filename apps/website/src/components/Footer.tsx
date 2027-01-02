import { fmt, useT } from '../lib/i18n'

// 模块级取年份:避免渲染期调用 impure Date(oxlint react/purity)
const YEAR = new Date().getFullYear()

export function Footer() {
  const t = useT()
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
            {t.brand}
          </span>
          <p className="footer-slogan">{t.footer.slogan}</p>
        </div>
        <nav className="footer-col" aria-label={t.footer.siteNav}>
          <b>{t.footer.siteCol}</b>
          <a href="#features">{t.footer.features}</a>
          <a href="#downloads">{t.footer.downloads}</a>
          {/* 合规批(2027-01-02):隐私政策改为服务端动态 view 页 —— 后管
              发布即生效,不再随官网发版;静态 /privacy.html 保留为跳转 stub
              (外链不 404)。生产官网与 /api/public/* 同源托管,零配置。 */}
          <a href="/api/public/agreements/privacy_policy/view">{t.footer.privacy}</a>
          <a
            href="https://github.com/zyq-hfyc/pomoflow-next"
            target="_blank"
            rel="noopener noreferrer"
          >
            GitHub
          </a>
          {/* 2026-12-21 用户拍板:先用 QQ 个人邮;企业邮上线后换 support@szdcxd.com.cn(与 public/privacy.html 同步) */}
          <a href="mailto:522988349@qq.com">{t.footer.contact}</a>
          <a href="#top">{t.footer.backToTop}</a>
        </nav>
        <nav className="footer-col" aria-label={t.footer.platformCol}>
          <b>{t.footer.platformCol}</b>
          <span>{t.footer.platformsDesktop}</span>
          <span>{t.footer.platformsMobile}</span>
        </nav>
        <div className="footer-col">
          <b>{t.footer.ideaCol}</b>
          <span>{t.footer.ideaLocalFirst}</span>
          <span>{t.footer.ideaSync}</span>
        </div>
      </div>
      <div className="container footer-bottom">
        <span className="footer-copy">{fmt(t.footer.copyright, { year: YEAR })}</span>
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
