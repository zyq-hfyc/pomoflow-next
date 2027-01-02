<script lang="ts">
  // 设置页「中英切换」标签 —— v1 components/Settings/LanguageSetting.tsx 移植。
  // 三张大选项卡(跟随系统 / 中文 / English),点击即时 setLang,当前项 accent 高亮 + 徽标。
  // label/sub 用语言原生名(不随界面语言变,与 v1 一致);
  // 「跟随系统」卡的 sub 动态显示当前解析到的语言原生名(如 中文)。

  import { Check } from "lucide-svelte";
  import {
    getDict,
    getLang,
    getLangSetting,
    setLang,
    type LangSetting,
  } from "../../lib/i18n.svelte";
  import type { Lang } from "../../lib/i18n";

  const t = $derived(getDict());
  const setting = $derived(getLangSetting());
  const lang = $derived(getLang());

  // zh/en 卡:v1 语义,label 用语言原生名、sub 用「另一门语言的名字」硬编码
  // (v1 LanguageSetting.tsx:8-11:英文卡 sub='英文'),不随界面语言变
  const NATIVE: Record<Lang, { label: string; sub: string }> = {
    zh: { label: "中文", sub: "Chinese" },
    en: { label: "English", sub: "英文" },
  };
  // 「跟随系统」卡 sub = 当前解析到的生效语言原生名(响应式,切系统后重渲染)
  const systemSub = $derived(lang === "en" ? "English" : "中文");

  const KEYS: LangSetting[] = ["system", "zh", "en"];
</script>

<div>
  <h2 class="tab-title">{t.settings.language.title}</h2>
  <p class="desc">{t.settings.language.desc}</p>

  <div class="options">
    {#each KEYS as key (key)}
      {@const active = setting === key}
      <button
        type="button"
        class="option"
        class:active
        aria-pressed={active}
        onclick={() => setLang(key)}
      >
        {#if active}
          <span class="badge"><Check size={16} /></span>
        {/if}
        <span class="label">
          {key === "system" ? t.settings.language.system : NATIVE[key].label}
        </span>
        <span class="sub">{key === "system" ? systemSub : NATIVE[key].sub}</span>
      </button>
    {/each}
  </div>
</div>

<style>
  .tab-title {
    margin: 0 0 0.5rem;
    font-size: 1.1rem;
    font-weight: 700;
    color: var(--color-text);
  }
  .desc {
    margin: 0 0 1.25rem;
    font-size: 0.85rem;
    color: var(--color-text-muted);
    line-height: 1.5;
  }

  .options {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: 0.75rem;
    max-width: 36rem;
  }
  .option {
    position: relative;
    height: 64px;
    border: 2px solid var(--color-border);
    border-radius: var(--radius-md);
    background: var(--color-surface);
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 0.1rem;
    cursor: pointer;
    transition: border-color 0.15s, background 0.15s;
  }
  .option:hover {
    border-color: var(--color-neutral-300);
  }
  .option.active {
    border-color: var(--color-accent-500);
    background: var(--color-accent-50);
  }
  .badge {
    position: absolute;
    top: 6px;
    right: 6px;
    color: var(--color-accent-500);
    display: inline-flex;
  }
  .label {
    font-size: 1rem;
    font-weight: 600;
    color: var(--color-text);
  }
  .sub {
    font-size: 0.75rem;
    color: var(--color-neutral-400);
  }
</style>
