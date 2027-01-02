// 登录页协议勾选测试(合规批,微信式交互):
// - 清单为空 → 勾选行不渲染,登录按钮直通(不弹拦截框);
// - 清单非空 → 勾选行渲染,未勾点登录弹拦截对话框,
//   「同意并继续」关闭对话框 + 自动勾选 + 继续原提交(空表单被校验拦下,
//   证明回调链真的走到了登录逻辑,全程无网络)。
// 清单拉取走 AgreementApi 注入钩子;SharedPreferences mock 承接 ConsentStore。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pomoflow_mobile/pages/login_page.dart';
import 'package:pomoflow_mobile/providers/auth_provider.dart';
import 'package:pomoflow_mobile/services/agreement_api.dart';
import 'package:pomoflow_mobile/services/consent_store.dart';
import 'package:pomoflow_mobile/theme/app_theme.dart';
import 'package:pomoflow_mobile/widgets/pf_controls.dart';
import 'package:shared_preferences/shared_preferences.dart';

AgreementSummary item(String type, int version) => AgreementSummary(
  agreementType: type,
  version: version,
  title: '协议 $type',
  publishedMs: 1767000000000,
);

Future<void> pumpLogin(WidgetTester tester) async {
  await tester.pumpWidget(
    // 裸 AuthProvider(不 ..initialize,避开 consent 短路与 profile 网络请求)
    ChangeNotifierProvider<AuthProvider>(
      create: (_) => AuthProvider(),
      child: MaterialApp(theme: buildAppTheme(), home: const LoginPage()),
    ),
  );
  await tester.pump(); // initState fetchList future 完成
  await tester.pump(); // setState 重建
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AgreementApi.listOverride = null;
    AgreementApi.detailOverride = null;
  });

  testWidgets('清单为空(fail-open):勾选行不渲染,登录直通到表单校验', (tester) async {
    AgreementApi.listOverride = () async => [];
    await pumpLogin(tester);
    expect(find.text('已阅读并同意'), findsNothing);

    await tester.tap(find.widgetWithText(PfPrimaryButton, '登录'));
    await tester.pumpAndSettle();
    // 没弹拦截框,直接走 _doLogin → 空表单被校验拦下
    expect(find.text('请填写完整'), findsOneWidget);
    expect(find.text('服务协议及隐私保护'), findsNothing);
  });

  testWidgets('清单非空:勾选行渲染;未勾点登录弹拦截框;同意并继续自动勾选', (tester) async {
    AgreementApi.listOverride = () async => [
      item('service_agreement', 1),
      item('privacy_policy', 1),
    ];
    await pumpLogin(tester);
    expect(find.text('已阅读并同意'), findsOneWidget);
    expect(find.text('《协议 privacy_policy》'), findsOneWidget);

    // 未勾选直接点登录 → 拦截对话框(不可点空白关闭)
    await tester.tap(find.widgetWithText(PfPrimaryButton, '登录'));
    await tester.pumpAndSettle();
    expect(find.text('服务协议及隐私保护'), findsOneWidget);
    expect(find.text('不同意'), findsOneWidget);
    expect(find.text('同意并继续'), findsOneWidget);

    // 同意并继续 → 关框 + checkbox 自动勾上 + 原提交继续(空表单校验报错)
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();
    expect(find.text('服务协议及隐私保护'), findsNothing);
    final checkbox = tester.widget<Checkbox>(find.byType(Checkbox));
    expect(checkbox.value, isTrue);
    expect(find.text('请填写完整'), findsOneWidget);
    // 本地版本已记录(下次进登录页免勾)
    expect(await ConsentStore.isPrivacyAccepted(), isTrue);
  });

  testWidgets('本地已记录当前版本:进登录页自动勾上(免重复勾)', (tester) async {
    AgreementApi.listOverride = () async => [item('privacy_policy', 1)];
    await ConsentStore.record([item('privacy_policy', 1)]);
    await pumpLogin(tester);
    final checkbox = tester.widget<Checkbox>(find.byType(Checkbox));
    expect(checkbox.value, isTrue);
  });
}
