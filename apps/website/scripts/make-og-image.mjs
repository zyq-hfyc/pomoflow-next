// 一次性脚本(P2-12):合成 1200×630 社交分享图 → public/og-image.png。
// v14 图标(design/icon-v14-desktop-1024.png)+ 产品名 + slogan,暖纸渐变底。
// 用法: node scripts/make-og-image.mjs
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import sharp from 'sharp'

const iconPng = readFileSync(fileURLToPath(new URL('../../../design/icon-v14-desktop-1024.png', import.meta.url)))
const iconDataUri = `data:image/png;base64,${iconPng.toString('base64')}`

const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="630">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="0.6" y2="1">
      <stop offset="0" stop-color="#FAF8F5"/>
      <stop offset="1" stop-color="#EDE4D8"/>
    </linearGradient>
  </defs>
  <rect width="1200" height="630" fill="url(#bg)"/>
  <circle cx="1080" cy="80" r="220" fill="#E0522E" opacity="0.08"/>
  <circle cx="120" cy="580" r="200" fill="#7FA086" opacity="0.12"/>
  <image href="${iconDataUri}" x="110" y="165" width="300" height="300"/>
  <text x="490" y="290" font-family="Microsoft YaHei, PingFang SC, sans-serif" font-size="88" font-weight="bold" fill="#1A1714">PomoFlow</text>
  <text x="492" y="368" font-family="Microsoft YaHei, PingFang SC, sans-serif" font-size="42" font-weight="bold" fill="#C64224">专注每一个 25 分钟</text>
  <text x="492" y="432" font-family="Microsoft YaHei, PingFang SC, sans-serif" font-size="28" fill="#57534E">本地优先的番茄钟与任务管理 · 桌面与手机无缝同步</text>
</svg>`

await sharp(Buffer.from(svg)).png().toFile(fileURLToPath(new URL('../public/og-image.png', import.meta.url)))
console.log('done public/og-image.png')
