import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../providers/auth_provider.dart';
import '../providers/conflict_provider.dart';
import '../providers/task_provider.dart';
import '../providers/theme_provider.dart';
import '../services/api_client.dart';
import '../services/agreement_api.dart';
import '../services/background_sync.dart';
import '../services/stats_agg.dart';
import '../services/sync_client.dart';
import '../theme/tokens.dart';
import '../widgets/update_card.dart';
import '../widgets/pf_sheet.dart';
import 'account_page.dart';
import 'account_qr_page.dart';
import 'agreement_page.dart';
import 'conflict_log_page.dart';
import 'help_page.dart';
import 'settings_page.dart';
import 'stats_page.dart' show exportStatsSummary;
import '../i18n.dart';

/// 我的屏(菜单分层批 2026-09-06):一级只留 6 元素 —— 账户大卡(含
/// 内嵌 QR 图标,一跳进「我的二维码」AccountQrPage)/ 同步状态卡 /
/// 主菜单(账号与安全 · 数据管理 · 设置 · 推荐 PomoFlow · 帮助与反馈
/// · 关于)/ 退出登录;顶栏右侧 📷 扫描桌面端二维码(占位)+ 🌙
/// 切换主题。
/// 专注概览「今日专注 x 分钟 / 累计 y 番茄」卡已移除(不属于「我的」语义);
/// 低频维护项收二级页(数据管理 / 关于);AI 占位卡删除;账号注销
/// 埋进 AccountPage 二级;QR 入口迁到账户大卡(2026-09-06 反馈深度修正)。
class MePage extends StatefulWidget {
  const MePage({super.key});

  @override
  State<MePage> createState() => _MePageState();
}

class _MePageState extends State<MePage> {
  bool _syncing = false;
  String _syncLabel = I18n.t('me.tapSyncNow');
  bool _autoSync = false;
  String? _avatarDataUrl;

  @override
  void initState() {
    super.initState();
    _loadAvatar();
    _loadAutoSync();
  }

  Future<void> _loadAutoSync() async {
    final on = await SyncScheduler.isEnabled();
    if (mounted) setState(() => _autoSync = on);
  }

  Future<void> _toggleAutoSync(bool value) async {
    setState(() => _autoSync = value);
    await SyncScheduler.setEnabled(value);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          value ? I18n.t('me.autoSyncOn') : I18n.t('me.autoSyncOff'),
        ),
      ),
    );
  }

  /// 拉当前头像(GET /v1/auth/avatar,与 account_page 同一端点);
  /// 404 / 离线静默降级首字母。资料头圆环真机验证 #1 修复项。
  Future<void> _loadAvatar() async {
    try {
      final av = await ApiClient.instance.get('/v1/auth/avatar');
      final b64 = av['avatar_base64'] as String?;
      if (!mounted) return;
      setState(() {
        _avatarDataUrl = b64 == null
            ? null
            : 'data:${(av['mime'] as String?) ?? 'image/png'};base64,$b64';
      });
    } on ApiException {
      // 未设置头像 / 离线 → 首字母占位
    }
  }

  /// 立即同步(P3d-B-Phase-2 真实接入 SyncClient.runOnce):
  /// pull → push,带错误处理。
  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _syncLabel = I18n.t('me.syncing');
    });
    try {
      final msg = await SyncClient.instance.runOnce();
      // pull 落库后刷新 provider 内存 —— 否则同步下来的任务/会话要重启
      // 才进统计页与今日番茄(审查发现的根因修复)。
      if (!mounted) return;
      await context.read<TaskProvider>().reloadFromDb();
      if (!mounted) return;
      // 冲突可视化:runOnce 内可能落 conflict_log 新行 → 重新拉一次。
      // ConflictProvider 可能为 null(demo 模式或尚未注入),用 try/catch 兜底。
      try {
        await context.read<ConflictProvider>().refresh();
      } on ProviderNotFoundException {
        // 无 DB(demo 模式)时跳过;不影响主同步流程。
      }
      setState(() {
        _syncLabel = msg;
        _syncing = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _syncLabel = I18n.t('me.syncFailWith').replaceFirst('%s', e.message);
        _syncing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncLabel = I18n.t('me.syncFailWith').replaceFirst('%s', '$e');
        _syncing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthProvider>();
    final tasks = context.watch<TaskProvider>();

    return Container(
      color: theme.pfBg,
      child: CustomScrollView(
        slivers: [
          _meAppBar(theme),
          // 菜单分层批(2026-09-06):一级 6 元素;分组小标题已移除,
          // 分组仅靠卡片间距表达。
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          SliverToBoxAdapter(
            child: _ProfileHead(
              auth: auth,
              avatarDataUrl: _avatarDataUrl,
              totalPomos: tasks.sessions.where((s) => s.isCompleted).length,
              onTap: _openAccount,
              // 2026-09-06 反馈:QR 入口从二级页迁到一级账户大卡内嵌,
              // 一跳即达,不再需要先进 AccountPage 再找图标。
              onQrTap: _openMyQr,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          // 「今日专注 / 累计番茄」专注概览卡移除(用户 2026-09-06 反馈:
          // 「我的」页不需要工作数据展示,专注概览属于任务页统计段语义);
          // 累计番茄数仍可见于账户大卡等级 chip。
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          SliverToBoxAdapter(
            child: _SyncRow(
              label: _syncLabel,
              syncing: _syncing,
              onTap: _syncNow,
              autoSync: _autoSync,
              onAutoSyncChanged: _toggleAutoSync,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          // P2 冲突可视化:同步健康状态角标卡,有冲突才出现(一级直给)。
          SliverToBoxAdapter(child: _ConflictRow(onHint: _hint)),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          SliverToBoxAdapter(child: const _MainMenuCard()),
          SliverToBoxAdapter(child: _LogoutButton(onHint: _hint)),
          const SliverToBoxAdapter(child: SizedBox(height: 100)),
        ],
      ),
    );
  }

  /// 账户大卡 → 二级「账号与安全」(AccountPage 五模块);
  /// 返回时刷新头像(账号页里可能刚换过头像)。
  Future<void> _openAccount() async {
    await _pushSlide(context, const AccountPage());
    await _loadAvatar();
  }

  /// 账户大卡内嵌 QR 图标 → 「我的二维码」(AccountQrPage);
  /// 与大卡本身 _openAccount 是两个独立入口,GestureDetector.opaque
  /// 已分离手势互不触发。
  Future<void> _openMyQr() async {
    await _pushSlide(context, const AccountQrPage());
  }

  PfSliverAppBar _meAppBar(ThemeData theme) {
    // 顶栏右侧:📷 扫描桌面端二维码(占位,后续接 mobile_scanner)
    // + 🌙 切换主题。两 PillButton 同行(PillButton 默认 38 圆+line
    // 边,贴在一起无重叠无撞线)。
    return PfSliverAppBar(
      title: I18n.t('nav.me'),
      subtitle: I18n.t('me.accountSyncSection'),
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PillButton(
            tooltip: I18n.t('me.scanDesktop'),
            // 间距批(2026-09-06 用户反问「扫一扫图标换成手机 QQ 样」):
            // Material 自带 qr_code_scanner 形态差异大,改用 CustomPainter
            // 画线描风(4 圆角取景括号 + 中间水平扫描线),更接近
            // QQ/微信扫一扫;不引入新资源依赖。若要 100% 一致再换 SVG。
            child: CustomPaint(
              size: const Size(20, 20),
              painter: _ScanIconPainter(color: theme.pfMuted),
            ),
            onTap: () => _hint(I18n.t('me.scanDesktopPending')),
          ),
          const SizedBox(width: 8),
          PillButton(
            tooltip: I18n.t('me.toggleTheme'),
            child: Icon(
              Icons.dark_mode_outlined,
              size: 18,
              color: theme.pfMuted,
            ),
            onTap: () => context.read<ThemeProvider>().toggle(),
          ),
        ],
      ),
    );
  }

  void _hint(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// 账户大卡(终稿 P6:≥100px 高,头像 + 用户名 + 等级 chip + 邮箱;
/// 菜单分层批:整卡可点 → 二级「账号与安全」;尾部 QR 图标单独点按 →
/// 「我的二维码」一跳即达 —— 不用先进二级再找入口)。
/// brand → brand-600 对角渐变,白字;圆环 = 真头像(dataUrl,无则首字母)。
class _ProfileHead extends StatelessWidget {
  const _ProfileHead({
    required this.auth,
    required this.totalPomos,
    this.avatarDataUrl,
    this.onTap,
    this.onQrTap,
  });

  final AuthProvider auth;
  final String? avatarDataUrl;

  /// 累计完成番茄数(等级 chip 依据:每 20 个番茄升一级)。
  final int totalPomos;

  /// 点按进二级账号页(菜单分层批)。
  final VoidCallback? onTap;

  /// 内嵌 QR 图标独立点按 → 「我的二维码」占位页。
  final VoidCallback? onQrTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = auth.shownName;
    final initial = name.isNotEmpty ? name.characters.first : '?';
    final level = totalPomos ~/ 20 + 1;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        constraints: const BoxConstraints(minHeight: 120),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [theme.pfBrand, theme.pfBrand600],
          ),
          borderRadius: BorderRadius.circular(PfRadii.lg),
          boxShadow: [
            BoxShadow(
              color: theme.pfBrand.withValues(alpha: .30),
              blurRadius: 26,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .22),
                shape: BoxShape.circle,
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: avatarDataUrl != null
                  ? Image.memory(
                      base64Decode(avatarDataUrl!.split(',').last),
                      fit: BoxFit.cover,
                      width: 58,
                      height: 58,
                      cacheWidth: 116,
                      gaplessPlayback: true,
                    )
                  : Text(
                      initial,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
            ),
            const SizedBox(width: 14),
            // IntrinsicWidth(2026-09-06 用户反馈):文本列不再 Expanded 占满,
            // 改为按内容最宽子项收窄;crossAxis 改 start —— 昵称/邮箱/
            // 等级 chip 左边界对齐,QR 紧贴邮箱右边界(列宽由最长文本
            // 决定,短文本不向左溢出留空)。
            IntrinsicWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .22),
                          borderRadius: BorderRadius.circular(PfRadii.pill),
                        ),
                        child: Text(
                          'Lv.$level',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (auth.email?.isNotEmpty == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        auth.email ?? '',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: .9),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // 内嵌 QR 图标(2026-09-06 反馈):文字不动,QR + chevron 推到右
            // 边贴齐大卡右边界,与头像贴左对齐形成左右对称;中间用
            // Spacer 占位(头像距左 padding 20 与 chevron 距右 padding 20
            // 等宽)。两个 GestureDetector.opaque 各自吃点击。
            if (onQrTap != null || onTap != null) const Spacer(),
            if (onQrTap != null)
              GestureDetector(
                onTap: onQrTap,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .22),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.qr_code,
                    size: 20,
                    color: Colors.white,
                  ),
                ),
              ),
            // 间距批(2026-09-06):QR 紧贴邮箱文字,chevron 与 QR 之间 16px
            // 呼吸间距,点击区互不拥挤。
            if (onTap != null) const SizedBox(width: 16),
            if (onTap != null)
              GestureDetector(
                onTap: onTap,
                behavior: HitTestBehavior.opaque,
                child: Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: Colors.white.withValues(alpha: .85),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 同步行(.sync-row):图标块 + 标题/状态 + 立即同步 + 自动同步开关。
class _SyncRow extends StatelessWidget {
  const _SyncRow({
    required this.label,
    required this.syncing,
    required this.onTap,
    required this.autoSync,
    required this.onAutoSyncChanged,
  });

  final String label;
  final bool syncing;
  final VoidCallback onTap;
  final bool autoSync;
  final ValueChanged<bool> onAutoSyncChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      decoration: BoxDecoration(
        color: theme.pfSurface,
        borderRadius: BorderRadius.circular(PfRadii.lg),
        border: Border.all(color: theme.pfLine),
        boxShadow: theme.pfShadowSm,
      ),
      child: Column(
        children: [
          Row(
            children: [
              _IconBlock(emoji: syncing ? '⏳' : '🔄'),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      I18n.t('me.dataSyncSection'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      label,
                      style: TextStyle(fontSize: 12, color: theme.pfMuted),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: onTap,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Text(
                    I18n.t('me.syncNow'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.pfBrand700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Divider(height: 24, color: theme.pfLine),
          Row(
            children: [
              _IconBlock(emoji: '⚡'),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      I18n.t('me.autoSync'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      autoSync
                          ? I18n.t('me.autoSyncDesc')
                          : I18n.t('me.turningOff'),
                      style: TextStyle(fontSize: 12, color: theme.pfMuted),
                    ),
                  ],
                ),
              ),
              Switch(value: autoSync, onChanged: onAutoSyncChanged),
            ],
          ),
        ],
      ),
    );
  }
}

/// P2 冲突可视化:展示 conflict_log 当前条数 + 最新一条预览 → 点击进
/// ConflictLogPage 看完整列表。无 ConflictProvider(demo 模式)→ 整体不渲染。
class _ConflictRow extends StatelessWidget {
  const _ConflictRow({required this.onHint});

  final void Function(String) onHint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    ConflictProvider provider;
    try {
      provider = context.watch<ConflictProvider>();
    } on ProviderNotFoundException {
      return const SizedBox.shrink();
    }
    if (provider.count == 0) {
      return const SizedBox.shrink();
    }
    final latest = provider.conflicts.first;
    final entity = (latest['entity'] as String?) ?? '';
    final title = (latest['entity_title'] as String?) ?? '';
    final direction = (latest['direction'] as String?) ?? '';
    final device = (latest['remote_device'] as String?) ?? '';
    final summary = direction == 'lost'
        ? I18n.t('me.lostTo').replaceFirst('%s', _shortDevice(device))
        : I18n.t('me.overwrittenBy').replaceFirst('%s', _shortDevice(device));
    final entityLabel = _entityLabel(entity);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      decoration: BoxDecoration(
        color: theme.pfSurface,
        borderRadius: BorderRadius.circular(PfRadii.lg),
        border: Border.all(color: theme.pfLine),
        boxShadow: theme.pfShadowSm,
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openConflictLog(context),
        child: Row(
          children: [
            _IconBlock(emoji: '⚠'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        I18n.t('me.syncLogEntry'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.error.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          I18n.t('me.conflictCount')
                              .replaceFirst('%s', '${provider.count}'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$entityLabel「$title」$summary',
                    style: TextStyle(fontSize: 12, color: theme.pfMuted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: theme.pfMuted),
          ],
        ),
      ),
    );
  }

  static String _shortDevice(String device) {
    if (device.isEmpty) return I18n.t('me.unknownDevice');
    return device.length > 14 ? '${device.substring(0, 14)}…' : device;
  }

  static String _entityLabel(String entity) {
    switch (entity) {
      case 'task':
        return I18n.t('entity.task');
      case 'project':
        return I18n.t('entity.project');
      case 'tag':
        return I18n.t('entity.tag');
      case 'sub_task':
        return I18n.t('entity.subtask');
      case 'daily_review':
        return I18n.t('entity.dailyReview');
      case 'weekly_review':
        return I18n.t('entity.weeklyReview');
      case 'monthly_review':
        return I18n.t('entity.monthlyReview');
      case 'yearly_review':
        return I18n.t('entity.yearlyReview');
      case 'motto':
        return I18n.t('entity.motto');
      case 'journal':
        return I18n.t('entity.journal');
      case 'pomodoro_session':
        return I18n.t('entity.pomodoro');
      case 'task_tag':
        return I18n.t('entity.taskTag');
      default:
        return entity;
    }
  }

  void _openConflictLog(BuildContext context) {
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (_, _, _) => const ConflictLogPage(),
        transitionsBuilder: (_, anim, _, child) => SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 300),
      ),
    );
  }
}

/// 一级主菜单卡(菜单分层批):数据管理 / 设置 / 帮助与反馈 / 关于。
///
/// 可发现性修正(2026-09-06 真机反馈):补「账号与安全」显式首行 ——
/// 仅靠账户大卡尾部 › 用户不知道大卡可点(安全设置/第三方账号/登录
/// 设备/账号注销被误以为丢失)。
class _MainMenuCard extends StatelessWidget {
  const _MainMenuCard();

  @override
  Widget build(BuildContext context) {
    return _MenuCard(
      items: [
        _MenuItem(
          emoji: '👤',
          label: I18n.t('me.accountSecurity'),
          onTap: () => _pushSlide(context, const AccountPage()),
        ),
        _MenuItem(
          emoji: '🗂',
          label: I18n.t('me.dataManagement'),
          onTap: () => _pushSlide(context, const _DataManagePage()),
        ),
        _MenuItem(
          emoji: '⚙',
          label: I18n.t('settings.title'),
          onTap: () => _pushSlide(context, const SettingsPage()),
        ),
        // 推荐 PomoFlow:一级菜单入口,扫码页展示最新版 Android 直链。
        _MenuItem(
          emoji: '📲',
          label: I18n.t('me.recommend'),
          onTap: () => _pushSlide(context, const _ShareDownloadQrPage()),
        ),
        _MenuItem(
          emoji: '❓',
          label: I18n.t('me.helpFeedback'),
          onTap: () => _pushSlide(context, const HelpPage()),
        ),
        _MenuItem(
          emoji: 'ℹ️',
          label: I18n.t('me.about'),
          onTap: () => _pushSlide(context, const _AboutPage()),
        ),
        // 测试用入口(2026-09-07):清理任务/手账/复盘/累计番茄。
        // 2026-09-16 审计修复:一键清库入口不再随发布包,仅 debug 构建可见。
        if (kDebugMode)
          _MenuItem(
            emoji: '🧪',
            label: I18n.t('me.clearTestData'),
            danger: true,
            onTap: () => _confirmClearBusinessData(context),
          ),
      ],
    );
  }
}

/// 统一滑入转场(账号/设置/帮助等子页同款)。
Future<void> _pushSlide(BuildContext context, Widget page) {
  return Navigator.push(
    context,
    PageRouteBuilder(
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, anim, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
      transitionDuration: const Duration(milliseconds: 300),
    ),
  );
}

/// 二级页通用骨架:pfBg 底 + 圆形返回 + 居中标题。
class _SubPageScaffold extends StatelessWidget {
  const _SubPageScaffold({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.pfBg,
      appBar: AppBar(
        backgroundColor: theme.pfBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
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
      body: child,
    );
  }
}

/// 二级「数据管理」(菜单分层批):导出数据(真实导出全年统计 CSV)/
/// 清理缓存 / 同步记录(冲突列表)。
class _DataManagePage extends StatelessWidget {
  const _DataManagePage();

  Future<void> _export(BuildContext context) async {
    // 真实导出:全年维度统计 CSV(与任务页统计 tab ⤓ 同管线)。
    final p = context.read<TaskProvider>();
    final s = aggregateStats(
      sessions: p.sessions,
      tasks: p.tasks,
      dim: I18n.t('me.fullYear'),
    );
    await exportStatsSummary(context, s, I18n.t('me.fullYear'));
  }

  @override
  Widget build(BuildContext context) {
    int? conflictCount;
    try {
      conflictCount = context.watch<ConflictProvider>().count;
    } on ProviderNotFoundException {
      conflictCount = null; // demo 模式无 provider
    }
    return _SubPageScaffold(
      title: I18n.t('me.dataManagement'),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
        children: [
          _MenuCard(
            items: [
              _MenuItem(
                emoji: '⤓',
                label: I18n.t('me.exportData'),
                onTap: () => _export(context),
              ),
              _MenuItem(
                emoji: '🧹',
                label: I18n.t('me.clearCache'),
                onTap: () {
                  // 清图片解码缓存(头像/内嵌图);业务数据在 SQLite,不在此列。
                  PaintingBinding.instance.imageCache.clear();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(I18n.t('me.cacheCleared'))),
                  );
                },
              ),
              _MenuItem(
                emoji: '⚠',
                label: conflictCount != null && conflictCount > 0
                    ? I18n.t('me.syncLogCount')
                          .replaceFirst('%s', '$conflictCount')
                    : I18n.t('me.syncLogEntry'),
                onTap: () => _pushSlide(context, const ConflictLogPage()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 二级「关于」(菜单分层批):版本号直显 + 检查更新。
class _AboutPage extends StatelessWidget {
  const _AboutPage();

  /// PackageInfo 只取一次(App 生命周期内版本不变)。
  static final Future<PackageInfo> _pkgInfo = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _SubPageScaffold(
      title: I18n.t('me.about'),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Container(
            decoration: BoxDecoration(
              color: theme.pfSurface,
              borderRadius: BorderRadius.circular(PfRadii.lg),
              border: Border.all(color: theme.pfLine),
              boxShadow: theme.pfShadowSm,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      _IconBlock(emoji: 'ℹ️'),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Text(
                          I18n.t('me.version'),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      FutureBuilder<PackageInfo>(
                        future: _pkgInfo,
                        builder: (context, snap) {
                          final v = snap.data?.version;
                          if (v == null || v.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return Text(
                            'v$v',
                            style: TextStyle(
                              fontSize: 14,
                              color: theme.pfMuted,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                Divider(
                  height: 1,
                  indent: 15,
                  endIndent: 15,
                  color: theme.pfLine,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: const UpdateCard(),
                ),
              ],
            ),
          ),
          // 法律协议卡(合规批):5 类协议入口,已登录/未登录都可随时查看。
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
              color: theme.pfSurface,
              borderRadius: BorderRadius.circular(PfRadii.lg),
              border: Border.all(color: theme.pfLine),
              boxShadow: theme.pfShadowSm,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      const _IconBlock(emoji: '📜'),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Text(
                          I18n.t('agree.legal'),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(
                  height: 1,
                  indent: 15,
                  endIndent: 15,
                  color: theme.pfLine,
                ),
                for (final type in _legalTypes) ...[
                  _LegalAgreementRow(type: type),
                  if (type != _legalTypes.last)
                    Divider(
                      height: 1,
                      indent: 15,
                      endIndent: 15,
                      color: theme.pfLine,
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 5 类协议 slug(与 sync-server agreement_handlers 名单一致)。
const _legalTypes = [
  'service_agreement',
  'privacy_policy',
  'collection_list',
  'sdk_shared_list',
  'permissions_guide',
];

/// 法律协议入口行:本地化标题 + 点开 AgreementPage(清单标题由页面内拉取)。
class _LegalAgreementRow extends StatelessWidget {
  const _LegalAgreementRow({required this.type});

  final String type;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => AgreementPage(agreementType: type)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                AgreementApi.localTitle(type),
                style: const TextStyle(fontSize: 14),
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: theme.pfMuted),
          ],
        ),
      ),
    );
  }
}

/// 二级「推荐 PomoFlow」页(2026-09-06 反馈提出,2026-12-25 落地):
/// 二维码内容 = 生产服务器最新已发布版本的 Android 安装包直链;
/// 拉取失败回退服务器根地址(官网),不打断分享动作。
class _ShareDownloadQrPage extends StatefulWidget {
  const _ShareDownloadQrPage();

  @override
  State<_ShareDownloadQrPage> createState() => _ShareDownloadQrPageState();
}

/// 推荐 PomoFlow(2026-12-25 落地,替换 2026-09-06 占位):
/// 二维码内容 = 生产服务器「最新已发布版本的 Android 安装包」直链
/// (`/api/public/download/<id>`,拉取失败回退服务器根地址);扫码即下载。
class _ShareDownloadQrPageState extends State<_ShareDownloadQrPage> {
  String? _url; // 二维码内容;拉取中为 null
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _resolveLatestUrl();
  }

  Future<void> _resolveLatestUrl() async {
    // 兜底:服务器根地址(扫码打开官网/下载页);拉到最新版则升级为直链。
    var resolved = ApiClient.instance.baseUrl;
    try {
      final body = await ApiClient.instance.get('/api/public/releases');
      final items = (body['items'] as List?) ?? const [];
      if (items.isNotEmpty) {
        final assets = ((items.first as Map)['assets'] as List?) ?? const [];
        for (final a in assets) {
          if ((a as Map)['platform'] == 'android') {
            resolved =
                '${ApiClient.instance.baseUrl}/api/public/download/${a['id']}';
            break;
          }
        }
      }
    } catch (_) {
      _failed = true; // 网络失败:仍展示官网根二维码,不打断分享动作
    }
    if (!mounted) return;
    setState(() => _url = resolved);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthProvider>();
    final name = auth.shownName.isNotEmpty
        ? auth.shownName
        : I18n.t('me.defaultUser');
    return _SubPageScaffold(
      title: I18n.t('me.recommend'),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: theme.pfLine),
                boxShadow: theme.pfShadowSm,
              ),
              padding: const EdgeInsets.all(16),
              alignment: Alignment.center,
              child: _url == null
                  ? const CircularProgressIndicator()
                  : QrImageView(
                      data: _url!,
                      version: QrVersions.auto,
                      size: 208,
                      backgroundColor: Colors.white,
                    ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            I18n.t('me.shareHeadline'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            _failed ? I18n.t('me.qrDirectFail') : I18n.t('me.qrDirect'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: _failed ? theme.colorScheme.error : theme.pfMuted,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            I18n.t('me.generatedBy').replaceFirst('%s', name),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: theme.pfMuted),
          ),
        ],
      ),
    );
  }
}

class _LogoutButton extends StatelessWidget {
  const _LogoutButton({required this.onHint});

  final void Function(String) onHint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.read<AuthProvider>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: GestureDetector(
        onTap: () => auth.logout().then((_) => onHint(I18n.t('me.loggedOut'))),
        child: Container(
          height: 50,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.pfSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.pfLine),
          ),
          child: Text(
            I18n.t('me.logout'),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.error,
            ),
          ),
        ),
      ),
    );
  }
}

// === 小部件 ===================================================================

/// 扫一扫图标 CustomPainter(2026-09-06 用户反问「换成手机 QQ 样」):
/// 4 个圆角取景括号 + 中间水平扫描线,线描风贴近 QQ/微信扫一扫;
/// 不引入额外资源依赖(pub.dev flutter_svg / 新图标资源)。
class _ScanIconPainter extends CustomPainter {
  const _ScanIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.width * .12
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final w = size.width;
    final h = size.height;
    // 角括号参数:arm 长度占 30%、内边距占 10%、笔画粗占 12%。
    final arm = w * 0.30;
    final inset = w * 0.10;

    // 左上括号 ─┐
    canvas.drawLine(Offset(inset, inset + arm), Offset(inset, inset), paint);
    canvas.drawLine(Offset(inset, inset), Offset(inset + arm, inset), paint);
    // 右上括号 ┌─
    canvas.drawLine(
      Offset(w - inset, inset + arm),
      Offset(w - inset, inset),
      paint,
    );
    canvas.drawLine(
      Offset(w - inset - arm, inset),
      Offset(w - inset, inset),
      paint,
    );
    // 左下括号 └─
    canvas.drawLine(
      Offset(inset, h - inset - arm),
      Offset(inset, h - inset),
      paint,
    );
    canvas.drawLine(
      Offset(inset, h - inset),
      Offset(inset + arm, h - inset),
      paint,
    );
    // 右下括号 ─┘
    canvas.drawLine(
      Offset(w - inset, h - inset - arm),
      Offset(w - inset, h - inset),
      paint,
    );
    canvas.drawLine(
      Offset(w - inset - arm, h - inset),
      Offset(w - inset, h - inset),
      paint,
    );
    // 中间水平扫描线(取景框中央,QQ/微信样式)
    final midW = w * 0.45;
    final midY = h * 0.50;
    canvas.drawLine(
      Offset((w - midW) / 2, midY),
      Offset((w + midW) / 2, midY),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ScanIconPainter old) => old.color != color;
}

/// 图标块(.ic 34×34,brand-50 底 + brand-700 内容;danger 红色底)。
class _IconBlock extends StatelessWidget {
  const _IconBlock({required this.emoji, this.danger = false});

  final String emoji;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: danger
            ? theme.colorScheme.error.withValues(alpha: .10)
            : theme.pfBrand50,
        borderRadius: BorderRadius.circular(11),
      ),
      alignment: Alignment.center,
      child: Text(emoji, style: const TextStyle(fontSize: 15)),
    );
  }
}

class _MenuItem {
  const _MenuItem({
    required this.emoji,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final String emoji;
  final String label;
  final bool danger;
  final VoidCallback onTap;
}

/// 测试用 — 清理业务数据二次确认(2026-09-07):
Future<void> _confirmClearBusinessData(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dctx) => AlertDialog(
      title: Text(I18n.t('me.clearConfirmTitle')),
      content: Text(
        '${I18n.t('me.clearConfirmBody1')}\n\n'
        '${I18n.t('me.clearConfirmBody2')}\n\n'
        '${I18n.t('me.clearConfirmWarn')}',
        style: TextStyle(fontSize: 14, height: 1.5),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dctx, false),
          child: Text(I18n.t('common.cancel')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dctx, true),
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: Text(I18n.t('me.confirmClear')),
        ),
      ],
    ),
  );
  if (ok != true) return;
  if (!context.mounted) return;
  await context.read<TaskProvider>().clearBusinessData();
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(I18n.t('me.cleared'))));
}

/// 菜单卡(.menu-card):surface 圆角 22,行间 line 分割。
class _MenuCard extends StatelessWidget {
  const _MenuCard({required this.items});

  final List<_MenuItem> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: theme.pfSurface,
        borderRadius: BorderRadius.circular(PfRadii.lg),
        border: Border.all(color: theme.pfLine),
        boxShadow: theme.pfShadowSm,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            _MenuRow(item: items[i]),
            if (i < items.length - 1)
              Divider(
                height: 1,
                indent: 15,
                endIndent: 15,
                color: theme.pfLine,
              ),
          ],
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.item});

  final _MenuItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dangerColor = theme.colorScheme.error;
    final labelColor = item.danger ? dangerColor : theme.colorScheme.onSurface;
    return InkWell(
      onTap: item.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
        child: Row(
          children: [
            _IconBlock(emoji: item.emoji, danger: item.danger),
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                item.label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: labelColor,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: item.danger ? dangerColor : theme.pfMuted,
            ),
          ],
        ),
      ),
    );
  }
}
