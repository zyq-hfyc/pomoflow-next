<script lang="ts">
  // 协议全文阅读弹窗(合规批)—— 登录页勾选行点协议名打开(微信式),
  // 帮助页「法律协议」tab 共用。骨架仿 AccountModal:backdrop 点击 +
  // Escape 关闭,role=dialog。
  //
  // content_html(_en)由 sync-server 渲染并净化(原始 HTML 事件流降级转义为
  // 可见文本,见 agreement_handlers::render_markdown),{@html} 注入安全;
  // CSP default-src 'self' 只拦外链资源,不影响 DOM 注入。失败可重试。
  // 语言:单版本双渲染 —— app 为英文且服务端下发了英文版则展示英文,否则回退中文。
  import { getDict, getLang } from "../../lib/i18n.svelte";
  import { agreementGet, type AgreementDetail } from "../../lib/api";
  import { detailRendition } from "../../lib/agreements";

  let {
    agreementType,
    open,
    onClose,
  }: {
    /** null = 未打开或无目标;5 类 slug 之一 */
    agreementType: string | null;
    open: boolean;
    onClose: () => void;
  } = $props();

  const t = $derived(getDict());
  const lang = $derived(getLang());
  let detail = $state<AgreementDetail | null>(null);
  let loading = $state(false);
  let error = $state<string | null>(null);
  // 失败重试:attempt 进 effect 依赖,点重试 +1 重跑拉取
  let attempt = $state(0);
  /** 当前语言下的标题/正文(en 缺失回退 zh);未拉到详情时为 null */
  const rendition = $derived(detail ? detailRendition(detail, lang) : null);

  $effect(() => {
    void attempt; // 建立依赖:点重试 attempt +1 → 本 effect 重跑重新拉取
    if (!open || !agreementType) return;
    detail = null;
    error = null;
    loading = true;
    let cancelled = false;
    agreementGet(agreementType)
      .then((d) => {
        if (cancelled) return;
        detail = d;
        loading = false;
      })
      .catch((e) => {
        if (cancelled) return;
        error = String(e);
        loading = false;
      });
    return () => {
      cancelled = true;
    };
  });

  function retry() {
    attempt += 1;
  }

  function onKeydown(e: KeyboardEvent) {
    if (open && e.key === "Escape") onClose();
  }
</script>

<svelte:window onkeydown={onKeydown} />

{#if open && agreementType}
  <div
    class="overlay"
    role="presentation"
    onclick={(e) => e.target === e.currentTarget && onClose()}
  >
    <div class="modal" role="dialog" aria-modal="true" aria-label={rendition?.title ?? agreementType}>
      <h3>{rendition?.title ?? (loading ? t.agreements.loading : agreementType)}</h3>
      <div class="body">
        {#if loading}
          <p class="hint">{t.agreements.loading}</p>
        {:else if error}
          <p class="load-error" role="alert">⚠ {error}</p>
          <button type="button" class="retry" onclick={retry}>{t.agreements.retry}</button>
        {:else if detail}
          {@const v = detail.version}
          <div class="meta">v{v}{detail.published_ms ? ` · ${new Date(detail.published_ms).toLocaleDateString()}` : ""}</div>
          <!-- 净化后的服务端渲染 HTML(见文件头注释;语言按 app locale 选取) -->
          <div class="doc">{@html rendition ? rendition.html : ""}</div>
        {/if}
      </div>
      <button type="button" class="close" onclick={onClose}>{t.common.close}</button>
    </div>
  </div>
{/if}

<style>
  .overlay {
    position: fixed;
    inset: 0;
    background: rgb(0 0 0 / 32%);
    display: flex;
    align-items: center;
    justify-content: center;
    z-index: 1000;
  }
  .modal {
    width: min(680px, 92vw);
    background: var(--color-surface, #fff);
    border-radius: 16px;
    padding: 20px 24px;
    box-shadow: var(--shadow-lg, 0 10px 40px rgb(0 0 0 / 20%));
    display: flex;
    flex-direction: column;
  }
  .modal h3 {
    margin: 0;
    font-size: 15px;
    font-weight: 500;
    color: var(--color-text);
  }
  .body {
    max-height: 70vh;
    overflow-y: auto;
    margin-top: 12px;
    font-size: 13px;
    line-height: 1.75;
    color: var(--color-text-muted);
    word-break: break-word;
  }
  .meta {
    font-size: 12px;
    color: var(--color-neutral-400, #a8a29e);
    margin-bottom: 8px;
  }
  /* 阅读态排版(与 sync-server view 页风格对齐) */
  .doc :global(h1),
  .doc :global(h2),
  .doc :global(h3) {
    color: var(--color-text);
    line-height: 1.4;
  }
  .doc :global(h2) {
    margin-top: 1.6rem;
    font-size: 14px;
  }
  /* 宽表自适应(合规清单 5-8 列):弹窗 ~632px 内容宽装不下 8 列自然宽度,
  逐字竖排;改块级 + 横向滚动保持列完整(与 sync-server view 页同款) */
  .doc :global(table) {
    border-collapse: collapse;
    display: block;
    overflow-x: auto;
    margin: 0.8rem 0;
  }
  .doc :global(th),
  .doc :global(td) {
    border: 1px solid var(--color-border);
    padding: 0.35rem 0.55rem;
    text-align: left;
    font-size: 12px;
    vertical-align: top;
    white-space: nowrap;
  }
  .doc :global(th) {
    background: var(--color-neutral-50, #f5f5f4);
  }
  .hint {
    color: var(--color-neutral-400, #a8a29e);
  }
  .load-error {
    color: #991b1b;
    background: #fee2e2;
    border-radius: 8px;
    padding: 8px 10px;
  }
  .retry {
    margin-top: 10px;
    padding: 8px 16px;
    font-size: 13px;
    border: 1px solid var(--color-border);
    border-radius: 8px;
    background: transparent;
    color: var(--color-accent-600);
    cursor: pointer;
    font-family: inherit;
  }
  .retry:hover {
    background: color-mix(in srgb, var(--color-accent-500) 10%, transparent);
  }
  .close {
    margin-top: 14px;
    align-self: flex-end;
    padding: 8px 20px;
    font-size: 13px;
    border: none;
    border-radius: 8px;
    background: var(--color-accent-500);
    color: #fff;
    cursor: pointer;
    font-family: inherit;
  }
  .close:hover {
    opacity: 0.9;
  }
</style>
