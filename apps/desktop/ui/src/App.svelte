<script lang="ts">
  // P1.7:根 App —— 导航栏 + hash 路由出口 + 全局 timer tick 驱动。
  //
  // 拆分理由:把 P1.3-P1.5 塞在一个文件里的 687 行 App.svelte 拆成:
  //   - App.svelte(本文件):壳 + 导航 + 路由 outlet + 全局 tick 副作用
  //   - pages/TimerPage.svelte:番茄钟主页(圆环 + 控制)
  //   - pages/TasksPage.svelte:任务 CRUD(从原 App.svelte 迁过来;journal 视图 = 手账)
  //   - pages/StatsPage.svelte:统计(占位,P1.9 接 Recharts)
  //   - pages/SettingsPage.svelte:设置(从原 system 面板迁过来 + 番茄钟参数)
  //
  // 全局 tick:`$effect` 监听 `running`,true 时每秒 `tick()`,false 时清掉 interval。
  // 这样 timer 状态在所有页面共享,路由切换不丢进度。

  import { onMount } from "svelte";
  import {
    Clock,
    ListTodo,
    ChartColumn,
    Settings,
    HelpCircle,
    UserRound,
  } from "lucide-svelte";
  import { currentRoute, navigate, ROUTES } from "./lib/router.svelte";
  import { accountState, loadAccountState } from "./lib/accountState.svelte";
  import { initSyncListener } from "./lib/syncState.svelte";
  import SyncIndicator from "./components/ui/SyncIndicator.svelte";
  import ToastHost from "./components/ToastHost.svelte";
  import { initZoom } from "./lib/zoom";
  import { getDict, getLang } from "./lib/i18n.svelte";
  import { setDisplayLang, setWindowTitle } from "./lib/api";
  import {
    getTimerState,
    tick as timerTick,
    recalibrateOnVisible,
    refreshNotificationTemplate,
    initTodayStatsSync,
  } from "./lib/timer.svelte";
  import { initReminders } from "./lib/reminders.svelte";
  import { initTheme } from "./lib/theme.svelte";
  // 检查更新(2026-11-22 批):启动静默检查 + ready 恢复,状态机见 lib/updater.svelte.ts
  import { initUpdater } from "./lib/updater.svelte";
  // 开发/测试环境同步默认值(.env.development;空配置才写,managed 跳过)
  import { applySyncDefaultsOnce } from "./lib/syncDefaults";
  import brandIcon from "./assets/brand-icon.svg";
  import TimerPage from "./pages/TimerPage.svelte";
  import TasksPage from "./pages/TasksPage.svelte";
  import StatsPage from "./pages/StatsPage.svelte";
  import SettingsPage from "./pages/SettingsPage.svelte";
  import AccountPage from "./pages/AccountPage.svelte";
  import HelpPage from "./pages/HelpPage.svelte";

  // === i18n 词典(响应式;setLang 后整棵导航栏重渲染) ===
  const t = $derived(getDict());

  // 品牌名/托盘/窗口标题跟随生效语言(品牌本地化:zh=时笺 / en=PomoFlow):
  // ① 生效语言变化 → 推给 Rust(托盘菜单/tooltip、AUMID 通知签名、display_lang 落盘);
  // ② 原生窗口标题跟随页面 <title>(各页 svelte:head 设置)。tauri 2 的
  //    on_document_title_changed 只是构建器方法,conf 创建的主窗口拿不到,
  //    故用 MutationObserver 监听 head 里 title 节点变化(过滤其他 head 变更)。
  $effect(() => {
    void setDisplayLang(getLang());
    if (typeof MutationObserver === "undefined") return;
    const push = () => void setWindowTitle(document.title);
    const observer = new MutationObserver((muts) => {
      for (const m of muts) {
        const node = m.target as Element | null;
        if (
          node?.nodeName === "TITLE" ||
          node?.parentElement?.nodeName === "TITLE"
        ) {
          push();
          return;
        }
      }
    });
    observer.observe(document.head, {
      subtree: true,
      childList: true,
      characterData: true,
    });
    push(); // 初始同步一次
    return () => observer.disconnect();
  });

  // 主题:恢复 localStorage 配置并应用到 <html data-theme> / --bg-page
  initTheme();

  // === 全局 timer tick ===
  // `$effect` 在 setup 函数返回的 cleanup 里清掉 interval,组件销毁时不会泄漏。
  $effect(() => {
    const state = getTimerState();
    if (!state.running) return;
    const id = setInterval(() => timerTick(), 1000);
    return () => clearInterval(id);
  });

  onMount(() => {
    // 开发/测试环境:meta 完全未配置时写入 .env.development 默认值一次
    // (生产 managed 构建内部直接跳过;详见 lib/syncDefaults.ts)
    void applySyncDefaultsOnce(import.meta.env);
    // 顶部导航登录态(登录后品牌位换头像)+ 同步状态指示器
    void loadAccountState();
    initSyncListener();
    initZoom();
    // 回前台立即校准剩余时间(v1 visibilitychange;后台/睡眠不漂移)
    void refreshNotificationTemplate();
    document.addEventListener("visibilitychange", () => {
      if (!document.hidden) recalibrateOnVisible();
    });
    // 今日统计重同步(启动/回前台/跨午夜,v1 AppContext)
    initTodayStatsSync();
    // 任务提醒引擎(30s 轮询 + 专注抑制/补弹 + 启动补弹)
    initReminders();
    // 检查更新(腾讯式:启动静默检查 → 后台下载 → 就绪 toast;内部全兜底
    // 异常,不打扰启动;dev/插件报错静默回落)
    void initUpdater();
    // 通知权限预请求(v1 TimerPage:73-77 / useReminders:116-120:
    // 进页面即请求,而不是等首次发通知时才弹权限框)
    void (async () => {
      try {
        const { isPermissionGranted, requestPermission } = await import(
          "@tauri-apps/plugin-notification"
        );
        if (!(await isPermissionGranted())) await requestPermission();
      } catch {
        // 权限请求失败不打断启动,发通知时还会再试
      }
    })();
  });

  // === 路由渲染 ===
  const route = $derived(currentRoute());

  // v1 Navbar:每个菜单带图标,激活态 = accent 文字 + 2px 底部指示条
  const NAV_ICONS: Record<string, unknown> = {
    timer: Clock,
    tasks: ListTodo,
    stats: ChartColumn,
    settings: Settings,
    account: UserRound,
    help: HelpCircle,
  };
</script>

<main class="app app-bg">
    <ToastHost />
  <header class="topbar">
    <!-- v1:logo(品牌番茄 SVG)+ 字标居左,导航紧跟其后靠左 -->
    {#if accountState().user}
      <!-- 登录后:品牌位 = 用户头像,点击进账号页(用户要求) -->
      <button
        type="button"
        class="brand brand-user"
        onclick={() => navigate("/account")}
        title={accountState().user?.username ?? ""}
        aria-label={t.nav.account}
      >
        {#if accountState().avatar}
          <img class="brand-avatar-img" src={accountState().avatar ?? ""} alt="" />
        {:else}
          <span class="brand-avatar-fallback">
            {(accountState().user?.username ?? "?").slice(0, 1).toUpperCase()}
          </span>
        {/if}
      </button>
    {:else}
      <div class="brand">
        <span class="logo" aria-hidden="true"><img src={brandIcon} alt="" /></span>
        <h1 class="brand-name">{t.brand}</h1>
      </div>
    {/if}
    <nav class="nav" aria-label={t.nav.mainNav}>
      {#each ROUTES as r (r.path)}
        {@const Icon = NAV_ICONS[r.labelKey] as any}
        <button
          class="nav-item"
          class:active={route === r.path}
          onclick={() => navigate(r.path)}
          title={t.nav[r.labelKey]}
          aria-current={route === r.path ? "page" : undefined}
        >
          <Icon size={18} />
          <span class="nav-label">{t.nav[r.labelKey]}</span>
        </button>
      {/each}
    </nav>
    <div class="topbar-right">
      <SyncIndicator />
    </div>
  </header>

  <div class="outlet">
    {#if route === "/timer"}
      <TimerPage />
    {:else if route === "/tasks"}
      <TasksPage />
    {:else if route === "/stats"}
      <StatsPage />
    {:else if route === "/settings"}
      <SettingsPage />
    {:else if route === "/account"}
      <AccountPage />
    {:else if route === "/help"}
      <HelpPage />
    {:else}
      <TimerPage />
    {/if}
  </div>
</main>

<style>
  /* 背景由全局 .app-bg(app.css)提供:var(--bg-page) = 主题渐变或
     背景图(theme store 注入 <html> 内联)。这里绝不能再铺不透明底色,
     否则会像 v2 早期 bug 一样把预设/自定义背景整层盖住 */
  .app {
    display: flex;
    flex-direction: column;
    width: 100%;
    height: 100vh;
    color: var(--color-text);
  }

  /* v1 Navbar:19 —— h-16 / bg-white/85 + blur + 底边框,无阴影 */
  .topbar-right {
    margin-left: auto;
    display: flex;
    align-items: center;
    gap: 0.5rem;
    padding-right: 0.5rem;
  }

  .topbar {
    display: flex;
    align-items: center;
    min-height: var(--topbar-height, 43px);
    padding: 0 1.5rem;
    border-bottom: 1px solid var(--color-border);
    background: color-mix(in srgb, var(--color-surface) 85%, transparent);
    backdrop-filter: blur(8px);
    flex-shrink: 0;
    gap: 1.25rem;
  }

  .brand-user {
    padding: 0;
    border: none;
    background: transparent;
    cursor: pointer;
    display: flex;
    align-items: center;
  }
  .brand-user:hover {
    opacity: 0.85;
  }
  .brand-avatar-img,
  .brand-avatar-fallback {
    width: 26px;
    height: 26px;
    border-radius: 50%;
    overflow: hidden;
    display: flex;
    align-items: center;
    justify-content: center;
  }
  .brand-avatar-img {
    object-fit: cover;
    border: 1.5px solid color-mix(in srgb, var(--color-accent-500) 45%, transparent);
  }
  .brand-avatar-fallback {
    background: color-mix(in srgb, var(--color-accent-500) 14%, transparent);
    color: var(--color-accent-600);
    font-size: 13px;
    font-weight: 600;
  }
  .brand {
    display: flex;
    align-items: center;
    gap: 0.6rem;
  }
  /* v1:字标 text-lg(18px) font-semibold tracking-tight accent-700 */
  .brand h1 {
    margin: 0;
    font-size: 1.125rem; /* 18px */
    font-weight: 600;
    letter-spacing: -0.025em;
    color: var(--color-accent-700);
  }
  .logo {
    display: inline-flex;
  }
  .logo img {
    display: block;
    width: 26px;
    height: 26px;
    border-radius: 6px;
  }

  /* v1 Navbar:菜单靠左(紧跟 logo),激活 = accent 文字 + 2px 底部指示条 */
  .nav {
    display: flex;
    gap: 0.25rem;
    align-self: stretch;
  }
  .nav-item {
    position: relative;
    display: inline-flex;
    align-items: center;
    gap: 0.4rem;
    padding: 0 0.9rem;
    border: none;
    border-radius: 0;
    background: transparent;
    color: var(--color-text-muted);
    font-size: 0.875rem;
    font-weight: 500; /* v1 非激活 font-medium,激活 font-semibold */
    cursor: pointer;
    transition: color 0.15s;
  }
  .nav-item:hover {
    color: var(--color-text);
  }
  .nav-item.active {
    color: var(--color-accent-600);
    font-weight: 600;
  }
  .nav-item.active::after {
    content: "";
    position: absolute;
    left: 0.5rem;
    right: 0.5rem;
    bottom: 0;
    height: 2px;
    border-radius: 1px;
    background: var(--color-accent-500);
  }

  /* v1 Navbar 响应式:菜单文字 lg(≥1024) 才显示,品牌字 sm(≥640) 才显示 */
  @media (max-width: 1023px) {
    .nav-label {
      display: none;
    }
    .nav-item {
      padding: 0 0.75rem;
    }
  }
  @media (max-width: 639px) {
    .brand-name {
      display: none;
    }
  }

  .outlet {
    flex: 1;
    overflow: auto;
  }
</style>