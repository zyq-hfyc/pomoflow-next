import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/task_provider.dart';
import '../services/stats_agg.dart';
import '../services/stats_export.dart';
import '../theme/tokens.dart';
import '../widgets/pf_controls.dart';
import '../widgets/pf_sheet.dart';
import '../i18n.dart';

/// 统计内容(终稿 B1):6 维度 chips + 4 统计卡 + 3 亮点行 + 趋势柱状图 +
/// 项目分布环形图。
///
/// - [StatsBody]:无 AppBar 形态,嵌入任务页「统计」segment(IndexedStack
///   各自独立滚动,无双滚动条);导出经 [StatsBodyState.exportCurrent]
///   由嵌入方顶栏按钮触发。
/// - [StatsPage]:旧独立一级入口兼容壳(自带毛玻璃顶栏 + 导出动作),
///   终稿后不再挂 Dock,仅保留给深链/回滚。
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  String _dim = '本周'; // 内部维度键(aggregateStats switch 依据),展示走 _dimLabel

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = _aggregate(context, _dim);
    return Container(
      color: theme.pfBg,
      child: CustomScrollView(
        slivers: [
          PfSliverAppBar(
            title: I18n.t('stats.title'),
            subtitle: I18n.t('stats.subtitle'),
            action: PillButton(
              tooltip: I18n.t('tasks.export'),
              child: const Text('⤓', style: TextStyle(fontSize: 16)),
              onTap: () => exportStatsSummary(context, s, _dim),
            ),
          ),
          ...buildStatsSlivers(
            context,
            dim: _dim,
            onDimChanged: (v) => setState(() => _dim = v),
            s: s,
          ),
        ],
      ),
    );
  }
}

/// 无 AppBar 统计内容(终稿 B1):供任务页第二 segment 嵌入。
class StatsBody extends StatefulWidget {
  const StatsBody({super.key});

  @override
  State<StatsBody> createState() => StatsBodyState();
}

class StatsBodyState extends State<StatsBody> {
  String _dim = '本周'; // 内部维度键(aggregateStats switch 依据),展示走 _dimLabel

  /// 导出当前维度 CSV(任务页统计 segment 顶栏 ⤓ 按钮触发)。
  Future<void> exportCurrent() =>
      exportStatsSummary(context, _aggregate(context, _dim), _dim);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.pfBg,
      child: CustomScrollView(
        slivers: buildStatsSlivers(
          context,
          dim: _dim,
          onDimChanged: (v) => setState(() => _dim = v),
          s: _aggregate(context, _dim),
        ),
      ),
    );
  }
}

PfStatsSummary _aggregate(BuildContext context, String dim) {
  final provider = context.watch<TaskProvider>();
  return aggregateStats(
    sessions: provider.sessions,
    tasks: provider.tasks,
    dim: dim,
  );
}

/// 导出当前维度统计 CSV;失败弹 snackbar(原 _StatsPageState._export)。
Future<void> exportStatsSummary(
  BuildContext context,
  PfStatsSummary s,
  String dim,
) async {
  try {
    await StatsExporter.shareCsv(s, dim, dimLabel: _dimLabel(dim));
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(I18n.t('stats.exportFail').replaceFirst('%s', '$e')),
      ),
    );
  }
}

// 语言切换需实时反映:getter 而非 const 缓存(2026-12-25 全量双语批)。
// ⚠️ 二期回归修复(2026-12-26):元组 (value, label) 的 value 必须是内部
// 维度键(中文常量,aggregateStats 的 switch 依据)—— 二期曾把 value 也
// 本地化,EN 下所有维度都落不进 _dimRange/_dimGroup 的分支、统计口径
// 全部退化成「全年」。label 走 _dimLabel 本地化,与桌面 en 一致。
List<(String, String)> get _dimOptions => [
  for (final d in statsDims) (d, _dimLabel(d)),
];

/// 内部维度键 → 本地化展示标签。
String _dimLabel(String dim) => switch (dim) {
  '今天' => I18n.t('tasks.today'),
  '本周' => I18n.t('tasks.thisWeek'),
  '本月' => I18n.t('stats.thisMonth'),
  '本季' => I18n.t('stats.thisQuarter'),
  '半年' => I18n.t('stats.halfYear'),
  _ => I18n.t('me.fullYear'),
};

/// 趋势粒度标题(stats_agg.trendTitle 内部值)→ 本地化。
String _trendLabel(String t) => switch (t) {
  '按周' => I18n.t('stats.byWeek'),
  '按月' => I18n.t('stats.byMonth'),
  _ => I18n.t('stats.byDay'),
};

/// 统计内容 slivers(StatsPage / StatsBody 共用,单一渲染实现)。
List<Widget> buildStatsSlivers(
  BuildContext context, {
  required String dim,
  required ValueChanged<String> onDimChanged,
  required PfStatsSummary s,
}) {
  return [
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: 14),
        child: PfChipsRow(
          options: _dimOptions,
          selected: dim,
          onSelect: onDimChanged,
        ),
      ),
    ),
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(
          children: [
            _StatCell(
              value: '${s.totalMinutes}',
              label: I18n.t('stats.focusMinutes'),
            ),
            const SizedBox(width: 9),
            _StatCell(
              value: '${s.pomos}',
              label: I18n.t('stats.pomodoroCount'),
            ),
            const SizedBox(width: 9),
            _StatCell(
              value: '${s.doneTasks}',
              label: I18n.t('stats.completedTasks'),
            ),
            const SizedBox(width: 9),
            _StatCell(
              value: '${s.avgMinutes}',
              label: I18n.t('stats.dailyMinutes'),
            ),
          ],
        ),
      ),
    ),
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(
          children: [
            Expanded(
              child: _HlCell(
                value: '${s.activeDays}',
                label: I18n.t('stats.activeDays'),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _HlCell(
                value: '${s.streak}',
                label: I18n.t('stats.longestStreak'),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _HlCell(
                value: s.trendPct,
                label: I18n.t('stats.vsPrevPeriod'),
              ),
            ),
          ],
        ),
      ),
    ),
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: _TrendCard(
          mins: s.trendMins,
          labels: s.trendLabels,
          title: I18n.t('stats.trend')
              .replaceFirst('%s', _trendLabel(s.trendTitle)),
        ),
      ),
    ),
    const SliverToBoxAdapter(child: SizedBox(height: 12)),
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        child: _ProjectDonutCard(shares: s.projectShares),
      ),
    ),
    const SliverToBoxAdapter(child: SizedBox(height: 80)),
  ];
}

/// 统计小卡(.stat,数值 brand-700)。
class _StatCell extends StatelessWidget {
  const _StatCell({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        decoration: BoxDecoration(
          color: theme.pfSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.pfLine),
          boxShadow: theme.pfShadowSm,
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: theme.pfBrand700,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(fontSize: 10.5, color: theme.pfMuted)),
          ],
        ),
      ),
    );
  }
}

/// 亮点卡(.hl,数值主文字色)。
class _HlCell extends StatelessWidget {
  const _HlCell({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: theme.pfSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.pfLine),
        boxShadow: theme.pfShadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.onSurface,
            ),
          ),
          Text(label, style: TextStyle(fontSize: 10.5, color: theme.pfMuted)),
        ],
      ),
    );
  }
}

/// 趋势柱状卡(.chart-card):7 根渐变柱 + 周标签。
class _TrendCard extends StatelessWidget {
  const _TrendCard({
    required this.mins,
    required this.labels,
    required this.title,
  });

  final List<int> mins;
  final List<String> labels;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 缓存 max:7 根柱共用,避免每根再 reduce 一次。
    final maxMin = mins.fold<int>(0, math.max);
    final unit = maxMin == 0 ? 1.0 : maxMin.toDouble();
    return PfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          if (mins.isEmpty)
            SizedBox(
              height: 136,
              child: Center(
                child: Text(
                  I18n.t('stats.emptyTrend'),
                  style: TextStyle(fontSize: 13, color: theme.pfMuted),
                ),
              ),
            )
          else
            SizedBox(
              height: 136,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < mins.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _TrendBar(
                        ratio: mins[i] / unit,
                        label: labels[i],
                        top: theme.pfBrand,
                        bottom: theme.pfBrand600,
                      ),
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

class _TrendBar extends StatelessWidget {
  const _TrendBar({
    required this.ratio,
    required this.label,
    required this.top,
    required this.bottom,
  });

  final double ratio;
  final String label;
  final Color top;
  final Color bottom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (ctx, c) {
        // 留 18 给日标签(12 + 6 间距),实际柱高按 ratio 占剩余空间;
        // 标签 Text 自占高度不叠加在槽高内(防 E3 改桶后 2px 底部溢出)。
        const labelH = 18.0;
        final maxBar = (c.maxHeight - labelH).clamp(0.0, double.infinity);
        final h = (maxBar * ratio.clamp(0.0, 1.0));
        return Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Container(
              height: h,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [top, bottom],
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(7),
                  bottom: Radius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: 14,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(fontSize: 10, color: theme.pfMuted),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 项目分布环形卡:donut(描边扇段)+ 图例。数据源 = 当前维度内
/// session 按任务项目的分钟占比(空数据时给占位提示)。
class _ProjectDonutCard extends StatelessWidget {
  const _ProjectDonutCard({required this.shares});

  final List<(String, double)> shares;

  /// 固定色板循环(原型四色 + 两补色)。
  static const _palette = [
    Color(0xFFE8590C),
    Color(0xFFE9A23B),
    Color(0xFF4D8EE0),
    Color(0xFF9C7BD6),
    Color(0xFF40B884),
    Color(0xFFD9663D),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              I18n.t('stats.projectDistribution'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          if (shares.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 22),
              child: Center(
                child: Text(
                  I18n.t('stats.emptyDistribution'),
                  style: TextStyle(fontSize: 12.5, color: theme.pfMuted),
                ),
              ),
            )
          else
            Row(
              children: [
                SizedBox(
                  width: 120,
                  height: 120,
                  child: CustomPaint(
                    painter: _DonutPainter(
                      segments: [
                        for (var i = 0; i < shares.length; i++)
                          (shares[i].$2, _palette[i % _palette.length]),
                      ],
                      track: theme.pfLine,
                    ),
                    child: Center(
                      child: Text(
                        I18n.t('stats.focus'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: theme.pfMuted,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < shares.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: Row(
                            children: [
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: _palette[i % _palette.length],
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                '${shares[i].$1} · ${(shares[i].$2 * 100).round()}%',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.pfMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 环形图画笔:18 粗描边扇段,起始 -90°。
class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.segments, required this.track});

  final List<(double, Color)> segments; // (占比, 颜色)
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = 18.0;
    final inset = stroke / 2 + 1;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      size.width - inset * 2,
      size.height - inset * 2,
    );
    canvas.drawCircle(
      rect.center,
      rect.width / 2,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    var start = -math.pi / 2;
    for (final (ratio, color) in segments) {
      final sweep = 2 * math.pi * ratio;
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.segments != segments || old.track != track;
}
