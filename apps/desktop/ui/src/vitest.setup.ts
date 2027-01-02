//! vitest 全局 setup:把 jsdom 的 navigator.language 钉成 zh-CN。
//!
//! jsdom 默认 navigator.language = "en-US",而语言设置新默认「跟随系统」
//! 按 navigator.language 解析生效语言 —— 不钉的话所有 zh 断言在 CI 上全红。
//! setupFiles 先于测试模块(及其 import 链)执行,i18n.svelte.ts 等模块
//! 初始化时读到的就是钉好的值。用 spy 而非直接赋值:language 是原型 getter,
//! 不能直接写。需要改语言做检测测试的用例,自己再 spy 覆盖即可(后 spy 胜出)。

import { vi } from "vitest";

vi.spyOn(Navigator.prototype, "language", "get").mockReturnValue("zh-CN");
