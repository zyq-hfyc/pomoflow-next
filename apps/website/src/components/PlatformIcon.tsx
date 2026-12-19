import { siAndroid, siApple, siHarmonyos, siLinux } from 'simple-icons'
import type { PlatformId } from '../lib/platforms'

/**
 * 平台单色图标(simple-icons,CC0)。
 * siWindows 已被新版 simple-icons 下架(微软商标政策),内嵌 Windows 11
 * 四格窗口的简洁几何路径(4 等分方块 + 1.5 间隙,24 viewBox)。
 */
const WINDOWS_PATH =
  'M0 0h11.25v11.25H0zM12.75 0H24v11.25H12.75zM0 12.75h11.25V24H0zM12.75 12.75H24V24H12.75z'

const PATHS: Record<PlatformId, string> = {
  windows: WINDOWS_PATH,
  mac: siApple.path,
  linux: siLinux.path,
  android: siAndroid.path,
  ios: siApple.path,
  harmony: siHarmonyos.path,
}

export function PlatformIcon({ id, size = 18 }: { id: PlatformId; size?: number }) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="currentColor" aria-hidden="true">
      <path d={PATHS[id]} />
    </svg>
  )
}
