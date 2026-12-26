import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/conflict_provider.dart';
import '../theme/tokens.dart';
import '../i18n.dart';

/// P2 冲突可视化 · 列表页:从 conflict_log 读「近期 50 条」,按时间倒序。
/// 每行展示:实体类型 / 标题 / 方向(覆盖 or 我方输)/ 设备 / 时间。
/// 顶部「清空」按钮一键清空;无数据时给空态文案。
class ConflictLogPage extends StatefulWidget {
  const ConflictLogPage({super.key});

  @override
  State<ConflictLogPage> createState() => _ConflictLogPageState();
}

class _ConflictLogPageState extends State<ConflictLogPage> {
  @override
  void initState() {
    super.initState();
    // 兜底刷新:进入页面拉一遍最新(防御 runOnce 后 provider 已 stale)。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        context.read<ConflictProvider>().refresh();
      } on ProviderNotFoundException {
        // 极少见:main 没注册 ConflictProvider → 整页空态。
      }
    });
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(I18n.t('conflict.clearTitle')),
        content: Text(I18n.t('conflict.clearBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(I18n.t('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(I18n.t('conflict.clearAction')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<ConflictProvider>().clear();
    } on ProviderNotFoundException {
      // 走不到这里 —— 列表能看到就有 provider
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    ConflictProvider provider;
    try {
      provider = context.watch<ConflictProvider>();
    } on ProviderNotFoundException {
      return _emptyScaffold(
        theme,
        I18n.t('conflict.syncOffTitle'),
        I18n.t('conflict.syncOffBody'),
      );
    }
    final rows = provider.conflicts;
    return Scaffold(
      backgroundColor: theme.pfBg,
      appBar: AppBar(
        backgroundColor: theme.pfBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        automaticallyImplyLeading: false,
        title: Text(
          I18n.t('me.syncLogEntry'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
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
        actions: [
          if (rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: GestureDetector(
                onTap: _confirmClear,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: theme.pfSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.pfLine),
                  ),
                  child: Text(
                    I18n.t('conflict.clearAction'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: rows.isEmpty
          ? _emptyState(theme)
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: rows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) => _ConflictCard(row: rows[i]),
            ),
    );
  }

  Widget _emptyState(ThemeData theme) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('🛡', style: TextStyle(fontSize: 56, color: theme.pfMuted)),
          const SizedBox(height: 12),
          Text(
            I18n.t('conflict.noConflicts'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              I18n.t('conflict.explain'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: theme.pfMuted),
            ),
          ),
        ],
      ),
    );
  }

  Scaffold _emptyScaffold(ThemeData theme, String title, String body) {
    return Scaffold(
      backgroundColor: theme.pfBg,
      appBar: AppBar(
        backgroundColor: theme.pfBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        automaticallyImplyLeading: false,
        title: Text(
          I18n.t('me.syncLogEntry'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            '$title\n$body',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: theme.pfMuted),
          ),
        ),
      ),
    );
  }
}

class _ConflictCard extends StatelessWidget {
  const _ConflictCard({required this.row});

  final Map<String, Object?> row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entity = (row['entity'] as String?) ?? '';
    final title = (row['entity_title'] as String?) ?? '';
    final direction = (row['direction'] as String?) ?? '';
    final device = (row['remote_device'] as String?) ?? '';
    final localMs = (row['local_updated_ms'] as int?) ?? 0;
    final remoteMs = (row['remote_updated_ms'] as int?) ?? 0;
    final occurredMs = (row['occurred_at_ms'] as int?) ?? 0;
    final isLost = direction == 'lost';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.pfSurface,
        borderRadius: BorderRadius.circular(PfRadii.sm),
        border: Border.all(color: theme.pfLine),
        boxShadow: theme.pfShadowSm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: isLost
                  ? theme.colorScheme.error.withValues(alpha: .12)
                  : theme.pfBrand50,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(
              isLost ? Icons.south_west : Icons.north_east,
              size: 18,
              color: isLost ? theme.colorScheme.error : theme.pfBrand700,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      _entityLabel(entity),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: isLost
                            ? theme.colorScheme.error.withValues(alpha: .10)
                            : theme.pfBrand50,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        isLost
                            ? I18n.t('conflict.oursLost')
                            : I18n.t('conflict.overwritten'),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: isLost
                              ? theme.colorScheme.error
                              : theme.pfBrand700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _fmtTime(occurredMs),
                      style: TextStyle(fontSize: 11, color: theme.pfMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  title.isEmpty ? I18n.t('conflict.noTitle') : title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${isLost ? I18n.t('conflict.oursLostLine').replaceFirst('%s', '$localMs') : I18n.t('conflict.localLine').replaceFirst('%s', '$localMs')} '
                  '${I18n.t('conflict.remoteLine').replaceFirst('%s', device.isEmpty ? I18n.t('me.unknownDevice') : device)} $remoteMs ms',
                  style: TextStyle(fontSize: 11, color: theme.pfMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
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
      case 'motto':
        return I18n.t('entity.motto');
      case 'pomodoro_session':
        return I18n.t('entity.pomodoro');
      case 'task_tag':
        return I18n.t('entity.taskTag');
      default:
        return entity;
    }
  }

  static String _fmtTime(int ms) {
    if (ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return I18n.t('time.justNow');
    if (diff.inMinutes < 60) {
      return I18n.t('time.minutesAgo')
          .replaceFirst('%s', diff.inMinutes.toString());
    }
    if (diff.inHours < 24) {
      return I18n.t('time.hoursAgo')
          .replaceFirst('%s', diff.inHours.toString());
    }
    if (diff.inDays < 7) {
      return I18n.t('time.daysAgo').replaceFirst('%s', diff.inDays.toString());
    }
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}';
  }
}
