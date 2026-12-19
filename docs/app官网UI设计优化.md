# PomoFlow 官网 UI 设计优化清单

> **评审对象**:`apps/website`(React 19 + Vite 单页官网,线上入口 http://localhost:5174/#downloads)
> **评审基线**:commit `3602939`(feat(website): 官网底部加 ICP 备案号),评审日期 2026-12-19
> **评审方式**:全量源码走查(index.html / App / TopBar / Hero / Showcase / Downloads / Footer / 3 个手机 CSS 模型 / tokens.css / site.css / showcase.css / mockups.css)+ 实际运行验证
> **本文档用途**:交给 AI 或开发者**逐项对照执行**。每项含「位置 → 现状 → 问题 → 改法 → 验收」,按 P0 → P1 → P2 顺序做,同级各项相互独立。

---

## 0. 执行前必读

1. **页面结构**:单页 = `TopBar`(sticky) → `Hero` → `Showcase`(5 个左右交替图文段) → `Downloads`(平台卡片网格) → `Footer`。数据来自 `GET /api/public/releases`(vite 代理到本机 sync-server `127.0.0.1:8080`)。
2. **本地看到「版本列表加载失败」不是 UI bug**:那只是 sync-server 没在跑时的错误态。评审时后端已恢复(返回 v0.2.2 / 2 个资产),**不要去"修"错误态样式**,它的三态设计(骨架屏 / 错误+重试 / 空态)是合格的。
3. **品牌背景**:`tokens.css` 于 2026-12-17 已把品牌色对齐 v14 图标(番茄红 `--accent-500:#e0522e` 系 + 手账绿 `--sage-*` 系),桌面端/移动端 App 图标已统一为 v14(绿封面手账本 + 番茄钟徽标,母版 `design/icon-v14-desktop.svg`)。**官网的 favicon 和品牌标还停留在旧版**,这是本轮最重要的修复点(见 P0-4 / P1-5)。
4. **测试红线**:`src/App.test.tsx` 断言了以下字符串,改动时**不得破坏**(若按建议改文案则须同步改测试):
   - h1 含「专注每一个」;h2 =「从拆解到复盘,走完专注的完整循环」
   - 5 个 h3:「番茄钟专注 / 任务与项目管理 / 统计与年度复盘 / 多端云同步 / 手账与随手记」
   - 「敬请期待」×4、`历史版本(1)`、`v0.2.0`、下载链接 href `/api/public/download/asset-apk`
5. **每项完成后的统一回归**(CI website job 同款):
   ```bash
   cd apps/website
   npm run lint && npm test && npm run build
   ```

---

## 1. 总体评价(先说做得好的,这些不要动)

- **设计 token 体系完整**:色板/圆角/阴影/字号 clamp/留白节奏全部集中在 `tokens.css`,语义清晰,且已对齐 v14 品牌色。
- **下载区状态机完备**:骨架屏 shimmer、错误态+重试、空态、UA 探测高亮「当前平台」、历史版本折叠,覆盖了真实发布场景的全部分支。
- **移动端手机模型是纯 CSS 高保真复刻**(对齐 `apps/mobile` 的 tokens.dart / dock_nav.dart),em 缩放体系干净,是官网的亮点。
- **可访问性基础好**:`prefers-reduced-motion` 全局降级、语义地标(header/nav/main/footer + aria-label)、`.visually-hidden`、focus-visible 有处理(但强度不够,见 P2-13)。
- **Z 字动线展示带**(左右交替 + 序号 + kicker)信息层级清楚。

主要短板集中在:**品牌一致性(favicon/品牌标)、移动端导航缺失、锚点被顶栏遮挡、文字对比度不达 WCAG AA、首屏 LCP 图被 lazy、截图体积、SEO/分享元信息为零**。

---

## 2. P0 —— 影响可用性/第一印象,必须修

### P0-1 移动端顶部导航直接消失,无任何替代入口

- **位置**:`src/styles/site.css:719-721`(`@media (max-width: 900px) { .topbar-links { display: none } }`)+ `src/components/TopBar.tsx:27-30`
- **现状**:≤900px 时「功能 / 下载」两个锚点链接被 `display:none`,顶栏只剩品牌标和「立即下载」按钮。
- **问题**:移动端用户失去页内导航,只能盲目滚动;汉堡菜单都没有,属于功能性缺失。
- **改法**(无新依赖,最小可用抽屉):
  1. `TopBar.tsx` 改为受控开合:
     ```tsx
     import { useEffect, useState } from 'react'

     export function TopBar() {
       const [open, setOpen] = useState(false)
       useEffect(() => {
         const onKey = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false)
         window.addEventListener('keydown', onKey)
         return () => window.removeEventListener('keydown', onKey)
       }, [])
       return (
         <header className="topbar">
           <nav className="container topbar-nav" aria-label="主导航">
             {/* …brand 不变… */}
             <div className="topbar-links" id="topbar-links">{/* …两个 a 不变,onClick={() => setOpen(false)}… */}</div>
             <a className="btn btn-primary btn-sm" href="#downloads">立即下载</a>
             <button
               type="button"
               className="topbar-menu"
               aria-expanded={open}
               aria-controls="topbar-links"
               aria-label={open ? '关闭菜单' : '打开菜单'}
               onClick={() => setOpen((v) => !v)}
             >
               <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
                 {open
                   ? <><path d="M6 6l12 12" /><path d="M18 6L6 18" /></>
                   : <><path d="M4 7h16" /><path d="M4 12h16" /><path d="M4 17h16" /></>}
               </svg>
             </button>
           </nav>
           {open && (
             <div className="topbar-dropdown container">
               <a href="#features" onClick={() => setOpen(false)}>功能</a>
               <a href="#downloads" onClick={() => setOpen(false)}>下载</a>
             </div>
           )}
         </header>
       )
     }
     ```
  2. `site.css` 新增(并把原 900px 断点里的 `display:none` 保留给 `.topbar-links`):
     ```css
     .topbar-menu {
       display: none;
       align-items: center;
       justify-content: center;
       width: 2.25rem;
       height: 2.25rem;
       border: 1px solid var(--neutral-200);
       border-radius: var(--radius-md);
       background: transparent;
       color: var(--neutral-700);
       cursor: pointer;
     }
     .topbar-dropdown {
       display: flex;
       flex-direction: column;
       padding-block: 0.5rem 1rem;
       border-top: 1px solid var(--neutral-200);
     }
     .topbar-dropdown a {
       padding: 0.6rem 0.25rem;
       font-weight: 500;
       color: var(--neutral-700);
     }
     @media (max-width: 900px) {
       .topbar-menu { display: inline-flex; }
     }
     ```
- **验收**:浏览器窗口缩到 375px 宽 → 顶栏出现汉堡按钮;点击展开「功能 / 下载」;点链接平滑滚动且菜单收起;按 Esc 收起;`aria-expanded` 状态正确;≥901px 时汉堡隐藏、原横向链接照常。

### P0-2 锚点跳转后,区块标题被 sticky 顶栏遮住

- **位置**:`src/styles/site.css`(`.section`、`.hero` 均无 `scroll-margin-top`;顶栏 `.topbar` sticky 高 4rem)
- **现状**:点顶栏「下载」跳到 `#downloads` 后,「选择你的平台」标题正好被顶栏盖住半截;`#features` 同理。
- **问题**:锚点定位与 sticky 顶栏的经典冲突,直接影响导航体验。
- **改法**:`site.css` 加一条:
  ```css
  .hero,
  .section {
    scroll-margin-top: 5rem; /* 顶栏 4rem + 1rem 呼吸 */
  }
  ```
- **验收**:从页首点「功能」「下载」,目标区块的 kicker/标题完整露出在顶栏下方,不被遮挡。

### P0-3 Hero 首屏截图被 `loading="lazy"`,拖慢 LCP

- **位置**:`src/components/mockups/ShotFrame.tsx:21`(`<img … loading="lazy" />`,所有实例共用)
- **现状**:Hero 里的 `desktop-timer.png`(321KB,首屏最大视觉元素)也被懒加载,浏览器要等布局判断后才发起请求。
- **问题**:首屏 LCP 元素不应 lazy;这是官网性能指标里最直接的失分点。
- **改法**:给 `ShotFrame` 加 `priority` 开关:
  ```tsx
  interface ShotFrameProps {
    src: string
    title: string
    className?: string
    priority?: boolean          // 首屏实例传 true
    width?: number
    height?: number
  }

  export function ShotFrame({ src, title, className, priority = false, width, height }: ShotFrameProps) {
    return (
      <div className={`mk-window mk-shot${className ? ` ${className}` : ''}`}>
        {/* 窗口条不变 */}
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
  ```
  `Hero.tsx:35` 改为:
  ```tsx
  <ShotFrame src="/screenshots/desktop-timer.png" title="PomoFlow · 番茄钟" priority width={1408} height={940} />
  ```
  其余 Showcase 内实例补 `width`/`height`(实测尺寸:`desktop-tasks.png` 1380×860、`desktop-stats.png` 1768×1312、`desktop-journal.png` 1864×1200),保持 `loading="lazy"`。CSS `.mk-shot-img` 已有 `width:100%`,再加 `height: auto;`(显式声明,配合宽高属性防 CLS)。
- **验收**:DevTools Network 里 `desktop-timer.png` 以高优先级立即加载;Performance 面板 LCP 元素为该图;页面滚动无布局跳动(CLS≈0)。

### P0-4 favicon 还是旧品牌色旧造型,与 v14 定稿脱节

- **位置**:`public/favicon.svg`(整文件)+ `index.html:5`
- **现状**:favicon 是「灰陶土 `#d17b5c` 圆环时钟」——2026-12-17 品牌决策已把该色废弃(tokens.css 头注释写明「替代原灰陶土 #d17b5c」),且造型不是 v14。浏览器标签页/书签/桌面快捷方式全在展示旧品牌。
- **问题**:品牌不一致,而且这是用户看到官网的第一眼(标签页图标)。
- **改法**(v14 缩微抽象:绿封面手账本 + 纸叠 + 米白圆标 + 番茄红心,16px 下即 v14 官方声明的「绿面红心」小尺寸形态):
  ```svg
  <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32">
    <!-- v14 缩微:手账绿封面 + 右侧纸叠 + 圆标 + 番茄红钟心 -->
    <rect x="2.5" y="2" width="22" height="28" rx="4.5" fill="#7FA086"/>
    <rect x="24" y="5" width="5.5" height="22" rx="2" fill="#F2EADA"/>
    <circle cx="13.5" cy="16" r="8" fill="#FDFAF2"/>
    <circle cx="13.5" cy="16" r="5.2" fill="#E74C3C"/>
    <path d="M13.5 12.6c-.5-.9-1.9-1.2-2.7-.6.9.5 1.5 1.3 1.7 2.2Z" fill="#7FA086"/>
  </svg>
  ```
  直接整体替换 `public/favicon.svg`(文件名不变,`index.html` 无需改)。
  *备选方案*:若追求 100% 母版还原,可把 `design/icon-v14-desktop-1024.png` 缩到 64×64 存为 `public/favicon.png` 并改 `index.html` 的 `<link rel="icon" type="image/png" href="/favicon.png">`;SVG 方案免工具链,优先。
- **验收**:改完后在 16×16 / 32×32 尺寸下肉眼可辨「绿底红心」;标签页图标不再是灰陶土色;`#d17b5c` 在 `apps/website` 全目录 grep 无残留。

---

## 3. P1 —— 品牌一致性与转化率,强烈建议本轮做

### P1-5 顶栏/页脚品牌标不是 v14,与桌面端刚统一的图标脱节

- **位置**:`src/components/TopBar.tsx:6-24`(`.brand-mark` 色块 + 简笔番茄钟线稿)、`src/components/Footer.tsx:7-21`(同款线稿)、`src/styles/site.css:172-183`
- **现状**:官网品牌标是「accent 红底方块 + 白色番茄钟线稿」。桌面端顶栏(12-16 已改)和移动端都已换成 v14 手账本图标。
- **问题**:用户在官网看到的 logo 和下载安装的 App 图标不是同一个,品牌认知断裂。
- **改法**:
  1. 复制母版:`design/icon-v14-desktop.svg` → `apps/website/public/brand-icon.svg`(与桌面端 `src/assets/brand-icon.svg` 同源同语义)。
  2. `TopBar.tsx` 品牌标换成图片:
     ```tsx
     <a className="brand" href="#top">
       <img className="brand-mark" src="/brand-icon.svg" alt="" width="30" height="30" />
       PomoFlow
     </a>
     ```
  3. `Footer.tsx` 同样替换(尺寸 22×22)。
  4. `site.css` 的 `.brand-mark` 改为:
     ```css
     .brand-mark {
       width: 30px;
       height: 30px;
       border-radius: 8px; /* v14 自带 squircle 圆角,8px 与图形弧度贴合 */
     }
     ```
     (删除原 `display:grid / place-items / background / color / box-shadow` —— v14 图标自带纸色底,不再需要红底容器。)
- **验收**:顶栏、页脚品牌标与桌面端 App 顶栏 logo 视觉一致;`npm test` 通过(测试未断言品牌标结构)。

### P1-6 多处文字对比度不达 WCAG AA(4.5:1)

- **位置与实测值**(白/近白底上):
  | 选择器 | 文件:行 | 现用色 | 对比度 | 判定 |
  |---|---|---|---|---|
  | `.hero-platforms` | site.css:313-319 | `--neutral-400 #a8a298` | ≈2.5:1 | ❌ |
  | `.platform-note` | site.css:493-496 | `--neutral-400` | ≈2.5:1 | ❌ |
  | `.platform-cta.is-missing` | site.css:509-512 | `--neutral-400` | ≈2.5:1 | ❌ |
  | `.history-date` | site.css:578-582 | `--neutral-400` | ≈2.5:1 | ❌ |
  | `.footer-copy` / `.footer-beian` | site.css:687-700 | `--neutral-400` | ≈2.5:1 | ❌ |
  | `.btn-primary` 白字 | site.css:104-110 | 底 `--accent-500 #e0522e` | ≈3.9:1 | ❌(16.8px bold 不算大字) |
  | `.platform-tag` 白字 | site.css:475-483 | 底 `--accent-500`,0.72rem | ≈3.9:1 | ❌ |
- **改法**:
  1. 上表所有 `var(--neutral-400)` 文字色改 `var(--neutral-500)`(#78716c,≈4.8:1 ✅)。
  2. `.btn-primary` 背景改 `var(--accent-600)`(#c64224,白字 ≈4.9:1 ✅),hover 改 `var(--accent-700)`;阴影里的 `color-mix(… --accent-500 …)` 同步换 `--accent-600`。
  3. `.platform-tag` 背景改 `var(--accent-600)`。
  4. `.platform-card.is-detected` 的描边/阴影可保留 `--accent-500`(非文字,3:1 即可)。
- **验收**:用对比度检查工具(如 DevTools Accessibility 面板)复测上表 7 处全部 ≥4.5:1;按钮视觉仍为品牌番茄红(600 号只深一档,观感变化极小)。

### P1-7 展示带 04「多端云同步」与 02「任务」用了同一张截图 + 同一个手机模型

- **位置**:`src/components/Showcase.tsx:80-88`(04 段 desktop-tasks.png + PhoneTasksMock)vs `:54-59`(02 段完全相同组合)
- **问题**:同页两次出现一模一样的视觉组合,04 段作为「同步」的论证画面缺乏新信息,显得素材匮乏。
- **改法**(二选一):
  - **方案 A(首选)**:重拍一张「同步语义」截图 —— 桌面端「设置 → 数据同步」页(有服务器地址/同步开关/最近同步时间)或顶栏同步指示器展开态。截图流程:`MOCK_TAURI=1 npm run dev` 起桌面 UI,按 `ShotFrame.tsx` 头注释用 `.dev-bin/shoot.mjs` 无头实拍,存 `public/screenshots/desktop-sync.png`,替换 04 段 `src`。
  - **方案 B(零素材成本)**:04 段桌面图继续用 `desktop-tasks.png`,但加 CSS 放大裁切聚焦不同区域(如同步指示器角落),与 02 段全景形成差异:
    ```css
    .mk-sync-desktop .mk-shot-img {
      aspect-ratio: 16 / 9;
      object-fit: cover;
      object-position: top right; /* 聚焦右上角同步状态区 */
    }
    ```
- **验收**:02 与 04 两段视觉可明显区分;04 段画面与「同步」文案语义相关。

### P1-8 下载卡片纯文字,缺平台图标,扫读效率低

- **位置**:`src/components/Downloads.tsx:29-37 / 45-48`(`platform-head` 只有文字 label)
- **问题**:六张卡片靠文字区分平台,用户找自己平台要逐个读;平台图标是下载区的通用视觉语言。
- **改法**:
  1. 安装图标源:`npm i simple-icons`(CC0,含 windows/apple/linux/android/harmonyos 路径)。
  2. 新建 `src/components/PlatformIcon.tsx`:
     ```tsx
     import { siWindows, siApple, siLinux, siAndroid, siHarmonyos } from 'simple-icons'
     import type { PlatformId } from '../lib/platforms'

     const PATHS: Record<PlatformId, string> = {
       windows: siWindows.path,
       mac: siApple.path,
       linux: siLinux.path,
       android: siAndroid.path,
       ios: siApple.path,
       harmony: siHarmonyos.path,
     }

     export function PlatformIcon({ id }: { id: PlatformId }) {
       return (
         <svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true">
           <path d={PATHS[id]} />
         </svg>
       )
     }
     ```
     (若所装 simple-icons 版本无 `siHarmonyos`,鸿蒙回退:24  viewBox 圆角六边形 + 居中文字 `<text>HM</text>`,或暂时用 `siHuawei`。)
  3. `Downloads.tsx` 两处 `platform-head`(不可用卡 + 可下载卡)在 `platform-label` 前插入 `<PlatformIcon id={platform.id} />`;`HistoryList` 的平台链接前也可加 14px 版。
  4. `site.css` 补对位:
     ```css
     .platform-head svg { color: var(--neutral-600); flex-shrink: 0; }
     .platform-card.is-unavailable .platform-head svg { color: var(--neutral-400); }
     .platform-label { display: inline-flex; align-items: center; gap: 0.45rem; }
     ```
- **验收**:六张卡片各显示对应平台单色图标;不可用卡图标随卡片一起置灰;`npm test` 通过。

### P1-9 Hero 主 CTA 未利用平台探测,转化引导弱

- **位置**:`src/components/Hero.tsx:22-25`(「免费下载」)
- **现状**:`Downloads.tsx` 已经会 `detectPlatform(navigator.userAgent)` 高亮「当前平台」,但首屏主按钮文案对所有访客都一样。
- **改法**:`Hero.tsx` 复用同一探测:
  ```tsx
  import { useState } from 'react'
  import { detectPlatform, platformLabel } from '../lib/platforms'

  // 组件内:
  const [platform] = useState(() =>
    typeof navigator === 'undefined' ? null : detectPlatform(navigator.userAgent),
  )
  // CTA:
  <a className="btn btn-primary btn-lg" href="#downloads">
    {platform ? `下载 ${platformLabel(platform)} 版` : '免费下载'}
  </a>
  ```
  (`useState` 惰性初始化保证测试/jsdom 环境安全,与 `Downloads.tsx:94` 同款写法。)
- **验收**:Windows 上打开首页,主按钮显示「下载 Windows 版」,点击滚到下载区且 Windows 卡带「当前平台」高亮,形成呼应;测试环境(navigator 存在但 UA 为 jsdom)不报错。

### P1-10 页脚缺「隐私政策 / 联系方式」,上架与备案场景是硬缺口

- **位置**:`src/components/Footer.tsx`(全站无任何隐私政策、联系邮箱、仓库链接)
- **问题**:① App 上架各商店都要求可访问的隐私政策 URL;② 已挂 ICP 备案号的站点,监管与用户都期待有联系渠道;③ 开源仓库是现成的信任背书,官网却没链。
- **改法**:
  1. 新建静态页 `public/privacy.html`(纯 HTML 即可,无需进 SPA;风格引用同一 favicon 与简单排版),内容骨架:
     - 数据本地优先存储,默认不上传;
     - 开启云同步后上传的数据范围(任务/项目/标签/番茄记录/复盘/账号资料);
     - 账号注销:设置内发起,15 天冷静期,可撤销;
     - 数据导出:随时全量导出;
     - 联系邮箱:**TODO(向产品要正式邮箱,先占位 `support@` 你的域名)**。
  2. `Footer.tsx`「站点」列追加:
     ```tsx
     <a href="/privacy.html">隐私政策</a>
     <a href="https://github.com/zyq-hfyc/pomoflow-next" target="_blank" rel="noopener noreferrer">GitHub</a>
     <a href="mailto:TODO-support@example.com">联系我们</a>
     ```
- **验收**:页脚出现三个新链接;`/privacy.html` 可直接访问;邮箱占位处有 TODO 注释提醒替换。**邮箱与隐私政策正文需产品确认,执行 AI 先落占位并在提交信息中注明。**

---

## 4. P2 —— 打磨项,时间富余再做

### P2-11 截图体积:4 张 PNG 共约 835KB,转 WebP 可省 ~70%

- **位置**:`public/screenshots/*.png`(timer 321KB / stats 206KB / journal 166KB / tasks 142KB)
- **改法**:加一次性脚本 `apps/website/scripts/to-webp.mjs`(`npm i -D sharp`):
  ```js
  import sharp from 'sharp'
  import { readdirSync } from 'node:fs'
  const dir = new URL('../public/screenshots/', import.meta.url)
  for (const f of readdirSync(dir).filter((x) => x.endsWith('.png'))) {
    await sharp(new URL(f, dir)).webp({ quality: 82 }).toFile(new URL(f.replace(/\.png$/, '.webp'), dir))
    console.log('done', f)
  }
  ```
  跑完人工对比画质(文字截图注意色带),合格后删除 PNG,`Showcase.tsx` / `Hero.tsx` 的 `src` 改 `.webp`。
- **验收**:四张图总重 ≤300KB;截图内 UI 文字放大无可见劣化;构建通过。

### P2-12 SEO 与社交分享元信息为零

- **位置**:`index.html`(只有 title + description)
- **改法**:`<head>` 追加:
  ```html
  <meta property="og:type" content="website" />
  <meta property="og:site_name" content="PomoFlow" />
  <meta property="og:title" content="PomoFlow · 专注每一个 25 分钟" />
  <meta property="og:description" content="本地优先的番茄钟与任务管理,桌面与手机之间无缝同步。" />
  <meta property="og:image" content="/og-image.png" />
  <meta name="twitter:card" content="summary_large_image" />
  <!-- TODO: 生产域名确定后填 canonical(部署文档域名当前为占位符) -->
  <link rel="canonical" href="https://TODO-production-domain/" />
  ```
  `og-image.png` 制作:1200×630,v14 图标 + 产品名 + 一句 slogan + 桌面截图拼合;赶工可先直接用 `design/icon-v14-desktop-1024.png` 居中合成。
- **验收**:微信/Telegram 等粘贴 URL 出现图文卡片;Lighthouse SEO 分无 og/canonical 相关扣分项。

### P2-13 焦点环太弱 + 缺 skip-link

- **位置**:`src/styles/site.css:45-49`(`:focus-visible` 用 22% 透明 accent 阴影,浅底上几乎看不见)
- **改法**:
  ```css
  :focus-visible {
    outline: 2px solid var(--accent-600);
    outline-offset: 2px;
  }
  ```
  (替换原 box-shadow 方案;键盘 Tab 走一遍顶栏链接、CTA、下载卡片、历史版本链接确认环清晰。)
  `App.tsx` 最外层加跳转链接 + `main` 补 id:
  ```tsx
  <a className="skip-link" href="#main">跳到主要内容</a>
  …
  <main id="main">
  ```
  ```css
  .skip-link {
    position: absolute;
    left: -9999px;
    z-index: 100;
    padding: 0.5rem 1rem;
    border-radius: 0 0 var(--radius-md) 0;
    background: var(--neutral-900);
    color: var(--neutral-0);
  }
  .skip-link:focus { left: 0; top: 0; }
  ```
- **验收**:Tab 键首停 skip-link,回车直达 main;所有可交互元素焦点环 2px 实线清晰可见。

### P2-14 中文字体缺 600 字重,按钮中文被伪加粗

- **位置**:`src/main.tsx`(Noto Sans SC 只引了 400/500/700),而 `.btn` 用 `font-weight:600`
- **改法**:`main.tsx` 补一行 `import '@fontsource/noto-sans-sc/600.css'`。
- **验收**:DevTools 检查「立即下载」按钮 computed font 不再显示合成加粗(synthetic bold)。

### P2-15 `background-attachment: fixed` 在移动端滚动卡顿

- **位置**:`src/styles/site.css:15`(`body { background: var(--bg-page) fixed }`)
- **改法**:改为合成层友好的固定伪元素:
  ```css
  body { background: var(--neutral-50); }
  body::before {
    content: '';
    position: fixed;
    inset: 0;
    background: var(--bg-page);
    z-index: -1;
    pointer-events: none;
  }
  ```
- **验收**:手机(或 DevTools 移动模拟)匀速滚动长页,渐变背景不再掉帧;视觉与原先一致。

### P2-16 顶栏无滚动状态,层级感弱(可选)

- **改法**:滚动超过 8px 给 `.topbar` 加 `.is-scrolled`(加深阴影 `box-shadow: var(--shadow-sm)`、底色提到 88% 白)。用一个 passive scroll 监听或页首哨兵元素 + IntersectionObserver 实现。
- **验收**:下滑时顶栏出现浅阴影,回顶恢复。

### P2-17 历史版本 `<details>` 用浏览器默认三角,样式割裂(可选)

- **改法**:
  ```css
  .history summary { list-style: none; display: flex; align-items: center; gap: 0.5rem; }
  .history summary::-webkit-details-marker { display: none; }
  .history summary::before {
    content: '▸';
    color: var(--accent-600);
    transition: transform var(--duration-fast) var(--ease-out-expo);
  }
  .history[open] summary::before { transform: rotate(90deg); }
  ```
- **验收**:折叠箭头为品牌色、开合有旋转过渡。

### P2-18 页脚年份硬编码 `© 2026`

- **位置**:`src/components/Footer.tsx:44`
- **改法**:`© {new Date().getFullYear()} PomoFlow · 专注每一个 25 分钟`。
- **验收**:跨年无需改代码。

### P2-19 `.reveal` 初始 `opacity:0` 依赖 JS 兜底(低优先)

- **位置**:`src/styles/site.css:67-78` + `src/components/Reveal.tsx`
- **现状**:纯 CSR 站点,JS 挂了本来也白屏,所以风险低;但更稳的写法是「有 JS 才隐藏」:`main.tsx` 首行 `document.documentElement.classList.add('js')`,CSS 改 `.js .reveal { opacity: 0; … }`。
- **验收**:手动移除该 class 时内容直接可见。

---

## 5. 明确不在本轮范围(backlog,不要顺手做)

| 项 | 理由 |
|---|---|
| 暗色模式 | token 体系已具备扩展条件,但需整套暗色语义色评审,单独开一轮 |
| i18n 英文版 | 当前目标用户为中文区(备案+国内云),等出海计划明确 |
| 访问统计(analytics) | 涉及隐私政策更新与选型,单独决策 |
| 展示带改成横向滚动卡片/视差 | 现有 Z 字动线信息层级合格,大改收益不确定 |
| 「用户评价 / 数据背书」板块 | 内测期无真实数据,遵守项目「诚实展示」原则,不造假数据 |

---

## 6. 整体验收清单(全部改完后过一遍)

1. `cd apps/website && npm run lint && npm test && npm run build` 全绿(CI website job 同款门禁)。
2. 视口 **375 / 768 / 1024 / 1440** 四档逐屏走查:无横向滚动条、无元素重叠、手机模型不溢出。
3. 顶栏「功能 / 下载」锚点:标题不被遮挡(P0-2);移动端汉堡菜单可开合(P0-1)。
4. 标签页 favicon、顶栏/页脚品牌标、桌面端 App 图标三者同源一致(P0-4 / P1-5)。
5. DevTools Accessibility 面板全页无 contrast 报错(P1-6)。
6. Lighthouse(移动模拟)Performance ≥ 90、SEO ≥ 95、Accessibility ≥ 95。
7. 下载区三态回归:停掉 sync-server 看错误态+重试;恢复后看 v0.2.2 双资产 + 四平台「敬请期待」;当前平台高亮。
8. 键盘 Tab 全流程 + `prefers-reduced-motion` 开启后动画全部静默。
