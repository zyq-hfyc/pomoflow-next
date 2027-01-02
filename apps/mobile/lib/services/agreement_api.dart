import 'package:flutter/foundation.dart' show visibleForTesting;

import '../i18n.dart';
import 'api_client.dart';

/// 公开协议(summary / detail)。
class AgreementSummary {
  const AgreementSummary({
    required this.agreementType,
    required this.version,
    required this.title,
    this.titleEn = '',
    this.publishedMs,
  });

  factory AgreementSummary.fromJson(Map<String, dynamic> json) =>
      AgreementSummary(
        agreementType: json['agreement_type'] as String,
        version: json['version'] as int,
        title: json['title'] as String? ?? '',
        titleEn: json['title_en'] as String? ?? '',
        publishedMs: json['published_ms'] as int?,
      );

  final String agreementType;
  final int version;
  final String title;
  /// 英文标题(单版本双渲染;旧 server 无此字段 → 空串,回退 [title])
  final String titleEn;
  final int? publishedMs;

  /// 按 app 语言选标题(en 且英文非空用英文,否则回退中文)。
  String titleIn(String lang) =>
      lang == 'en' && titleEn.isNotEmpty ? titleEn : title;
}

/// 协议全文(content_html 由服务端 pulldown-cmark 渲染并净化 —— 原始
/// HTML 事件流转义为可见文本,HtmlWidget 注入安全)。
class AgreementDetail {
  const AgreementDetail({
    required this.agreementType,
    required this.version,
    required this.title,
    required this.contentHtml,
    this.titleEn = '',
    this.contentHtmlEn = '',
    this.publishedMs,
  });

  factory AgreementDetail.fromJson(Map<String, dynamic> json) =>
      AgreementDetail(
        agreementType: json['agreement_type'] as String,
        version: json['version'] as int,
        title: json['title'] as String? ?? '',
        contentHtml: json['content_html'] as String? ?? '',
        titleEn: json['title_en'] as String? ?? '',
        contentHtmlEn: json['content_html_en'] as String? ?? '',
        publishedMs: json['published_ms'] as int?,
      );

  final String agreementType;
  final int version;
  final String title;
  final String contentHtml;
  /// 英文版(单版本双渲染;旧 server 无此字段 → 空串,回退中文渲染)
  final String titleEn;
  final String contentHtmlEn;
  final int? publishedMs;

  /// 按 app 语言选标题/正文(独立回退:英文某项缺失只降级该项)。
  ({String title, String html}) renditionIn(String lang) => (
    title: lang == 'en' && titleEn.isNotEmpty ? titleEn : title,
    html: lang == 'en' && contentHtmlEn.isNotEmpty ? contentHtmlEn : contentHtml,
  );
}

/// 协议公开拉取(无鉴权端点 /api/public/agreements*)。
///
/// 测试注入:[listOverride]/[detailOverride] 置非 null 时短路网络
/// (widget test 里不能发真实 HTTP)。生产恒 null。
class AgreementApi {
  const AgreementApi._();

  @visibleForTesting
  static Future<List<AgreementSummary>> Function()? listOverride;

  @visibleForTesting
  static Future<AgreementDetail> Function(String type)? detailOverride;

  /// 当前已发布协议清单(每 type 一条)。服务器未配置/网络失败 → 抛
  /// ApiException,由调用方 fail-open。
  static Future<List<AgreementSummary>> fetchList() async {
    final override = listOverride;
    if (override != null) return override();
    final body = await ApiClient.instance.getUnauth('/api/public/agreements');
    final items = (body['items'] as List?) ?? const [];
    return items
        .map((e) => AgreementSummary.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  /// 单份协议全文。未知 type 400 / 未发布 404 → ApiException。
  static Future<AgreementDetail> fetchDetail(String agreementType) async {
    final override = detailOverride;
    if (override != null) return override(agreementType);
    final body = await ApiClient.instance.getUnauth(
      '/api/public/agreements/$agreementType',
    );
    return AgreementDetail.fromJson(body);
  }

  /// 同意留痕上报(登录态;幂等,失败由调用方吞掉 —— 尽力补报语义)。
  static Future<void> reportConsent(
    List<({String agreementType, int version})> items,
  ) async {
    if (items.isEmpty) return;
    await ApiClient.instance.post('/v1/auth/agreements/consent', {
      'items': [
        for (final it in items)
          {'agreement_type': it.agreementType, 'version': it.version},
      ],
    });
  }

  /// 5 类 slug → 本地化标题(离线/清单外的兜底展示名)。
  static String localTitle(String agreementType) => switch (agreementType) {
    'service_agreement' => I18n.t('agree.typeService'),
    'privacy_policy' => I18n.t('agree.typePrivacy'),
    'collection_list' => I18n.t('agree.typeCollection'),
    'sdk_shared_list' => I18n.t('agree.typeSdk'),
    'permissions_guide' => I18n.t('agree.typePermissions'),
    _ => agreementType,
  };
}
