//! i18n.svelte.ts 三态语言机制回归锁(时笺批)—— 跟随系统(新默认)/中文/English。
//!
//! 锁 1:缺值 → 设置 'system',生效语言按 navigator.language 解析(zh-CN → zh)。
//! 锁 2:navigator en-US + 缺值 → 生效 en(系统优先于默认 zh)。
//! 锁 3:存值 zh/en 显式选择永久生效(覆盖系统语言,存量用户语义不变)。
//! 锁 4:非法存值 → 回 'system'。
//! 锁 5:setLang 落盘原始设置值 + html lang;切回 'system' 重新按系统解析。
//! 锁 6:品牌名跟随生效语言(zh=时笺 / en=PomoFlow)+ detectSystemLang 变体归一。
//!
//! 实现细节:i18n.svelte.ts 是模块级 $state 单例(与 updater.svelte.test.ts
//! 同款),vi.resetModules() + 动态 import 保证每条测试拿到全新状态;
//! navigator.language 全局 spy 由 src/vitest.setup.ts 钉 zh-CN,需要其他
//! 语言的用例自行再 spy 覆盖(后 spy 胜出)。

import { describe, expect, test, beforeEach, vi } from "vitest";

const KEY = "pomoflow-lang";

async function fresh() {
  vi.resetModules();
  return await import("./i18n.svelte");
}

function stubNavigatorLang(lang: string) {
  vi.spyOn(Navigator.prototype, "language", "get").mockReturnValue(lang);
}

beforeEach(() => {
  localStorage.clear();
  stubNavigatorLang("zh-CN");
});

describe("i18n 三态语言设置", () => {
  test("缺值 → system,生效语言随系统(navigator zh-CN → zh)", async () => {
    const m = await fresh();
    expect(m.getLangSetting()).toBe("system");
    expect(m.getLang()).toBe("zh");
  });

  test("navigator en-US + 缺值 → 生效 en(跟随系统优先于默认 zh)", async () => {
    stubNavigatorLang("en-US");
    const m = await fresh();
    expect(m.getLangSetting()).toBe("system");
    expect(m.getLang()).toBe("en");
  });

  test.each([
    ["zh", "zh", "en-US"],
    ["en", "en", "zh-CN"],
  ] as const)("存值 %s 显式生效(系统 %s 不覆盖)", async (saved, expected, nav) => {
    stubNavigatorLang(nav);
    localStorage.setItem(KEY, saved);
    const m = await fresh();
    expect(m.getLangSetting()).toBe(saved);
    expect(m.getLang()).toBe(expected);
  });

  test("非法存值 → 回 system(按系统解析)", async () => {
    localStorage.setItem(KEY, "fr");
    const m = await fresh();
    expect(m.getLangSetting()).toBe("system");
    expect(m.getLang()).toBe("zh");
  });

  test("setLang 落盘 + html lang;setLang('system') 回随系统重新解析", async () => {
    const m = await fresh();
    m.setLang("en");
    expect(m.getLangSetting()).toBe("en");
    expect(m.getLang()).toBe("en");
    expect(localStorage.getItem(KEY)).toBe("en");
    expect(document.documentElement.lang).toBe("en");
    m.setLang("system");
    expect(m.getLangSetting()).toBe("system");
    expect(m.getLang()).toBe("zh"); // 重新按当前系统(navigator zh-CN)解析
    expect(localStorage.getItem(KEY)).toBe("system");
    expect(document.documentElement.lang).toBe("zh");
  });

  test("品牌名跟随生效语言:zh 面 时笺 / en 面 PomoFlow", async () => {
    const m = await fresh();
    expect(m.getDict().brand).toBe("时笺");
    m.setLang("en");
    expect(m.getDict().brand).toBe("PomoFlow");
  });

  test("detectSystemLang:zh* 变体归一为 zh,其余 en", async () => {
    const m = await fresh();
    stubNavigatorLang("zh-TW");
    expect(m.detectSystemLang()).toBe("zh");
    stubNavigatorLang("en-GB");
    expect(m.detectSystemLang()).toBe("en");
  });
});
