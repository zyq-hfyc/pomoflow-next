import '@testing-library/jest-dom/vitest'
import { cleanup } from '@testing-library/react'
import { afterEach, vi } from 'vitest'

// 未开启 vitest globals 时,testing-library 的自动 cleanup 不生效,手动注册。
afterEach(() => {
  cleanup()
})

// 时笺批:jsdom navigator.language 默认 en-US,而官网 zh 是主断言面。
// setupFiles 先于测试模块执行,这里统一钉 zh-CN;需要其他语言的用例
// 自己再 spy 覆盖(后 spy 胜出)。
vi.spyOn(Navigator.prototype, 'language', 'get').mockReturnValue('zh-CN')
