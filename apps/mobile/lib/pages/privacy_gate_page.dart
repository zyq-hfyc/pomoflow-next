import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n.dart';
import '../services/agreement_api.dart';
import '../services/consent_store.dart';
import '../theme/tokens.dart';
import 'agreement_page.dart';

/// 首启隐私同意门(合规批,审核红线):
/// - Logo + 隐私概要 + 协议全文链接(点开 [AgreementPage] 阅读);
/// - 「同意并进入」/「不同意并退出」双选项(商店审核要求,不可只给
///   「我知道了」);拒绝走 SystemNavigator.pop 退出应用;
/// - 同意 → ConsentStore 记录全部已发布版本 → [onAccepted] 回调放行。
///
/// fail-open 在 [_RootState] bootstrap:清单拉取失败/为空时本次启动
/// 不进本页(下次启动重试),这里不重复处理网络空态。
class PrivacyGatePage extends StatefulWidget {
  const PrivacyGatePage({super.key, required this.onAccepted});

  /// 同意完成(本地已记录)。宿主负责切换到主界面。
  final VoidCallback onAccepted;

  @override
  State<PrivacyGatePage> createState() => _PrivacyGatePageState();
}

class _PrivacyGatePageState extends State<PrivacyGatePage> {
  List<AgreementSummary> _list = const [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await AgreementApi.fetchList();
      if (!mounted) return;
      setState(() {
        _list = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      // 理论上 _Root fail-open 后不该进到这;仍给重试入口兜底。
      setState(() => _loading = false);
    }
  }

  Future<void> _accept() async {
    if (_busy || _list.isEmpty) return;
    setState(() => _busy = true);
    await ConsentStore.record(_list);
    widget.onAccepted();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.pfBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                        cacheWidth: 128,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    I18n.t('gate.title'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    I18n.t('gate.desc'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: theme.pfMuted,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    decoration: BoxDecoration(
                      color: theme.pfSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: theme.pfLine),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _loading
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            child: const Center(
                              child: SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          )
                        : Column(
                            children: [
                              for (var i = 0; i < _list.length; i++) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    indent: 15,
                                    endIndent: 15,
                                    color: theme.pfLine,
                                  ),
                                _AgreementRow(
                                  item: _list[i],
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => AgreementPage(
                                        agreementType: _list[i].agreementType,
                                        title: _list[i].titleIn(I18n.lang),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.pfBrand,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _loading || _busy || _list.isEmpty
                        ? null
                        : _accept,
                    child: Text(
                      I18n.t('gate.agreeAndEnter'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => SystemNavigator.pop(),
                    child: Text(
                      I18n.t('gate.disagreeAndExit'),
                      style: TextStyle(fontSize: 13, color: theme.pfMuted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AgreementRow extends StatelessWidget {
  const _AgreementRow({required this.item, required this.onTap});

  final AgreementSummary item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(
                item.title.isNotEmpty
                    ? item.titleIn(I18n.lang)
                    : AgreementApi.localTitle(item.agreementType),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: theme.pfBrand700,
                ),
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: theme.pfMuted),
          ],
        ),
      ),
    );
  }
}
