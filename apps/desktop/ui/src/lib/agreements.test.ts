// agreements.ts 同意状态机测试:localStorage 版本比对(新版自动重置)、
// 损坏数据处理、空清单宽容、同意项构造;单版本双渲染的语言选取
// (summaryTitle/detailRendition:en 且非空用 en,否则回退 zh)。纯 DOM
// (jsdom localStorage),无后端。
import { beforeEach, describe, expect, test } from "vitest";
import {
  detailRendition,
  isConsentedToAll,
  itemsFor,
  readConsents,
  recordConsents,
  summaryTitle,
} from "./agreements";
import type { AgreementDetail, AgreementSummary } from "./api";

function summary(type: string, version: number): AgreementSummary {
  return { agreement_type: type, version, title: `协议 ${type}`, published_ms: 1_767_000_000_000 };
}

function detail(): AgreementDetail {
  return {
    agreement_type: "privacy_policy",
    version: 1,
    title: "协议 zh",
    content_md: "# 协议 zh",
    content_html: "<h1>协议 zh</h1>",
    published_ms: 1_767_000_000_000,
  };
}

beforeEach(() => {
  localStorage.clear();
});

describe("agreements 同意状态机", () => {
  test("未勾选过 = 未同意;勾选后当前版本比对通过", () => {
    const list = [summary("privacy_policy", 1), summary("service_agreement", 2)];
    expect(isConsentedToAll(list)).toBe(false);
    recordConsents(list);
    expect(isConsentedToAll(list)).toBe(true);
    expect(readConsents()).toEqual({ privacy_policy: 1, service_agreement: 2 });
  });

  test("发布新版后版本不一致 → 自动复位(要求重勾)", () => {
    const v1 = [summary("privacy_policy", 1)];
    recordConsents(v1);
    // 后管发 v2 → 清单变,旧记录不再满足
    expect(isConsentedToAll([summary("privacy_policy", 2)])).toBe(false);
    // 重新勾选写新版本后恢复
    recordConsents([summary("privacy_policy", 2)]);
    expect(isConsentedToAll([summary("privacy_policy", 2)])).toBe(true);
  });

  test("空清单恒为已同意(fail-open,勾选行本就该隐藏)", () => {
    expect(isConsentedToAll([])).toBe(true);
  });

  test("清单里的未知 type 不要求本地记录覆盖之外的内容(逐项比对)", () => {
    recordConsents([summary("privacy_policy", 1)]);
    // 只差 service_agreement 未勾 → 整体未同意
    expect(isConsentedToAll([summary("privacy_policy", 1), summary("service_agreement", 1)])).toBe(false);
  });

  test("同意项构造携带类型与当前版本(注册请求/补报载荷)", () => {
    const list = [summary("privacy_policy", 3), summary("permissions_guide", 1)];
    expect(itemsFor(list)).toEqual([
      { agreement_type: "privacy_policy", version: 3 },
      { agreement_type: "permissions_guide", version: 1 },
    ]);
  });

  test("localStorage 损坏 JSON / 非法形状按空记录处理,不抛错", () => {
    localStorage.setItem("agreements.consented", "{not-json");
    expect(readConsents()).toEqual({});
    localStorage.setItem("agreements.consented", JSON.stringify({ privacy_policy: "x", ok: 2 }));
    expect(readConsents()).toEqual({ ok: 2 });
    expect(isConsentedToAll([summary("ok", 2)])).toBe(true);
  });
});

describe("单版本双渲染的语言选取", () => {
  test("en 语言且英文标题非空 → 英文;否则回退中文", () => {
    const a = { ...summary("privacy_policy", 1), title_en: "PomoFlow Privacy Policy" };
    expect(summaryTitle(a, "en")).toBe("PomoFlow Privacy Policy");
    expect(summaryTitle(a, "zh")).toBe("协议 privacy_policy");
    // 旧 server(无 title_en 字段)/ 纯中文历史版本 → 空回退 zh
    expect(summaryTitle(summary("privacy_policy", 1), "en")).toBe("协议 privacy_policy");
    // 英文标题为空串显式回退
    expect(summaryTitle({ ...a, title_en: "" }, "en")).toBe("协议 privacy_policy");
  });

  test("detailRendition:title 与 html 独立回退,en 缺失逐项退 zh", () => {
    const d = {
      ...detail(),
      title_en: "Privacy Policy",
      content_html_en: "<h1>Privacy Policy</h1>",
    };
    expect(detailRendition(d, "en")).toEqual({
      title: "Privacy Policy",
      html: "<h1>Privacy Policy</h1>",
    });
    expect(detailRendition(d, "zh")).toEqual({
      title: "协议 zh",
      html: "<h1>协议 zh</h1>",
    });
    // 英文标题有但英文正文缺失 → 标题走英文,正文回退中文(独立降级)
    expect(detailRendition({ ...d, content_html_en: "" }, "en")).toEqual({
      title: "Privacy Policy",
      html: "<h1>协议 zh</h1>",
    });
    // 双双缺失(旧 server)→ 全量 zh
    expect(detailRendition(detail(), "en")).toEqual({
      title: "协议 zh",
      html: "<h1>协议 zh</h1>",
    });
  });
});
