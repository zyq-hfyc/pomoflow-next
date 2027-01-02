/** 展示格式化 —— 纯函数,便于单测。 */

export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes < 0) return '—'
  if (bytes < 1024) return `${bytes} B`
  const units = ['KB', 'MB', 'GB']
  let value = bytes / 1024
  let unitIndex = 0
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024
    unitIndex += 1
  }
  return `${value >= 100 ? Math.round(value) : value.toFixed(1)} ${units[unitIndex]}`
}

/**
 * published_ms 是服务器 UTC 毫秒时间戳,按访客本地时区展示日期。
 * lang 缺省 zh(官网 i18n 批前只有中文面,旧调用点不用改)。
 */
export function formatDate(ms: number, lang: 'zh' | 'en' = 'zh'): string {
  return new Date(ms).toLocaleDateString(lang === 'en' ? 'en-US' : 'zh-CN', {
    year: 'numeric',
    month: 'long',
    day: 'numeric',
  })
}

