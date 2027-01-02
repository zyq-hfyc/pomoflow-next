import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n.dart';

/// 语言设置(存储值):跟随系统 / 中文 / English。
/// 缺值/非法 = 'system'(时笺批新默认;已存 zh/en 的存量用户不受影响)。
typedef LangSetting = String; // 'system' | 'zh' | 'en'

/// 语言切换(I6 批,桌面 LanguageSetting 移动端等价;时笺批扩为三态)。
///
/// 持久化键 `pomoflow-lang`(与桌面 localStorage 同键名,两端各存各的),
/// 值域 `'system' | 'zh' | 'en'`:`system` 每次启动/切换都按当前系统语言
/// 重新解析(不缓存快照);显式选择永久生效。
/// 运行时切语言不重启 —— notifyListeners 触发依赖它的 widget rebuild。
class LanguageProvider extends ChangeNotifier {
  static const _kLang = 'pomoflow-lang';

  /// 检测系统语言:PlatformDispatcher(dart:ui)不依赖 WidgetsBinding,
  /// 构造器里就能同步调用;zh* 全变体归一为 zh,其余 en。
  static String detectSystemLang() {
    try {
      final code = PlatformDispatcher.instance.locale.languageCode;
      return code.toLowerCase().startsWith('zh') ? 'zh' : 'en';
    } catch (_) {
      return 'zh';
    }
  }

  LangSetting _setting = 'system';

  /// 当前语言设置(存储值,含 'system')。设置页高亮当前卡片用。
  LangSetting get langSetting => _setting;

  String get lang => I18n.lang;

  LanguageProvider() {
    // 同步预检:构造时先按系统语言设好 I18n.lang,消除首帧闪烁
    // (main() 里 runApp 前构造;异步 initialize 稍后用存值覆盖)。
    I18n.lang = detectSystemLang();
  }

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_kLang);
    if (saved == 'zh' || saved == 'en') {
      // 显式选择永久生效(存量用户语义不变)
      _setting = saved!;
    } else {
      // 缺值/非法(含旧版未存过)→ 跟随系统
      _setting = 'system';
    }
    _applySetting(_setting);
    notifyListeners();
  }

  /// 设置语言(设置页三卡片):校验 + 解析 + 落盘 + 通知重建。
  Future<void> setLangSetting(String v) async {
    if (v != 'system' && v != 'zh' && v != 'en') return;
    _setting = v;
    _applySetting(v);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLang, v);
  }

  /// 兼容旧调用(setLang('zh'|'en')=显式选择)。
  Future<void> setLang(String v) => setLangSetting(v);

  void _applySetting(String setting) {
    I18n.lang = setting == 'system' ? detectSystemLang() : setting;
  }
}
