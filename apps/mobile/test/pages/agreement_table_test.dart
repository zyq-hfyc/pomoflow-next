// 协议宽表自绘测试(2027-01-02 三端自适应批):
// - 服务端净化 HTML 里的 8 列级宽表 → customWidgetBuilder 接管为横向滚动
//   Table(自然列宽,不再被 fwfh 压缩列宽成一字竖排);
// - 表头 th 整行加粗 + 表体 strong 加粗、普通单元格不加粗;
// - 行单元格数不等时补空不炸;
// - 非表格内容仍走 fwfh 默认渲染。
// 详情走 AgreementApi.detailOverride 注入,全程无网络。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomoflow_mobile/pages/agreement_page.dart';
import 'package:pomoflow_mobile/services/agreement_api.dart';
import 'package:pomoflow_mobile/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _html = '''
<h1>时笺 个人信息收集清单</h1>
<p>依据相关监管要求披露如下。</p>
<table>
  <thead><tr><th>业务场景</th><th>信息项</th><th>是否敏感个人信息</th><th>保留期限</th></tr></thead>
  <tbody>
    <tr><td>注册/登录</td><td>用户名</td><td>否</td><td><strong>账号有效期内</strong></td></tr>
    <tr><td>登录</td><td>设备名称、设备标识</td><td>否</td><td>180 天</td></tr>
    <tr><td>短行</td><td>补空用</td></tr>
  </tbody>
</table>
''';

Future<void> pumpPage(WidgetTester tester) async {
  AgreementApi.detailOverride = (type) async => AgreementDetail(
    agreementType: type,
    version: 1,
    title: '时笺 个人信息收集清单',
    contentHtml: _html,
    publishedMs: 1767000000000,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: const AgreementPage(agreementType: 'collection_list'),
    ),
  );
  await tester.pump(); // fetchDetail future 完成
  await tester.pump(); // setState 重建
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AgreementApi.detailOverride = null;
  });

  testWidgets('宽表接管为横向滚动 Table:自然列宽 + 表头行数正确', (tester) async {
    await pumpPage(tester);

    // 非表格内容仍走 fwfh 默认(fwfh 富文本输出,用 findRichText 匹配)
    expect(find.textContaining('依据相关监管要求', findRichText: true), findsWidgets);

    final table = tester.widget<Table>(find.byType(Table));
    expect(table.columnWidths?.length, 4, reason: '按最多列数取 4 列');
    expect(
      table.columnWidths?.values.first,
      isA<IntrinsicColumnWidth>(),
      reason: '自然列宽,不做可用宽度压缩',
    );
    expect(table.children.length, 4, reason: '表头 + 3 行数据');

    final scroller = tester.widget<SingleChildScrollView>(
      find
          .ancestor(
            of: find.byType(Table),
            matching: find.byType(SingleChildScrollView),
          )
          .first,
    );
    expect(scroller.scrollDirection, Axis.horizontal, reason: '窄屏可横滑');
  });

  testWidgets('表头 th 整行加粗;表体 strong 加粗、普通单元格不加粗', (tester) async {
    await pumpPage(tester);
    final table = tester.widget<Table>(find.byType(Table));

    // 深度优先收集叶子 span(带 strong 的单元格是三层嵌套:
    // top → strong 包裹层(无 style)→ 叶子)
    List<TextSpan> leaves(TextSpan s) {
      final kids = s.children;
      if (kids == null || kids.isEmpty) return [s];
      return kids.whereType<TextSpan>().expand(leaves).toList();
    }

    FontWeight leafWeight(TableRow row, int col, String text) {
      final cell = row.children[col] as Padding;
      final top = (cell.child as Text).textSpan! as TextSpan;
      final leaf = leaves(top).firstWhere((l) => l.text == text);
      return leaf.style?.fontWeight ?? FontWeight.w400;
    }

    expect(
      leafWeight(table.children[0], 2, '是否敏感个人信息'),
      FontWeight.w700,
      reason: '表头加粗',
    );
    expect(
      leafWeight(table.children[1], 0, '注册/登录'),
      FontWeight.w400,
      reason: '表体普通单元格不加粗',
    );
    expect(
      leafWeight(table.children[1], 3, '账号有效期内'),
      FontWeight.w700,
      reason: '表体 strong 加粗',
    );
  });

  testWidgets('行单元格数不等:补空单元格,Table 子节点数一致不炸', (tester) async {
    await pumpPage(tester);
    final table = tester.widget<Table>(find.byType(Table));
    expect(table.children[3].children.length, 4, reason: '短行右侧补空');
  });
}
