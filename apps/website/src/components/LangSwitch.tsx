import { setLang, useLang } from '../lib/i18n'

/**
 * 语言切换(时笺批):紧凑两段式「中文 | EN」。
 * 两个选项都用各自语言的原生名 —— 无论当前界面是哪种语言,
 * 用户都能一眼认出自己的语言(与桌面端 LanguageSetting 同口径)。
 */
export function LangSwitch() {
  const lang = useLang()
  return (
    <div className="lang-switch" role="group" aria-label="Language">
      <button type="button" aria-pressed={lang === 'zh'} onClick={() => setLang('zh')}>
        中文
      </button>
      <button type="button" aria-pressed={lang === 'en'} onClick={() => setLang('en')}>
        EN
      </button>
    </div>
  )
}
