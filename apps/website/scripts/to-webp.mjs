// 一次性脚本(P2-11):public/screenshots/*.png → 同名 .webp(quality 82)。
// 用法: node scripts/to-webp.mjs
// 转换后人工对比画质(文字截图注意色带),合格再手动删 PNG。
import { readdirSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import sharp from 'sharp'

const dir = fileURLToPath(new URL('../public/screenshots/', import.meta.url))
for (const f of readdirSync(dir).filter((x) => x.endsWith('.png'))) {
  const out = f.replace(/\.png$/, '.webp')
  await sharp(dir + f).webp({ quality: 82 }).toFile(dir + out)
  console.log('done', f, '->', out)
}
