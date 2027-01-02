//! AgreementModal 拉取失败/重试测试(2027-01-02 协议展示修复批)。
//!
//! 锁:① 拉取失败 → 显示错误 + 重试按钮(不再停留「正在加载协议」);
//! ② 点重试 → effect 重新拉取(attempt 必须在 effect 依赖里,否则重试
//! 按钮点了没反应 —— 本测试就是修这个 regression 的)。

import { describe, expect, test, beforeEach, vi } from "vitest";
import { flushSync, mount } from "svelte";

vi.mock("../../lib/api", () => ({ agreementGet: vi.fn() }));

import { agreementGet } from "../../lib/api";
import AgreementModal from "./AgreementModal.svelte";
// 组件 <style> 源文本(vite ?raw,类型由 vite/client 环境声明)——
// 宽表 CSS 锁用;vitest/jsdom 不做布局也不注入组件样式到 head
import modalSource from "./AgreementModal.svelte?raw";

// 等微任务队列排空(effect 里的 .then/.catch 落地)
const settle = () => new Promise((r) => setTimeout(r, 0));

const DETAIL = {
  agreement_type: "privacy_policy",
  version: 1,
  title: "时笺 隐私政策",
  content_md: "# 时笺 隐私政策\n\n正文",
  content_html: "<h1>时笺 隐私政策</h1><p>正文</p>",
  title_en: "PomoFlow Privacy Policy",
  content_md_en: "# PomoFlow Privacy Policy",
  content_html_en: "<h1>PomoFlow Privacy Policy</h1>",
  published_ms: 1767225600000,
};

function mountModal() {
  const target = document.createElement("div");
  document.body.appendChild(target);
  const onClose = vi.fn();
  mount(AgreementModal, {
    target,
    props: { agreementType: "privacy_policy", open: true, onClose },
  });
  flushSync();
  return target;
}

beforeEach(() => {
  document.body.innerHTML = "";
  vi.mocked(agreementGet).mockReset();
});

describe("AgreementModal · 失败与重试", () => {
  test("拉取失败 → 显示错误与重试按钮,标题回落协议 slug", async () => {
    vi.mocked(agreementGet).mockRejectedValueOnce("网络错误");
    const target = mountModal();
    await settle();
    flushSync();
    expect(target.querySelector(".load-error")?.textContent).toContain("网络错误");
    expect(target.querySelector("button.retry")?.textContent).toBe("重试");
    expect(target.querySelector("h3")?.textContent).toBe("privacy_policy");
  });

  test("点重试 → 重新拉取成功 → 正文渲染(锁 attempt 进 effect 依赖)", async () => {
    vi.mocked(agreementGet)
      .mockRejectedValueOnce("网络错误")
      .mockResolvedValueOnce(DETAIL);
    const target = mountModal();
    await settle();
    flushSync();
    expect(target.querySelector(".load-error")).toBeTruthy();

    (target.querySelector("button.retry") as HTMLButtonElement).click();
    flushSync();
    await settle();
    flushSync();

    expect(agreementGet).toHaveBeenCalledTimes(2);
    expect(target.querySelector(".load-error")).toBeNull();
    expect(target.querySelector(".doc")?.innerHTML).toContain("时笺 隐私政策");
    expect(target.querySelector("h3")?.textContent).toBe("时笺 隐私政策");
  });
});

describe("AgreementModal · 宽表自适应(2027-01-02 三端自适应批)", () => {
  // 8 列合规清单表在 ~632px 弹窗内容宽里装不下,默认 table 布局会逐字竖排;
  // 锁「块级 + 横向滚动 + 单元格单行」CSS(与 sync-server view 页、移动端
  // AgreementPage 的各自回归测试形成三端锁定)。
  test("8 列宽表进 .doc 渲染,CSS 锁横向滚动不逐字竖排", async () => {
    vi.mocked(agreementGet).mockResolvedValueOnce({
      ...DETAIL,
      content_html:
        "<p>依据相关监管要求披露如下。</p>" +
        "<table><thead><tr><th>业务场景</th><th>信息项</th><th>是否敏感个人信息</th>" +
        "<th>使用目的</th><th>使用场景</th><th>存储位置</th><th>保留期限</th></tr></thead>" +
        "<tbody><tr><td>注册/登录</td><td>用户名</td><td>否</td><td>创建账号</td>" +
        "<td>注册时</td><td>服务端</td><td>账号有效期内</td></tr></tbody></table>",
    });
    const target = mountModal();
    await settle();
    flushSync();

    // 表格结构进入 .doc:7 列表头 + 1 行数据
    expect(target.querySelectorAll(".doc table th").length).toBe(7);
    expect(target.querySelectorAll(".doc table tbody tr").length).toBe(1);

    // jsdom 不做布局,且 vitest 下组件 CSS 外链不注入 head —— 直接锁组件
    // <style> 源文本:表格块级可横滑 + 单元格不换行(改回默认 table 布局时
    // 此测试红;与 view 页/移动端测试构成三端锁定)
    const style = modalSource.match(/<style>([\s\S]*?)<\/style>/)?.[1] ?? "";
    expect(style).toMatch(/\.doc\s+:global\(table\)\s*\{[^}]*display:\s*block/);
    expect(style).toMatch(/\.doc\s+:global\(table\)\s*\{[^}]*overflow-x:\s*auto/);
    expect(style).toMatch(
      /\.doc\s+:global\(th\),\s*\.doc\s+:global\(td\)\s*\{[^}]*white-space:\s*nowrap/,
    );
  });
});
