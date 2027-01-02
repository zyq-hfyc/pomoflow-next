// agreements.ts 同意状态机测试:localStorage 版本比对(新版自动重置)、
// 损坏数据处理、空清单宽容、同意项构造。纯 DOM(jsdom localStorage),无后端。
import { beforeEach, describe, expect, test } from "vitest";
import {
  isConsentedToAll,
  itemsFor,
  readConsents,
  recordConsents,
} from "./agreements";
import type { AgreementSummary } from "./api";

function summary(type: string, version: number): AgreementSummary {
  return { agreement_type: type, version, title: `协议 ${type}`, published_ms: 1_767_000_000_000 };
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
