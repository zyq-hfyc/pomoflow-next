/**
 * 平台 id 与 UA 探测 —— 纯函数,便于单测。
 * 平台 id 必须与 sync-server `PLATFORMS`(release_handlers.rs)逐字一致。
 * 展示名/备注不在这里(i18n 批移入 lib/i18n-zh.ts 的 `platform` 组,按 id 取)。
 */

export type PlatformId = 'windows' | 'linux' | 'mac' | 'ios' | 'android' | 'harmony'

/** 官网展示顺序(用户阅读顺序,与服务端校验顺序无关)。 */
export const PLATFORMS: readonly PlatformId[] = [
  'windows',
  'mac',
  'linux',
  'ios',
  'android',
  'harmony',
]

export function isPlatformId(value: string): value is PlatformId {
  return (PLATFORMS as readonly string[]).includes(value)
}

/**
 * 移动平台:下载卡片 hover 弹「扫码下载」二维码浮层 —— 桌面平台不适用
 * (手机扫不了 exe/deb)。iOS / 鸿蒙安装包上架后自动获得同样交互。
 */
export const QR_DOWNLOAD_PLATFORMS: readonly PlatformId[] = [
  'android',
  'ios',
  'harmony',
]

export function supportsQrDownload(id: PlatformId): boolean {
  return QR_DOWNLOAD_PLATFORMS.includes(id)
}

/**
 * 从 User-Agent 猜测当前平台;识别不了返回 null(不高亮任何卡片)。
 * 鸿蒙浏览器的 UA 通常同时含 "Android" 与 "HarmonyOS",故先判鸿蒙。
 */
export function detectPlatform(userAgent: string): PlatformId | null {
  const ua = userAgent.toLowerCase()
  if (ua.includes('harmonyos') || ua.includes('openharmony')) return 'harmony'
  if (/(iphone|ipad|ipod)/.test(ua)) return 'ios'
  if (ua.includes('android')) return 'android'
  if (/(macintosh|mac os x)/.test(ua)) return 'mac'
  if (/(windows|win32|win64|wow64)/.test(ua)) return 'windows'
  if (/(linux|x11)/.test(ua)) return 'linux'
  return null
}
