/**
 * English dictionary — shape locked to `Dict` (typeof zh) by the compiler;
 * a missing/extra key or a wrong-nested object is a type error here.
 * Brand model: the en face carries "PomoFlow" inline in its values.
 */
import type { Dict } from './i18n-zh'

export const en: Dict = {
  brand: 'PomoFlow',
  docTitle: 'PomoFlow · Focus on every 25 minutes',
  metaDescription: 'PomoFlow — a local-first pomodoro timer and task manager with multi-device sync.',
  ogDescription:
    'A local-first pomodoro timer and task manager, syncing seamlessly between desktop and mobile.',
  skipToContent: 'Skip to main content',

  nav: {
    ariaLabel: 'Main navigation',
    features: 'Features',
    downloads: 'Download',
    cta: 'Download now',
    directDownload: 'Directly download {file}',
    openMenu: 'Open menu',
    closeMenu: 'Close menu',
    languageAria: 'Language',
  },

  hero: {
    badge: 'Local-first · Multi-device sync',
    titleLine1: 'Focus on every',
    titleEm: '25 minutes',
    lead: 'PomoFlow packs a pomodoro timer, task management, and a yearly review into one quiet app. Your data stays yours, syncing seamlessly between desktop and mobile.',
    downloadPlatform: 'Download for {platform}',
    freeDownload: 'Free download',
    exploreFeatures: 'Explore features',
    platformsLine: 'Windows · macOS · Linux · iOS · Android · HarmonyOS',
    shotTimer: 'PomoFlow · Pomodoro',
  },

  showcase: {
    heading: 'From breaking tasks down to looking back — one complete focus loop',
    lead: 'More than a timer — tasks, focus, records, and reviews. PomoFlow walks through every step with you.',
    harmony: 'HarmonyOS',
    shots: {
      tasks: 'PomoFlow · Tasks',
      stats: 'PomoFlow · Stats',
      sync: 'PomoFlow · Windows',
      journal: 'PomoFlow · Journal',
    },
    items: {
      focus: {
        title: 'Pomodoro focus',
        description:
          'Customizable focus and break rhythms, with system notifications when tasks come due — getting started feels effortless.',
        bullets: [
          'Freely tune focus / short break / long break rhythms',
          'Task reminders pop up as system notifications',
          'Daily review and motto cards sit right below the timer',
        ],
      },
      tasks: {
        title: 'Tasks & projects',
        description:
          'Three-level project nesting, tags, subtasks, repeating tasks, and drag-to-reorder — complex plans travel light.',
        bullets: [
          'Project trees nest three levels deep; drag to reorder',
          'Subtask breakdown + cross-filtering by tag',
          'Repeating-task engine: daily reports and weekly plans, set once',
        ],
      },
      stats: {
        title: 'Stats & yearly review',
        description:
          'Trends, breakdowns, and highlights at a glance — plus a year-end report that belongs to you alone.',
        bullets: [
          'Switch across day / week / month / quarter / half-year / year',
          'Trend bars and project rings follow your theme in one palette',
          'One-click yearly review; export your data anytime',
        ],
      },
      sync: {
        title: 'Multi-device cloud sync',
        description:
          'Windows / macOS / Linux / iOS / Android / HarmonyOS — sign in once and everything syncs.',
        bullets: [
          'Local-first: works offline, syncs when online',
          'Conflicts merge automatically — data is never lost',
          'One account, six platforms, seamless handoff',
        ],
      },
      journal: {
        title: 'Journal & quick notes',
        description:
          'A month of colored dots shows completion at a glance; pick a day to gather todos, tasks, and reviews on one screen.',
        bullets: [
          'Month dots: green all done · red overdue · gray untouched',
          'The selected day groups todos / tasks / reviews together',
          'Quick notes support tags; weekly and monthly reviews anytime',
        ],
      },
    },
  },

  downloads: {
    heading: 'Choose your platform',
    lead: 'Free to download, local-first by design. One account syncs across all your devices.',
    loadError: 'Failed to load the release list. Please try again later.',
    retry: 'Retry',
    empty: 'No official release yet — stay tuned.',
    latest: 'Latest',
    publishedAt: 'Released {date}',
    currentPlatform: 'This device',
    downloadCta: '{size} · Download',
    comingSoon: 'Coming soon',
    qrAria: 'Scan to download the {platform} installer on your phone',
    qrHint: 'Scan · Direct download',
    history: 'Version history ({count})',
  },

  platform: {
    windows: { label: 'Windows', note: 'Windows 10 / 11' },
    mac: { label: 'macOS', note: 'Apple Silicon & Intel' },
    linux: { label: 'Linux', note: 'AppImage / deb / rpm' },
    ios: { label: 'iOS', note: 'TestFlight / ipa' },
    android: { label: 'Android', note: 'Direct APK install' },
    harmony: { label: 'HarmonyOS', note: 'HAP package' },
  },

  footer: {
    slogan: 'Local-first pomodoro and task management. Your data belongs to you.',
    siteNav: 'Site navigation',
    siteCol: 'Site',
    features: 'Features',
    downloads: 'Download',
    privacy: 'Privacy Policy',
    contact: 'Contact us',
    backToTop: 'Back to top',
    platformCol: 'Platforms',
    platformsDesktop: 'Windows · macOS · Linux',
    platformsMobile: 'iOS · Android · HarmonyOS',
    ideaCol: 'Principles',
    ideaLocalFirst: 'Local-first · Your data',
    ideaSync: 'Multi-device sync · One-click export',
    copyright: '© {year} PomoFlow · Focus on every 25 minutes',
  },
}
