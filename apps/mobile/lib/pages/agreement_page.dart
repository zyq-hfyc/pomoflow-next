import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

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
        // 双渲染,en 缺失回退中文);selectable 便于复制条款。
        HtmlWidget(
          d.renditionIn(I18n.lang).html,
          textStyle: const TextStyle(fontSize: 14, height: 1.65),
        ),
      ],
    );
  }
}
