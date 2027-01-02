import '@fontsource/inter/400.css'
import '@fontsource/inter/500.css'
import '@fontsource/inter/600.css'
import '@fontsource/inter/700.css'
import '@fontsource/noto-sans-sc/400.css'
import '@fontsource/noto-sans-sc/500.css'
import '@fontsource/noto-sans-sc/600.css'
import '@fontsource/noto-sans-sc/700.css'
import './styles/tokens.css'
import './styles/site.css'
import './styles/showcase.css'
import './styles/mockups.css'

import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { App } from './App'
import { bootI18n } from './lib/i18n'

// P2-19:「有 JS 才隐藏 .reveal」——CSS 用 .js .reveal 门控,JS 挂了内容直接可见。
document.documentElement.classList.add('js')

// 时笺批:render 前完成语言仲裁(?lang= > localStorage > 浏览器语言),
// 首帧即正确语言,并同步 <head> 的 title/meta/og 文案。
bootI18n()

const rootElement = document.getElementById('root')
if (!rootElement) {
  throw new Error('找不到 #root 挂载点')
}

createRoot(rootElement).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
