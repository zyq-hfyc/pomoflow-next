// 首启隐私门测试(合规批):ConsentStore 版本状态机 + PrivacyGatePage
// 渲染与同意闭环。「不同意并退出」按钮只验证存在不点击(SystemNavigator.pop
// 走 platform channel,测试环境无宿主)。清单拉取走 AgreementApi 注入钩子。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomoflow_mobile/pages/privacy_gate_page.dart';
import 'package:pomoflow_mobile/services/agreement_api.dart';
import 'package:pomoflow_mobile/services/consent_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

AgreementSummary item(String type, int version) => AgreementSummary(
  agreementType: type,
  version: version,
  title: '协议 $type',
  publishedMs: 1767000000000,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AgreementApi.listOverride = null;
    AgreementApi.detailOverride = null;
  });

  group('ConsentStore 版本状态机', () {
    test('首启无记录 = 未同意;record 后通过', () async {
      expect(await ConsentStore.isPrivacyAccepted(), isFalse);
      await ConsentStore.record([
        item('service_agreement', 1),
        item('privacy_policy', 1),
      ]);
      expect(await ConsentStore.isPrivacyAccepted(), isTrue);
    });

    test('带清单比对:服务端发新版后本地版本偏旧 → false(重同意)', () async {
      await ConsentStore.record([item('privacy_policy', 1)]);
      final list = [item('privacy_policy', 2)];
      expect(await ConsentStore.isPrivacyAccepted(list), isFalse);
      await ConsentStore.record(list);
      expect(await ConsentStore.isPrivacyAccepted(list), isTrue);
    });

    test('清单里未发布的 gate type 不阻塞(宽松)', () async {
      await ConsentStore.record([item('service_agreement', 1)]);
      // privacy_policy 服务端未发布 → 只看 service_agreement
      final list = [item('service_agreement', 1)];
      expect(await ConsentStore.isPrivacyAccepted(list), isTrue);
    });

    test('readAll 只取 consent. 前缀且忽略非法值', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('consent.privacy_policy', 3);
      await prefs.setString('other.key', 'x');
      final all = await ConsentStore.readAll();
      expect(all, {'privacy_policy': 3});
    });
  });

  group('PrivacyGatePage', () {
    testWidgets('渲染协议清单 + 同意后回调并落本地记录', (tester) async {
      AgreementApi.listOverride = () async => [
        item('service_agreement', 1),
        item('privacy_policy', 1),
      ];
      var accepted = false;
      await tester.pumpWidget(
        MaterialApp(home: PrivacyGatePage(onAccepted: () => accepted = true)),
      );
      await tester.pump(); // fetchList future 完成
      await tester.pump(); // setState 重建
      expect(find.text('隐私保护指引'), findsOneWidget);
      expect(find.text('协议 service_agreement'), findsOneWidget);
      expect(find.text('协议 privacy_policy'), findsOneWidget);
      expect(find.text('同意并进入'), findsOneWidget);
      expect(find.text('不同意并退出'), findsOneWidget);

      await tester.tap(find.text('同意并进入'));
      await tester.pumpAndSettle();
      expect(accepted, isTrue);
      // 本地版本已落,下次启动 isPrivacyAccepted 直接放行
      expect(await ConsentStore.isPrivacyAccepted(), isTrue);
    });

    testWidgets('清单为空不崩溃,同意按钮禁用(fail-open 由宿主处理)', (tester) async {
      AgreementApi.listOverride = () async => [];
      await tester.pumpWidget(
        MaterialApp(home: PrivacyGatePage(onAccepted: () {})),
      );
      await tester.pump();
      await tester.pump();
      final btn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '同意并进入'),
      );
      expect(btn.onPressed, isNull);
    });
  });

  group('单版本双渲染的语言选取(协议英文版批)', () {
    test('summary.titleIn:en 且英文非空 → 英文;否则回退中文', () {
      final withEn = AgreementSummary(
        agreementType: 'privacy_policy',
        version: 1,
        title: '隐私政策',
        titleEn: 'Privacy Policy',
      );
      expect(withEn.titleIn('en'), 'Privacy Policy');
      expect(withEn.titleIn('zh'), '隐私政策');
      // 旧 server(缺 title_en 字段 → 空串)/ 纯中文历史版本 → 回退中文
      expect(item('privacy_policy', 1).titleIn('en'), '协议 privacy_policy');
      expect(
        AgreementSummary(
          agreementType: 'privacy_policy',
          version: 1,
          title: '隐私政策',
          titleEn: '',
        ).titleIn('en'),
        '隐私政策',
      );
    });

    test('detail.renditionIn:标题与正文独立回退,en 缺失逐项退中文', () {
      AgreementDetail detailWithEn() => AgreementDetail(
        agreementType: 'privacy_policy',
        version: 1,
        title: '隐私政策',
        contentHtml: '<h1>隐私政策</h1>',
        titleEn: 'Privacy Policy',
        contentHtmlEn: '<h1>Privacy Policy</h1>',
      );
      expect(detailWithEn().renditionIn('en'), (
        title: 'Privacy Policy',
        html: '<h1>Privacy Policy</h1>',
      ));
      expect(detailWithEn().renditionIn('zh'), (
        title: '隐私政策',
        html: '<h1>隐私政策</h1>',
      ));
      // 英文标题有但英文正文缺失 → 标题英文、正文中文(独立降级)
      final halfEn = AgreementDetail(
        agreementType: 'privacy_policy',
        version: 1,
        title: '隐私政策',
        contentHtml: '<h1>隐私政策</h1>',
        titleEn: 'Privacy Policy',
      );
      expect(halfEn.renditionIn('en'), (
        title: 'Privacy Policy',
        html: '<h1>隐私政策</h1>',
      ));
      // 双双缺失(旧 server)→ 全量中文
      expect(
        AgreementDetail(
          agreementType: 'privacy_policy',
          version: 1,
          title: '隐私政策',
          contentHtml: '<h1>隐私政策</h1>',
        ).renditionIn('en'),
        (title: '隐私政策', html: '<h1>隐私政策</h1>'),
      );
    });

    test('fromJson:en 字段缺失(旧 server 响应)不炸,按空串处理', () {
      final s = AgreementSummary.fromJson({
        'agreement_type': 'privacy_policy',
        'version': 1,
        'title': '隐私政策',
        'published_ms': 1767000000000,
      });
      expect(s.titleEn, '');
      final d = AgreementDetail.fromJson({
        'agreement_type': 'privacy_policy',
        'version': 1,
        'title': '隐私政策',
        'content_html': '<h1>隐私政策</h1>',
      });
      expect(d.titleEn, '');
      expect(d.contentHtmlEn, '');
      // 带全量 en 字段时正常解析
      final full = AgreementDetail.fromJson({
        'agreement_type': 'privacy_policy',
        'version': 1,
        'title': '隐私政策',
        'content_html': '<h1>隐私政策</h1>',
        'title_en': 'Privacy Policy',
        'content_html_en': '<h1>Privacy Policy</h1>',
      });
      expect(full.renditionIn('en').title, 'Privacy Policy');
    });
  });
}
