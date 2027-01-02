// 协议同意状态(合规批)—— 与移动端 consent_store 同语义的桌面侧实现。
//
// 语义:
// - localStorage `agreements.consented` 存 {agreement_type: version},
//   记录用户**实际勾选同意过**的版本;
// - 后管发布新版后,本地记录版本 ≠ 清单当前版本 → isConsentedToAll 不再
//   满足 → 登录页勾选框自动复位,要求重新阅读勾选(版本比对即重置);
// - 注册请求携带同意项(服务端写留痕);登录成功后把当前清单全量补报
//   (服务端 ON CONFLICT DO NOTHING 幂等,只补缺不重复)。
// - fail-open:清单拉取失败 / 服务端未发布任何协议 → 勾选行整体隐藏,
//   不阻塞登录注册;未知 type 不参与比对(宽容,与服务端校验策略一致)。

import type { AgreedAgreement, AgreementSummary } from "./api";

const CONSENT_KEY = "agreements.consented";

/** 读取本地同意记录(损坏/不可用时按空处理,下次勾选会重建)。 */
export function readConsents(): Record<string, number> {
  try {
    const raw = localStorage.getItem(CONSENT_KEY);
    if (!raw) return {};
    const parsed: unknown = JSON.parse(raw);
    if (typeof parsed !== "object" || parsed === null) return {};
    const out: Record<string, number> = {};
    for (const [k, v] of Object.entries(parsed as Record<string, unknown>)) {
      if (typeof v === "number" && Number.isFinite(v)) out[k] = v;
    }
    return out;
  } catch {
    return {};
  }
}

/**
 * 当前勾选态是否已覆盖清单全部当前版本(登录页恢复勾选用)。
 * 空清单恒 true(无协议可同意 = 无需勾选,调用方本就该隐藏勾选行)。
 */
export function isConsentedToAll(list: AgreementSummary[]): boolean {
  const consents = readConsents();
  return list.every((a) => consents[a.agreement_type] === a.version);
}

/** 记录同意(用户勾选/拦截对话框「同意并继续」时调用;写入当前清单版本)。 */
export function recordConsents(list: AgreementSummary[]): void {
  const next = { ...readConsents() };
  for (const a of list) next[a.agreement_type] = a.version;
  localStorage.setItem(CONSENT_KEY, JSON.stringify(next));
}

/** 当前清单对应的同意项(注册请求携带 / 登录后补报共用)。 */
export function itemsFor(list: AgreementSummary[]): AgreedAgreement[] {
  return list.map((a) => ({ agreement_type: a.agreement_type, version: a.version }));
}
