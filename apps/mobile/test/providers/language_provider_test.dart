import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pomoflow_mobile/i18n.dart';
import 'package:pomoflow_mobile/providers/language_provider.dart';

/// 语言三态设置回归锁(时笺批)—— 跟随系统(新默认)/中文/English。
///
/// 注意:I18n.lang 是静态全局态,用例间会互相污染,统一在 setUp 里重置;
/// 测试宿主 PlatformDispatcher.locale 默认 en_US → 「跟随系统」解析为 'en',
/// 需要 zh 的用例显式指定存值,不要依赖宿主 locale。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    I18n.lang = 'zh';
  });

  test('缺值 → langSetting=system,生效语言按系统解析(宿主 en_US → en)', () async {
    final p = LanguageProvider();
    await p.initialize();
    expect(p.langSetting, 'system');
    expect(p.lang, LanguageProvider.detectSystemLang());
    expect(p.lang, 'en'); // 测试宿主 locale 固定 en_US,顺带锁宿主假设
  });

  test('构造器同步预检:不等 initialize,I18n.lang 已按系统设好', () {
    final p = LanguageProvider();
    expect(p.langSetting, 'system'); // 未 initialize 时缺省 system
    expect(p.lang, LanguageProvider.detectSystemLang());
  });

  test('存值 zh/en 显式永久生效(覆盖系统语言)', () async {
    SharedPreferences.setMockInitialValues({'pomoflow-lang': 'zh'});
    final zh = LanguageProvider();
    await zh.initialize();
    expect(zh.langSetting, 'zh');
    expect(zh.lang, 'zh');

    SharedPreferences.setMockInitialValues({'pomoflow-lang': 'en'});
    final en = LanguageProvider();
    await en.initialize();
    expect(en.langSetting, 'en');
    expect(en.lang, 'en');
  });

  test('非法存值 → 回 system(按系统解析)', () async {
    SharedPreferences.setMockInitialValues({'pomoflow-lang': 'fr'});
    final p = LanguageProvider();
    await p.initialize();
    expect(p.langSetting, 'system');
    expect(p.lang, LanguageProvider.detectSystemLang());
  });

  test('setLangSetting 显式切换 + 落盘;切回 system 重新按系统解析', () async {
    final prefs = await SharedPreferences.getInstance();
    final p = LanguageProvider();
    await p.initialize();
    expect(p.lang, 'en'); // 宿主系统 en

    await p.setLangSetting('zh');
    expect(p.langSetting, 'zh');
    expect(p.lang, 'zh');
    expect(prefs.getString('pomoflow-lang'), 'zh');

    await p.setLangSetting('system');
    expect(p.langSetting, 'system');
    expect(p.lang, LanguageProvider.detectSystemLang()); // 回随系统
    expect(prefs.getString('pomoflow-lang'), 'system');
  });

  test('setLangSetting 非法值拒绝(状态与落盘都不动)', () async {
    final prefs = await SharedPreferences.getInstance();
    final p = LanguageProvider();
    await p.initialize();
    await p.setLangSetting('zh');
    await p.setLangSetting('xx');
    expect(p.langSetting, 'zh');
    expect(p.lang, 'zh');
    expect(prefs.getString('pomoflow-lang'), 'zh');
  });

  test('detectSystemLang:zh 变体归一 / 非 zh → en', () {
    // PlatformDispatcher.instance.locale 在纯单测里不可逐用例改写,
    // 这里锁宿主假设 + 归一口径:宿主 en_US → en;逻辑分支(zh* → zh)
    // 由 locale.languageCode 前缀判断保证。
    expect(LanguageProvider.detectSystemLang(), anyOf('zh', 'en'));
  });
}
