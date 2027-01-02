import 'package:shared_preferences/shared_preferences.dart';

import 'agreement_api.dart';

/// 隐私协议同意状态(首启门 + 登录页勾选共用)。
///
/// 与桌面端 `agreements.consented` localStorage 同语义:按协议 type 记录
/// 已同意的版本号;清单里任一版本高于本地记录 → 视为未同意(新版发布
/// 要求重新同意)。SharedPreferences 明文存储 —— 存的是「同意了哪个版本」
/// 的事实标记,不含敏感数据。
///
/// fail-open 语义不在本类:清单拉取失败/为空时由调用方(main/登录页)
/// 决定跳过门禁,本类只忠实读写本地记录。
class ConsentStore {
  const ConsentStore._();

  /// 首启隐私门判定用的两份主协议(与后端 5 类 slug 对齐;门只卡这两份,
  /// 其余三类在同意时一并记录)。
  static const gateTypes = ['service_agreement', 'privacy_policy'];

  static const _prefix = 'consent.';

  /// 读取全部已同意记录:{type: version}。
  static Future<Map<String, int>> readAll() async {
    final prefs = await SharedPreferences.getInstance();
    final out = <String, int>{};
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(_prefix)) continue;
      final v = prefs.getInt(key);
      if (v != null) out[key.substring(_prefix.length)] = v;
    }
    return out;
  }

  /// 是否已同意「主协议」且版本不落后(首启门/登录页勾选判定)。
  ///
  /// 带 [list](登录页):清单里已发布的 type 逐项比对,任一无记录或
  /// 版本偏旧 → false;清单未发布的 type 不卡(fail-open)。
  /// 不带(首启门 bootstrap,清单未知):两份主协议本地记录齐全即放行
  /// ——「服务端发新版要求重同意」由登录页清单比对负责,已进 App 的
  /// 老用户不强弹(与桌面端「版本重置只作用于登录页」同语义)。
  static Future<bool> isPrivacyAccepted([List<AgreementSummary>? list]) async {
    final consented = await readAll();
    final published = {
      for (final a in list ?? const <AgreementSummary>[])
        a.agreementType: a.version,
    };
    for (final type in gateTypes) {
      final publishedVersion = published[type];
      if (list != null && publishedVersion == null) continue; // 未发布 → 不卡
      final local = consented[type];
      if (local == null) return false; // 从未同意过(首启)
      if (publishedVersion != null && local < publishedVersion) {
        return false; // 版本偏旧
      }
    }
    return true;
  }

  /// 记录一批同意(整批 spread 合并写入,不覆盖清单之外的旧记录)。
  static Future<void> record(List<AgreementSummary> list) async {
    final prefs = await SharedPreferences.getInstance();
    for (final a in list) {
      await prefs.setInt('$_prefix${a.agreementType}', a.version);
    }
  }
}
