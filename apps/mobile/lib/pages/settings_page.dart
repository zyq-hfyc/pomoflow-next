import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/settings_provider.dart';
import '../providers/language_provider.dart';
import '../providers/theme_provider.dart';
import '../sheets/tag_manager_sheet.dart';
import '../theme/tokens.dart';
import 'trash_page.dart';
import '../widgets/pf_sheet.dart';
import '../i18n.dart';

/// 设置页:计时(休息时长 + 长休息间隔)+ 行为偏好 + 提示铃音 + 主题 + 关于。
/// 专注时长不在此设置 —— 新建/编辑任务可设「单番茄时长」,全局兜底 25 分钟
/// (桌面端行为偏好/长休息间隔同款语义,2026-09-05 对齐批)。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = context.watch<SettingsProvider>();
    final themeProv = context.watch<ThemeProvider>();
    final langProv = context.watch<LanguageProvider>();

    return Container(
      color: theme.pfBg,
      child: CustomScrollView(
        slivers: [
          PfSliverAppBar(
            title: I18n.t('settings.title'),
            subtitle: I18n.t('settings.subtitle'),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: _Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        I18n.t('settings.timerSection'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.pfMuted,
                        ),
                      ),
                    ),
                    _OptionStepper(
                      label: I18n.t('settings.shortBreak'),
                      value: settings.shortBreakMinutes,
                      onChanged: settings.setShortBreak,
                    ),
                    _OptionStepper(
                      label: I18n.t('settings.longBreak'),
                      value: settings.longBreakMinutes,
                      onChanged: settings.setLongBreak,
                    ),
                    _RowStepper(
                      label: I18n.t('settings.longInterval'),
                      value: settings.longBreakInterval,
                      min: SettingsProvider.longIntervalRange.min,
                      max: SettingsProvider.longIntervalRange.max,
                      onChanged: settings.setLongBreakInterval,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        I18n.t('settings.longIntervalHint'),
                        style: TextStyle(fontSize: 11.5, color: theme.pfMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        I18n.t('settings.behaviorSection'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.pfMuted,
                        ),
                      ),
                    ),
                    _SwitchRow(
                      label: I18n.t('settings.autoStartNext'),
                      description: I18n.t('settings.autoStartNextDesc'),
                      value: settings.autoStartNextPomodoro,
                      onChanged: settings.setAutoStartNextPomodoro,
                    ),
                    _SwitchRow(
                      label: I18n.t('settings.autoStartBreak'),
                      description: I18n.t('settings.autoStartBreakDesc'),
                      value: settings.autoStartBreak,
                      // 禁用休息开启时被联动置关,且不可再开
                      onChanged: settings.disableBreak
                          ? null
                          : settings.setAutoStartBreak,
                    ),
                    _SwitchRow(
                      label: I18n.t('settings.disableBreak'),
                      description: I18n.t('settings.disableBreakDesc'),
                      value: settings.disableBreak,
                      onChanged: settings.setDisableBreak,
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        I18n.t('settings.soundSection'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.pfMuted,
                        ),
                      ),
                    ),
                    _SoundRow(
                      label: I18n.t('settings.focusEndSound'),
                      value: settings.focusEndSound,
                      onChanged: settings.setFocusEndSound,
                    ),
                    _SoundRow(
                      label: I18n.t('settings.breakEndSound'),
                      value: settings.breakEndSound,
                      onChanged: settings.setBreakEndSound,
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _Card(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    I18n.t('settings.appearance'),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    themeProv.mode == ThemeMode.dark
                        ? I18n.t('settings.dark')
                        : I18n.t('settings.light'),
                    style: TextStyle(fontSize: 12, color: theme.pfMuted),
                  ),
                  trailing: Switch(
                    value: themeProv.mode == ThemeMode.dark,
                    onChanged: (_) => themeProv.toggle(),
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _Card(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    I18n.t('settings.trash'),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    I18n.t('settings.trashDesc'),
                    style: TextStyle(fontSize: 12, color: theme.pfMuted),
                  ),
                  trailing: Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: theme.pfMuted,
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TrashPage()),
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _Card(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    I18n.t('settings.tagManager'),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    I18n.t('settings.tagManagerDesc'),
                    style: TextStyle(fontSize: 12, color: theme.pfMuted),
                  ),
                  trailing: Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: theme.pfMuted,
                  ),
                  onTap: () => showTagManagerSheet(context),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _Card(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    I18n.t('settings.language'),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    // 副标显示「当前生效语言」(跟随系统时 = 解析结果)
                    langProv.lang == 'zh' ? '中文' : 'English',
                    style: TextStyle(fontSize: 12, color: theme.pfMuted),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 三卡片(时笺批):跟随系统(新默认)/ 中文 / EN。
                      // zh/en 用语言原生名;「跟随系统」是界面文案,走词典。
                      for (final (v, label) in <(String, String)>[
                        ('system', I18n.t('settings.languageSystem')),
                        const ('zh', '中文'),
                        const ('en', 'EN'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: ChoiceChip(
                            label: Text(
                              label,
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: langProv.langSetting == v,
                            onSelected: (_) => langProv.setLangSetting(v),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // 「关于 / 检查更新」两卡已并入一级「关于 PomoFlow」页(2026-12-25
          // 用户反馈重复;真 UpdateCard 随迁到该页,本页不再重复展示)。
          const SliverToBoxAdapter(child: SizedBox(height: 76)),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.pfSurface,
        borderRadius: BorderRadius.circular(PfRadii.lg),
        border: Border.all(color: theme.pfLine),
        boxShadow: theme.pfShadowSm,
      ),
      // 透明 Material:给 ListTile 提供 ink 宿主(「No material widget
      // found」修复)—— Container 没有 Material,真机红屏 + 错误码。
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: child,
        ),
      ),
    );
  }
}

/// 档位步进器(桌面 TimerSetting DURATION_OPTIONS 同款):−/+ 在
/// 1,5,10..90 档位间跳;存量不常见值并入档位(optionsWith 语义)。
class _OptionStepper extends StatelessWidget {
  const _OptionStepper({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  List<int> get options {
    final opts = SettingsProvider.durationOptions.toList();
    if (!opts.contains(value)) {
      opts
        ..add(value)
        ..sort();
    }
    return opts;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final opts = options;
    final i = opts.indexOf(value);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
          _btn(Icons.remove, i > 0, () => onChanged(opts[i - 1]), theme),
          SizedBox(
            width: 44,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: theme.pfBrand700,
              ),
            ),
          ),
          _btn(
            Icons.add,
            i < opts.length - 1,
            () => onChanged(opts[i + 1]),
            theme,
          ),
        ],
      ),
    );
  }

  Widget _btn(
    IconData icon,
    bool enabled,
    VoidCallback onTap,
    ThemeData theme,
  ) {
    return IconButton(
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 18, color: enabled ? theme.pfBrand : theme.pfLine),
    );
  }
}

/// 行内步进器:label 左,− 值 + 右。
class _RowStepper extends StatelessWidget {
  const _RowStepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
          _btn(Icons.remove, value > min, () => onChanged(value - 1), theme),
          SizedBox(
            width: 44,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: theme.pfBrand700,
              ),
            ),
          ),
          _btn(Icons.add, value < max, () => onChanged(value + 1), theme),
        ],
      ),
    );
  }

  Widget _btn(
    IconData icon,
    bool enabled,
    VoidCallback onTap,
    ThemeData theme,
  ) {
    return IconButton(
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 18, color: enabled ? theme.pfBrand : theme.pfLine),
    );
  }
}

/// 偏好开关行:标题 + 描述 + Switch([onChanged] 为 null 表示被联动禁用)。
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.description,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String description;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 15)),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(fontSize: 12, color: theme.pfMuted),
                ),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// 铃音选择行:label + 无/清脆/温和 三选。
class _SoundRow extends StatelessWidget {
  const _SoundRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
          for (final opt in SettingsProvider.soundOptions)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: ChoiceChip(
                label: Text(
                  SettingsProvider.soundLabels[opt] ?? opt,
                  style: const TextStyle(fontSize: 12),
                ),
                visualDensity: VisualDensity.compact,
                selected: value == opt,
                onSelected: (_) => onChanged(opt),
              ),
            ),
        ],
      ),
    );
  }
}
