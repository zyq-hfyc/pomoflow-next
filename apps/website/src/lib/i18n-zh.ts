/**
 * 中文词典(权威形状 —— `export type Dict = typeof zh` 锁定 en 同构)。
 * 品牌模型:zh 面 = 时笺,en 面 = PomoFlow(品牌名内嵌在各自词典值里,
 * 不做插值抽象 —— 与桌面端 i18n/zh.ts 同一口径)。
 */
export type Dict = typeof zh

export const zh = {
  brand: '时笺',
  docTitle: '时笺 · 专注每一个 25 分钟',
  metaDescription: '时笺 —— 本地优先的番茄钟与任务管理,多端同步。',
  ogDescription: '本地优先的番茄钟与任务管理,桌面与手机之间无缝同步。',
  skipToContent: '跳到主要内容',

  nav: {
    ariaLabel: '主导航',
    features: '功能',
    downloads: '下载',
    cta: '立即下载',
    directDownload: '直接下载 {file}',
    openMenu: '打开菜单',
    closeMenu: '关闭菜单',
    languageAria: 'Language',
  },

  hero: {
    badge: '本地优先 · 多端云同步',
    titleLine1: '专注每一个',
    titleEm: '25 分钟',
    lead: '时笺把番茄钟、任务管理和年度复盘装进一个安静的应用。数据留在你手里,桌面与手机之间无缝同步。',
    downloadPlatform: '下载 {platform} 版',
    freeDownload: '免费下载',
    exploreFeatures: '了解功能',
    platformsLine: 'Windows · macOS · Linux · iOS · Android · 鸿蒙',
    shotTimer: '时笺 · 番茄钟',
  },

  showcase: {
    heading: '从拆解到复盘,走完专注的完整循环',
    lead: '不只是计时器——任务、专注、记录、回顾,时笺陪你走完每一个环节。',
    /** 同步示意平台行里的鸿蒙(en 面用 HarmonyOS);其余五个平台名双语同形。 */
    harmony: '鸿蒙',
    /** 截图窗口(ShotFrame)标题,随品牌走。 */
    shots: {
      tasks: '时笺 · 任务清单',
      stats: '时笺 · 统计',
      sync: '时笺 · Windows',
      journal: '时笺 · 手账',
    },
    items: {
      focus: {
        title: '番茄钟专注',
        description: '可定制的专注与休息节奏,任务到点系统通知提醒,让「开始」变得毫不费力。',
        bullets: [
          '专注 / 短休 / 长休节奏自由调节',
          '任务提醒到点弹出系统通知',
          '今日复盘与座右铭卡片就在钟下',
        ],
      },
      tasks: {
        title: '任务与项目管理',
        description: '项目三层嵌套、标签、子任务、重复任务与拖拽排序,复杂计划也能轻装上阵。',
        bullets: [
          '项目树三层嵌套,拖拽即排序',
          '子任务拆解 + 标签交叉筛选',
          '重复任务引擎:日报、周计划一次设置',
        ],
      },
      stats: {
        title: '统计与年度复盘',
        description: '趋势、分布、亮点一目了然;年末还有一份专属于你的年度报告。',
        bullets: [
          '今日 / 本周 / 本月 / 季度 / 半年 / 年,六种维度切换',
          '趋势柱状与项目分布环图,跟随主题统一配色',
          '年度复盘一键生成,数据随时导出',
        ],
      },
      sync: {
        title: '多端云同步',
        description: 'Windows / macOS / Linux / iOS / Android / 鸿蒙全端覆盖,登录账号即同步。',
        bullets: [
          '本地优先:断网可用,联网即同步',
          '冲突自动合并,永不丢数据',
          '同一账号,六端无缝接力',
        ],
      },
      journal: {
        title: '手账与随手记',
        description: '月历点色一眼看穿完成度,选中日把待办、任务、复盘收拢在一屏。',
        bullets: [
          '月历点色:绿全完成 · 红有欠账 · 灰空白',
          '选中日分组展示待办 / 任务 / 复盘',
          '随手记支持标签,周复盘月复盘随手可写',
        ],
      },
    },
  },

  downloads: {
    heading: '选择你的平台',
    lead: '免费下载,数据本地优先。同一账号即可在所有设备间同步。',
    loadError: '版本列表加载失败,请稍后重试。',
    retry: '重试',
    empty: '正式版本尚未发布,敬请期待。',
    latest: '最新版',
    publishedAt: '{date} 发布',
    currentPlatform: '当前平台',
    downloadCta: '{size} · 下载',
    comingSoon: '敬请期待',
    qrAria: '手机扫码下载 {platform} 版安装包',
    qrHint: '手机扫码 · 直接下载',
    history: '历史版本({count})',
  },

  /** 平台展示名/备注(与 platforms.ts 的 PlatformId 一一对应)。 */
  platform: {
    windows: { label: 'Windows', note: 'Windows 10 / 11' },
    mac: { label: 'macOS', note: 'Apple Silicon & Intel' },
    linux: { label: 'Linux', note: 'AppImage / deb / rpm' },
    ios: { label: 'iOS', note: 'TestFlight / ipa' },
    android: { label: 'Android', note: 'APK 直接安装' },
    harmony: { label: '鸿蒙 HarmonyOS', note: 'HAP 安装包' },
  },

  footer: {
    slogan: '本地优先的番茄钟与任务管理,数据永远属于你。',
    siteNav: '站点导航',
    siteCol: '站点',
    features: '功能',
    downloads: '下载',
    privacy: '隐私政策',
    contact: '联系我们',
    backToTop: '回到顶部',
    platformCol: '平台',
    platformsDesktop: 'Windows · macOS · Linux',
    platformsMobile: 'iOS · Android · 鸿蒙',
    ideaCol: '理念',
    ideaLocalFirst: '本地优先 · 数据自主',
    ideaSync: '多端同步 · 一键导出',
    copyright: '© {year} 时笺 · 专注每一个 25 分钟',
  },
}
