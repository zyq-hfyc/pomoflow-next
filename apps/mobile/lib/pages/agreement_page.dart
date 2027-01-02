import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as dom;

import '../i18n.dart';
import '../services/agreement_api.dart';
import '../theme/tokens.dart';

/// 协议全文阅读页(合规批):首启门/登录页勾选行/关于页三处共用。
///
/// 内容来自服务端渲染的 content_html(pulldown-cmark + 净化,见
/// sync-server agreement_handlers),HtmlWidget 只排版不做脚本执行。
/// 拉取失败 → 错误态 + 重试。
class AgreementPage extends StatefulWidget {
  const AgreementPage({super.key, required this.agreementType, this.title});

  final String agreementType;

  /// AppBar 标题;缺省用清单标题(拉到详情后更新)。
  final String? title;

  @override
  State<AgreementPage> createState() => _AgreementPageState();
}

class _AgreementPageState extends State<AgreementPage> {
  AgreementDetail? _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await AgreementApi.fetchDetail(widget.agreementType);
      if (!mounted) return;
      setState(() {
        _detail = d;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 标题按 app 语言选取(单版本双渲染;en 缺失回退中文,见 renditionIn)
    final title =
        _detail?.renditionIn(I18n.lang).title ??
        widget.title ??
        AgreementApi.localTitle(widget.agreementType);
    return Scaffold(
      backgroundColor: theme.pfBg,
      appBar: AppBar(
        backgroundColor: theme.pfBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        leading: Padding(
          padding: const EdgeInsets.only(left: 14),
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: theme.pfSurface,
                shape: BoxShape.circle,
                border: Border.all(color: theme.pfLine),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.arrow_back_ios_new,
                size: 16,
                color: theme.pfMuted,
              ),
            ),
          ),
        ),
      ),
      body: _buildBody(theme),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: theme.pfMuted),
              ),
              const SizedBox(height: 14),
              TextButton(onPressed: _load, child: Text(I18n.t('agree.retry'))),
            ],
          ),
        ),
      );
    }
    final d = _detail!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
      children: [
        Text(
          I18n.t('agree.versionLine').replaceFirst('%s', 'v${d.version}'),
          style: TextStyle(fontSize: 12, color: theme.pfMuted),
        ),
        const SizedBox(height: 10),
        // 服务端净化后的 HTML(见文件头);语言按 app locale 选取(单版本
        // 双渲染,en 缺失回退中文);selectable 便于复制条款。表格走自绘
        // 宽表组件(见 [_tableScroller]),其余元素仍走 fwfh 默认渲染。
        HtmlWidget(
          d.renditionIn(I18n.lang).html,
          textStyle: const TextStyle(fontSize: 14, height: 1.65),
          customWidgetBuilder: _tableScroller,
        ),
      ],
    );
  }

  /// 协议宽表(合规清单 5-8 列)自绘接管:fwfh 默认把列宽压缩进可用宽度,
  /// 手机上 8 列每列 ~40px 挤成一字竖排(2027-01-02 三端自适应批)。
  /// 改为自然列宽 + 横向滚动(微信/支付宝隐私页同款交互);非表格元素
  /// 返回 null 交回 fwfh。
  Widget? _tableScroller(dom.Element element) {
    if (element.localName != 'table') return null;
    return _AgreementTable(table: element);
  }
}

/// 服务端净化 HTML 里的单张表格:逐行提取单元格(含 strong/b 粗体),
/// Flutter [Table] + [IntrinsicColumnWidth] 自然列宽,外层横向滚动。
/// 行单元格数不等时右侧补空(Table 要求各行子节点数一致)。
class _AgreementTable extends StatelessWidget {
  const _AgreementTable({required this.table});

  final dom.Element table;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = <dom.Element>[];
    _collectRows(table, rows);
    if (rows.isEmpty) return const SizedBox.shrink();

    final cellRows = [for (final tr in rows) _cells(tr)];
    final colCount = cellRows.fold(0, (n, cells) => math.max(n, cells.length));
    final headerFlags = [for (final tr in rows) _isHeader(tr)];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        border: TableBorder.all(color: theme.pfLine),
        defaultVerticalAlignment: TableCellVerticalAlignment.top,
        columnWidths: {
          for (var c = 0; c < colCount; c++) c: const IntrinsicColumnWidth(),
        },
        children: [
          for (var r = 0; r < cellRows.length; r++)
            TableRow(
              decoration: headerFlags[r]
                  ? BoxDecoration(color: theme.pfSurface)
                  : null,
              children: [
                for (var c = 0; c < colCount; c++)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    child: c < cellRows[r].length
                        ? Text.rich(
                            _cellSpan(cellRows[r][c], bold: headerFlags[r]),
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// 深度优先收集 tr;thead/tbody 等容器递归深入,td/th 内嵌套表格不深入
  /// (避免内表行混入)。
  void _collectRows(dom.Element el, List<dom.Element> out) {
    for (final child in el.children) {
      final name = child.localName;
      if (name == 'tr') {
        out.add(child);
      } else if (name == 'td' || name == 'th') {
        continue;
      } else {
        _collectRows(child, out);
      }
    }
  }

  List<dom.Element> _cells(dom.Element tr) => [
    for (final c in tr.children)
      if (c.localName == 'td' || c.localName == 'th') c,
  ];

  bool _isHeader(dom.Element tr) => tr.children.any((c) {
    return c.localName == 'th';
  });

  /// 单元格 → 富文本:递归拼接文本节点,strong/b 加粗。协议表格内容为
  /// 纯文本 + 加粗(底稿禁图片/外链,净化后无其它标签,见服务端
  /// render_markdown);字号取 12.5 与桌面/网页端表格观感对齐。
  InlineSpan _cellSpan(dom.Element cell, {required bool bold}) {
    const normal = TextStyle(fontSize: 12.5, height: 1.5);
    final emphasized = normal.copyWith(fontWeight: FontWeight.w700);
    InlineSpan walk(List<dom.Node> nodes, bool isBold) => TextSpan(
      children: [
        for (final n in nodes)
          if (n is dom.Text)
            TextSpan(text: n.data, style: isBold ? emphasized : normal)
          else if (n is dom.Element)
            walk(
              n.nodes,
              isBold || n.localName == 'strong' || n.localName == 'b',
            ),
      ],
    );
    return walk(cell.nodes, bold);
  }
}
