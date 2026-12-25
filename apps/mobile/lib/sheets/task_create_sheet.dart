import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/project.dart';
import '../models/subtask.dart';
import '../models/task.dart';
import '../providers/nav_provider.dart';
import '../providers/task_provider.dart';
import '../services/sync_wire.dart';
import '../services/task_reminder_engine.dart';
import '../theme/tokens.dart';
import '../widgets/pf_controls.dart';
import '../widgets/pf_sheet.dart';
import 'project_manager_sheet.dart';
import '../i18n.dart';

/// 新建/编辑任务 Sheet(§5.5 任务类全字段):标题/项目/优先级/到期日/提醒/
/// 预计番茄/单番茄时长/重复(含自定义)/标签。传 [editTask] 即编辑模式
/// (预填 + 保存修改)。到期日/提醒/自定义重复与桌面端 core::Task 语义一致。
///
/// [isTodo](2026-09-15 统一新建流):待办形态 —— 隐藏「预计番茄数/单番茄
/// 时长」两个字段,提交用默认值(1 个 × 25 分钟);标题变「新建待办」。
void showTaskCreateSheet(
  BuildContext context, {
  PfTask? editTask,
  String? sourceView,
  bool isTodo = false,
}) {
  pfSheet(
    context,
    title: editTask == null
        ? (isTodo ? I18n.t('sheet.newTodo') : I18n.t('sheet.newTask'))
        : I18n.t('sheet.editTask'),
    body: (ctx) => TaskCreateForm(
      initial: editTask,
      sourceView: sourceView,
      isTodo: isTodo,
    ),
  );
}

/// 任务表单(公开给统一新建流内嵌;独立入口走 [showTaskCreateSheet])。
class TaskCreateForm extends StatefulWidget {
  const TaskCreateForm({
    this.initial,
    this.sourceView,
    this.isTodo = false,
    super.key,
  });

  /// 编辑模式的原任务(null = 新建)。
  final PfTask? initial;

  /// 新建时所在的任务视图(今天/明天/本周/计划…),决定到期日默认值。
  final String? sourceView;

  /// 待办形态:隐藏番茄两字段。
  final bool isTodo;

  @override
  State<TaskCreateForm> createState() => _TaskCreateFormState();
}

class _TaskCreateFormState extends State<TaskCreateForm> {
  // 7 条规则(对齐桌面 + core Repeat:none/daily/weekdays/weekly/monthly/
  // yearly/custom;custom 的具体配置在 [repeat_config] JSON)。
  // 语言切换后需实时反映,故用 getter 而非静态缓存(2026-12-25 全量双语批)。
  static List<String> get _repeatOptions => [
    I18n.t('tasks.noRepeat'),
    I18n.t('sheet.daily'),
    I18n.t('sheet.workdays'),
    I18n.t('sheet.weekly'),
    I18n.t('sheet.monthly'),
    I18n.t('sheet.yearly'),
    I18n.t('sheet.custom'),
  ];

  // 提醒 7 档(core Reminder serde 值;桌面同款)。
  static List<(String, String)> get _reminderOptions => [
    ('none', I18n.t('sheet.noReminder')),
    ('on_time', I18n.t('sheet.onTime')),
    ('minutes5', I18n.t('sheet.early5')),
    ('minutes30', I18n.t('sheet.early30')),
    ('hour1', I18n.t('sheet.early1h')),
    ('day1', I18n.t('sheet.early1d')),
    ('days2', I18n.t('sheet.early2d')),
  ];

  /// 自定义重复编辑器状态(选「自定义」时展开)。
  late DateTime _rcStart = _initRcStart();
  late DateTime _rcEnd = _initRcEnd();
  late int _rcInterval = _initRcField('interval', 1);
  late String _rcType = _initRcField('type', 'week');
  late final Set<int> _rcWeekdays = _initRcSet('weekdays');
  late final Set<int> _rcMonthDays = _initRcSet('monthDays');

  DateTime _initRcStart() => _parseRcDate('startDate') ?? DateTime.now();
  DateTime _initRcEnd() =>
      _parseRcDate('endDate') ?? DateTime(DateTime.now().year, 12, 31, 23, 59);

  DateTime? _parseRcDate(String key) {
    final v = _initRcMap()?[key];
    if (v is! String) return null;
    return DateTime.tryParse(v);
  }

  T _initRcField<T>(String key, T fallback) {
    final v = _initRcMap()?[key];
    return v is T ? v : fallback;
  }

  Set<int> _initRcSet(String key) {
    final v = _initRcMap()?[key];
    if (v is! List) return <int>{};
    return v.whereType<num>().map((n) => n.toInt()).toSet();
  }

  Map? _rcCache;
  bool _rcCacheLoaded = false;

  /// 编辑模式的 repeat_config JSON(新建/解析失败 → null 走默认值)。
  Map? _initRcMap() {
    if (_rcCacheLoaded) return _rcCache;
    _rcCacheLoaded = true;
    final cfg = widget.initial?.repeatConfig ?? '';
    if (cfg.isEmpty) return _rcCache = null;
    try {
      return _rcCache = jsonDecode(cfg) as Map;
    } on FormatException {
      return _rcCache = null;
    }
  }

  late final TextEditingController _titleCtrl = TextEditingController(
    text: widget.initial?.title ?? '',
  );
  late final TextEditingController _tagsCtrl = TextEditingController(
    text: widget.initial?.tags.join(',') ?? '',
  );
  late final TextEditingController _descCtrl = TextEditingController(
    text: widget.initial?.description ?? '',
  );
  late String _project = _initialProject();

  /// 「无清单」下拉项(桌面默认 null project 同语义;内部以空串存储)。
  /// 「无清单」文案也走 getter(语言切换实时反映;2026-12-25)。
  static String get _noProject => I18n.t('sheet.noList');

  String _initialProject() {
    final init = widget.initial;
    final list = context.read<TaskProvider>().projects;
    if (init != null && list.any((p) => p.name == init.project)) {
      return init.project;
    }
    return ''; // 桌面同款:新建默认「无清单」
  }

  /// 项目列表从 provider 拉(扁平按 display_order)。每次 build 重新取值
  /// —— 拉新/删项目后从 ProjectManagerSheet 回来时会自动反映。
  List<PfProject> _projectList() => context.read<TaskProvider>().projects;
  late PfPriority _priority = widget.initial?.priority ?? PfPriority.medium;

  /// 到期日(含时分;null = 无)。桌面同语义:datetime 而非「今天/明天」标签。
  DateTime? _dueAt;

  /// 新建默认到期日(桌面 TasksPage `filter === "tomorrow" ? 明天 : 今天`):
  /// 「明天」视图 → 明天,其余视图(含手账等入口无视图)→ 今天;
  /// 时间部分取当前时刻(桌面展开「更多」才补时间,这里一并带上,视图
  /// 路由只看日期不受影响)。
  DateTime? _defaultDueAtForCreate() {
    if (widget.initial != null) return null; // 编辑模式走预填
    final now = DateTime.now();
    if (widget.sourceView == I18n.t('tasks.tomorrow')) {
      return DateTime(now.year, now.month, now.day + 1, now.hour, now.minute);
    }
    return DateTime(now.year, now.month, now.day, now.hour, now.minute);
  }

  late int _pomos = widget.initial != null && widget.initial!.estimatedPomos > 0
      ? widget.initial!.estimatedPomos
      : 1; // 桌面快速添加默认 1(TaskForm estimated>0?estimated:1);待办恒 1
  late int _duration =
      widget.initial != null && widget.initial!.pomodoroDuration > 0
      ? widget.initial!.pomodoroDuration
      : 25;
  late String _repeat = _coreToRepeatLabel(
    widget.initial != null ? widget.initial!.repeat : 'none',
  );
  late String _reminder = widget.initial?.reminder ?? 'none';

  @override
  void initState() {
    super.initState();
    // 编辑模式预填到期日;新建按所在视图默认(桌面 TasksPage 同款规则:
    // 「明天」视图默认明天,其余视图一律默认今天;时间取当前时刻)。
    _dueAt = widget.initial?.dueAt ?? _defaultDueAtForCreate();
    // 兜底:第一次进 sheet 时若 provider 还没 load 出项目列表,
    // 异步拉一次(常见于 demo → 真 DB 切换 或 首次冷启动)。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = context.read<TaskProvider>();
      if (p.projects.isEmpty) {
        p.reloadProjects().then((_) {
          if (!mounted) return;
          final list = _projectList();
          setState(() {
            if (!list.any((q) => q.name == _project)) {
              _project = ''; // 无清单(桌面同款默认)
            }
          });
        });
      }
    });
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _tagsCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  /// 当前 UI 选项 → core Repeat snake 名。
  String _repeatCore() => _repeatUiToCore[_repeat] ?? 'none';

  String get _reminderLabel => _reminderOptions
      .firstWhere(
        (o) => o.$1 == _reminder,
        orElse: () => _reminderOptions.first,
      )
      .$2;

  String _labelToReminder(String label) => _reminderOptions
      .firstWhere((o) => o.$2 == label, orElse: () => _reminderOptions.first)
      .$1;

  /// 到期日选择:先日期再时间(桌面 datetime-local 一步等价)。
  /// 未选过日期时默认今天;时间默认当前时刻(桌面同款默认)。
  Future<void> _pickDueAt() async {
    final now = DateTime.now();
    final base = _dueAt ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: base.hour, minute: base.minute),
    );
    if (time == null) return; // 只选了日期 → 保留原值不动
    if (!mounted) return;
    setState(() {
      _dueAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  /// CustomConfig JSON(camelCase 键,core serde 同构)。weekdays/monthDays
  /// 只在对应 type 下携带;interval 0-99(0 = 每 1)。
  String _rcJson() => jsonEncode({
    'interval': _rcInterval,
    'type': _rcType,
    'startDate': _rcFmt(_rcStart),
    'endDate': _rcFmt(_rcEnd),
    if (_rcType == 'week' && _rcWeekdays.isNotEmpty)
      'weekdays': _rcWeekdays.toList()..sort(),
    if (_rcType == 'month' && _rcMonthDays.isNotEmpty)
      'monthDays': _rcMonthDays.toList()..sort(),
  });

  /// 提交前校验(桌面 RepeatCustomDialog needPick 同规则)。
  /// 返回 null = 通过,否则返回错误文案。
  String? _rcValidate() {
    if (_rcType == 'week' && _rcWeekdays.isEmpty) {
      return I18n.t('sheet.errWeekdays');
    }
    if (_rcType == 'month' && _rcMonthDays.isEmpty) {
      return I18n.t('sheet.errMonthDays');
    }
    if (!_rcEnd.isAfter(_rcStart)) {
      return I18n.t('sheet.errEndBeforeStart');
    }
    return null;
  }

  /// 到期日 → 视图路由标签(今天/明天/后天/昨天/yyyy-mm-dd)。
  /// due_label 列降级为派生展示字段,真正语义在 dueAt。
  String _deriveDueLabel() {
    final d = _dueAt;
    if (d == null) return '';
    return dueDateToLabel(msToIso(d.millisecondsSinceEpoch));
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(I18n.t('sheet.errTitleRequired'))));
      return;
    }
    final tags = _tagsCtrl.text
        .split(RegExp(r'[,，]'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    // 桌面同款联动校验:设了提醒就必须有到期日(picker 出来的日期必然
    // 带时分,桌面「必须含时间」的校验在此天然满足)。
    if (_reminder != 'none' && _dueAt == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(I18n.t('sheet.errReminderNeedsDue'))),
      );
      return;
    }
    final isCustomRepeat = _repeatCore() == 'custom';
    if (isCustomRepeat) {
      final rcErr = _rcValidate();
      if (rcErr != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(rcErr)));
        return;
      }
    }
    final dueLabel = _deriveDueLabel();
    final repeatConfig = isCustomRepeat ? _rcJson() : '';
    final provider = context.read<TaskProvider>();
    final initial = widget.initial;
    if (initial == null) {
      final id = await provider.nextId();
      await provider.addTask(
        PfTask(
          id: id,
          title: title,
          description: _descCtrl.text.trim(),
          priority: _priority,
          project: _project,
          dueLabel: dueLabel,
          dueAt: _dueAt,
          reminder: _reminder,
          tags: tags,
          estimatedPomos: _pomos,
          pomodoroDuration: _duration,
          repeat: _repeatCore(),
          repeatConfig: repeatConfig,
        ),
      );
    } else {
      // copyWith 保留 id/syncMeta/completed/completedPomos(编辑不改完成态)。
      await provider.editTask(
        initial.copyWith(
          title: title,
          description: _descCtrl.text.trim(),
          priority: _priority,
          project: _project,
          dueLabel: dueLabel,
          dueAt: _dueAt,
          clearDueAt: _dueAt == null,
          reminder: _reminder,
          tags: tags,
          estimatedPomos: _pomos,
          pomodoroDuration: _duration,
          repeat: _repeatCore(),
          repeatConfig: repeatConfig,
        ),
      );
    }
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          initial == null
              ? I18n.t('sheet.createdAndListed')
              : I18n.t('sheet.savedChanges'),
        ),
      ),
    );
    // 桌面 checkRemindersNow 语义:新建/编辑已过提醒时间点的任务立刻弹,
    // 不用等 30s tick(引擎自带去重,重复调用安全)。
    unawaited(TaskReminderEngine.checkNow());
  }

  @override
  Widget build(BuildContext context) {
    // 终稿 P2 两段式:基础段 3 项必填(标题/到期日/优先级),
    // 其余 7 项收进默认折叠的「更多设置」;底部 80% 宽胶囊保存按钮。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._basicSection(),
        _moreSection(),
        const SizedBox(height: 6),
        Center(
          child: FractionallySizedBox(
            widthFactor: .8,
            child: _SaveButton(
              label: widget.initial == null
                  ? '保存'
                  : I18n.t('sheet.saveChanges'),
              onTap: _submit,
            ),
          ),
        ),
      ],
    );
  }

  /// 基础段(终稿 P2):标题 + 到期日 chips(今天/明天/本周/无/自定义)+
  /// 优先级(P0 高 / P1 中 / P2 低 / P3 无)。
  List<Widget> _basicSection() {
    return [
      PfFormField(
        label: I18n.t('sheet.titleField'),
        child: PfSheetTextField(
          controller: _titleCtrl,
          hint: '要做什么？',
          maxLength: 200, // core validate 同款上限
        ),
      ),
      PfFormField(
        label: I18n.t('sheet.dueDate'),
        child: _QuickDueChips(
          dueAt: _dueAt,
          onSelect: (d) => setState(() => _dueAt = d),
          onPickCustom: _pickDueAt,
        ),
      ),
      PfFormField(
        label: I18n.t('sheet.priority'),
        child: PfSegmented.soft(
          options: [
            (PfPriority.high, I18n.t('sheet.p0High')),
            (PfPriority.medium, I18n.t('sheet.p1Med')),
            (PfPriority.low, I18n.t('sheet.p2Low')),
            (PfPriority.none, I18n.t('sheet.p3None')),
          ],
          selected: _priority,
          onSelect: (v) => setState(() => _priority = v),
        ),
      ),
    ];
  }

  /// 更多设置(终稿 P2):默认折叠;收纳 描述/项目/提醒/预计番茄/
  /// 单番茄时长/重复/标签 共 7 项,全部可正常保存。
  Widget _moreSection() {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        title: Text(
          widget.isTodo
              ? I18n.t('sheet.moreSettings5')
              : I18n.t('sheet.moreSettings7'),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 4),
        initiallyExpanded: false,
        children: [
          PfFormField(
            label: I18n.t('sheet.noteOptional'),
            child: _MultilineField(
              controller: _descCtrl,
              hint: I18n.t('sheet.noteHint'),
              maxLength: 5000, // core validate 同款上限
            ),
          ),
          PfFormField(
            label: I18n.t('sheet.parentProject'),
            child: _DropdownField(
              value: _project.isEmpty ? _noProject : _project,
              options: [_noProject, ..._projectList().map((p) => p.name)],
              onChanged: (v) =>
                  setState(() => _project = v == _noProject ? '' : v),
              trailing: TextButton(
                onPressed: () {
                  showProjectManagerSheet(context);
                  if (!mounted) return;
                  // 兜底:Provider 状态变更由 listener 触发 rebuild,无需手动 setState
                  final list = _projectList();
                  setState(() {
                    // 重建:当前选中若已被删则回到「无清单」(桌面同款默认)
                    if (!list.any((p) => p.name == _project)) {
                      _project = '';
                    }
                  });
                },
                child: Text(
                  I18n.t('sheet.manage'),
                  style: TextStyle(fontSize: 13),
                ),
              ),
            ),
          ),
          PfFormField(
            label: I18n.t('sheet.reminder'),
            child: _DropdownField(
              value: _reminderLabel,
              options: [for (final o in _reminderOptions) o.$2],
              onChanged: (v) => setState(() => _reminder = _labelToReminder(v)),
            ),
          ),
          // 待办形态隐藏番茄两字段(2026-09-15 统一新建流):提交用
          // 默认值 1×25,桌面端字段照常显示默认
          if (!widget.isTodo)
            Row(
              children: [
                Expanded(
                  child: PfFormField(
                    label: I18n.t('sheet.estimatedPomodoros'),
                    child: _StepperField(
                      value: _pomos,
                      min: 1,
                      max: 99, // 桌面详情面板 1..99
                      onChanged: (v) => setState(() => _pomos = v),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: PfFormField(
                    label: I18n.t('sheet.pomodoroDuration'),
                    child: _StepperField(
                      value: _duration,
                      min: 5,
                      max: 60,
                      step: 5,
                      onChanged: (v) => setState(() => _duration = v),
                    ),
                  ),
                ),
              ],
            ),
          PfFormField(
            label: I18n.t('tasks.repeatFilter'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DropdownField(
                  value: _repeat,
                  options: _repeatOptions,
                  onChanged: (v) => setState(() => _repeat = v),
                ),
                if (_repeat == I18n.t('sheet.custom')) ...[
                  const SizedBox(height: 8),
                  _RepeatCustomEditor(
                    start: _rcStart,
                    end: _rcEnd,
                    interval: _rcInterval,
                    type: _rcType,
                    weekdays: _rcWeekdays,
                    monthDays: _rcMonthDays,
                    onStart: (d) => setState(() => _rcStart = d),
                    onEnd: (d) => setState(() => _rcEnd = d),
                    onInterval: (n) => setState(() => _rcInterval = n),
                    onType: (t) => setState(() => _rcType = t),
                    onToggleWeekday: (d) => setState(() {
                      if (_rcWeekdays.contains(d)) {
                        _rcWeekdays.remove(d);
                      } else {
                        _rcWeekdays.add(d);
                      }
                    }),
                    onToggleMonthDay: (d) => setState(() {
                      if (_rcMonthDays.contains(d)) {
                        _rcMonthDays.remove(d);
                      } else {
                        _rcMonthDays.add(d);
                      }
                    }),
                  ),
                ],
              ],
            ),
          ),
          PfFormField(
            label: I18n.t('sheet.tags'),
            child: PfSheetTextField(
              controller: _tagsCtrl,
              hint: I18n.t('sheet.tagsHint'),
            ),
          ),
        ],
      ),
    );
  }
}

/// 多行描述输入(surface-2 底,3 行高)。
class _MultilineField extends StatelessWidget {
  const _MultilineField({
    required this.controller,
    required this.hint,
    this.maxLength,
  });

  final TextEditingController controller;
  final String hint;

  /// 描述长度上限(core validate 同款 5000);非 null 自带计数器。
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextField(
      controller: controller,
      maxLines: 3,
      minLines: 2,
      maxLength: maxLength,
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 13, color: theme.pfMuted),
        isDense: true,
        filled: true,
        fillColor: theme.pfSurface2,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: theme.pfLine),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: theme.pfLine),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: theme.pfBrand),
        ),
      ),
    );
  }
}

// repeat:UI 选项 ↔ core Repeat snake 名(none/daily/weekdays/weekly/monthly/
// yearly/custom)。mobile 只存储与同步;实例生成是桌面 repeat 引擎职责。
// getter 而非 const:键含 I18n.t,语言切换需实时反映(2026-12-25)。
Map<String, String> get _repeatUiToCore => {
  I18n.t('tasks.noRepeat'): 'none',
  I18n.t('sheet.daily'): 'daily',
  I18n.t('sheet.workdays'): 'weekdays',
  I18n.t('sheet.weekly'): 'weekly',
  I18n.t('sheet.monthly'): 'monthly',
  I18n.t('sheet.yearly'): 'yearly',
  I18n.t('sheet.custom'): 'custom',
};
String _coreToRepeatLabel(String core) =>
    _repeatUiToCore.entries
        .where((e) => e.value == core)
        .map((e) => e.key)
        .firstOrNull ??
    I18n.t('tasks.noRepeat');

String _fmtDate(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

String _fmtTime(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.hour)}:${two(d.minute)}';
}

/// yyyy-MM-dd HH:mm(到期日展示)。
String _fmtDateTime(DateTime d) => '${_fmtDate(d)} ${_fmtTime(d)}';

/// yyyy-MM-ddTHH:mm(桌面 datetime-local 存进 CustomConfig 的格式)。
String _rcFmt(DateTime d) => '${_fmtDate(d)}T${_fmtTime(d)}';

/// 任务详情 Sheet(§5.3):kv 行 + 子任务清单(勾选/新增/删)+ 开始专注/
/// 编辑 + 删除(软删除,二次确认)。
void showTaskDetailSheet(BuildContext context, PfTask task) {
  final theme = Theme.of(context);
  pfSheet(
    context,
    title: I18n.t('sheet.taskDetail'),
    heightFactor: .72,
    body: (ctx) => _TaskDetailBody(task: task, theme: theme),
  );
}

class _TaskDetailBody extends StatefulWidget {
  const _TaskDetailBody({required this.task, required this.theme});

  final PfTask task;
  final ThemeData theme;

  @override
  State<_TaskDetailBody> createState() => _TaskDetailBodyState();
}

class _TaskDetailBodyState extends State<_TaskDetailBody> {
  List<PfSubTask>? _subtasks;
  final _subtaskCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSubtasks();
  }

  @override
  void dispose() {
    _subtaskCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSubtasks() async {
    final list = await context.read<TaskProvider>().subtasksFor(widget.task.id);
    if (mounted) setState(() => _subtasks = list);
  }

  Future<void> _addSubtask() async {
    final title = _subtaskCtrl.text.trim();
    if (title.isEmpty) return;
    _subtaskCtrl.clear();
    await context.read<TaskProvider>().addSubtask(widget.task.id, title);
    await _loadSubtasks();
  }

  /// 实例 → 所属模板查找(TaskProvider 内存列表;孤儿 → null,
  /// 不加 DB 兜底:删模板两端都级联删实例,孤儿只会来自同步竞态)。
  PfTask? _templateOf(PfTask task) {
    for (final t in context.read<TaskProvider>().tasks) {
      if (t.id == task.repeatParentId) return t;
    }
    return null;
  }

  /// 系列行:kv 样式,找到模板时整行可点(brand 色)→ 关当前
  /// sheet 再开模板详情;同时写入 NavProvider pendingLocateTaskId,
  /// 任务页消费后自动滚动定位到模板(2026-09-09)。
  Widget _seriesRow(BuildContext context, PfTask task, ThemeData theme) {
    final template = _templateOf(task);
    final row = _kv(
      I18n.t('sheet.partOfSeries'),
      template?.title ?? I18n.t('sheet.templateDeleted'),
      theme,
      color: template != null ? theme.pfBrand700 : theme.pfMuted,
    );
    if (template == null) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        // pop 前先取 provider 写入 intent(同文件 _confirm 注释教训:
        // pop 后 context 失效);任务页 IndexedStack 常驻,无需切 Tab。
        context.read<NavProvider>().locateTask(template.id);
        Navigator.pop(context);
        showTaskDetailSheet(context, template);
      },
      child: row,
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final theme = widget.theme;
    final subtasks = _subtasks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _kv(I18n.t('sheet.titleField'), task.title, theme),
        if (task.description.isNotEmpty)
          _kv(I18n.t('sheet.description'), task.description, theme),
        _kv(
          I18n.t('sheet.priority'),
          task.priority.label,
          theme,
          color: task.priority.dotColor(
            theme.colorScheme.error,
            theme.pfWarn,
            theme.pfLow,
            theme.pfNone,
          ),
        ),
        _kv(
          I18n.t('entity.project'),
          task.project.isEmpty ? I18n.t('sheet.noList') : task.project,
          theme,
        ),
        _kv(
          I18n.t('sheet.dueDate'),
          task.dueAtLabel.isNotEmpty ? task.dueAtLabel : I18n.t('sheet.none'),
          theme,
        ),
        _kv('番茄', '🍅 ${task.pomoLabel}', theme),
        _kv(I18n.t('sheet.reminder'), task.reminderLabel, theme),
        _kv(I18n.t('tasks.repeatFilter'), task.repeatLabel, theme),
        // 重复实例 → 所属系列行(2026-09-08):点击跳模板详情,解决
        // "实例淹没模板"问题;孤儿实例(模板被删)不可点。
        if (task.isRepeatInstance) _seriesRow(context, task, theme),
        const SizedBox(height: 12),
        // === 子任务清单(P1 实体化;随同步跨端)===
        _SubtaskSection(
          subtasks: subtasks,
          controller: _subtaskCtrl,
          onAdd: _addSubtask,
          onToggle: (s) async {
            await context.read<TaskProvider>().toggleSubtask(
              s.id,
              taskId: task.id,
            );
            await _loadSubtasks();
          },
          onDelete: (s) async {
            await context.read<TaskProvider>().deleteSubtask(
              s.id,
              taskId: task.id,
            );
            await _loadSubtasks();
          },
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: PfPrimaryButton(
                label: I18n.t('sheet.startFocus'),
                height: 50,
                onTap: () {
                  Navigator.pop(context);
                  context.read<TaskProvider>().setFocusTask(
                    task.id,
                    autoStart: true,
                  );
                  context.read<NavProvider>().select(0);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PfGhostButton(
                label: I18n.t('sheet.edit'),
                height: 50,
                onTap: () {
                  Navigator.pop(context);
                  showTaskCreateSheet(context, editTask: task);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _DeleteTaskButton(task: task),
      ],
    );
  }
}

/// 子任务区:勾选列表 + 新增输入行 + 行内删除。
class _SubtaskSection extends StatelessWidget {
  const _SubtaskSection({
    required this.subtasks,
    required this.controller,
    required this.onAdd,
    required this.onToggle,
    required this.onDelete,
  });

  final List<PfSubTask>? subtasks;
  final TextEditingController controller;
  final VoidCallback onAdd;
  final void Function(PfSubTask) onToggle;
  final void Function(PfSubTask) onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = subtasks;
    return Container(
      decoration: BoxDecoration(
        color: theme.pfSurface2,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: theme.pfLine),
      ),
      child: Column(
        children: [
          if (list == null)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else ...[
            for (final s in list)
              Row(
                children: [
                  GestureDetector(
                    onTap: () => onToggle(s),
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      width: 20,
                      height: 20,
                      margin: const EdgeInsets.only(left: 12),
                      decoration: BoxDecoration(
                        color: s.isCompleted
                            ? theme.colorScheme.tertiary
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: s.isCompleted
                              ? theme.colorScheme.tertiary
                              : theme.pfLine,
                          width: 2,
                        ),
                      ),
                      child: s.isCompleted
                          ? const Icon(
                              Icons.check,
                              size: 12,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        s.title,
                        style: TextStyle(
                          fontSize: 13.5,
                          decoration: s.isCompleted
                              ? TextDecoration.lineThrough
                              : null,
                          color: s.isCompleted
                              ? theme.pfMuted
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, size: 16, color: theme.pfMuted),
                    onPressed: () => onDelete(s),
                    tooltip: I18n.t('sheet.deleteSubtask'),
                  ),
                ],
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  Icon(Icons.add, size: 16, color: theme.pfBrand700),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      onSubmitted: (_) => onAdd(),
                      maxLength: 500, // core validate 子任务上限
                      style: const TextStyle(fontSize: 13.5),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: I18n.t('sheet.addSubtaskHint'),
                        hintStyle: TextStyle(
                          fontSize: 12.5,
                          color: theme.pfMuted,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onAdd,
                    child: Text(
                      I18n.t('sheet.add'),
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 通栏 danger 删除按钮 + 二次确认(软删除,多端同步收敛)。
class _DeleteTaskButton extends StatelessWidget {
  const _DeleteTaskButton({required this.task});

  final PfTask task;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: () => _confirm(context),
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 50,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: theme.colorScheme.error.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: theme.colorScheme.error.withValues(alpha: .35),
          ),
        ),
        child: Text(
          I18n.t('sheet.deleteTask'),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.error,
          ),
        ),
      ),
    );
  }

  Future<void> _confirm(BuildContext sheetContext) async {
    final theme = Theme.of(sheetContext);
    final ok = await showDialog<bool>(
      context: sheetContext,
      builder: (dialogContext) => AlertDialog(
        title: Text(I18n.t('sheet.deleteTask')),
        content: Text(
          I18n.t('sheet.deleteConfirm').replaceFirst('%s', task.title),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('取消', style: TextStyle(color: theme.pfMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              '删除',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!sheetContext.mounted) return;
    // 先取 provider 再关 sheet(pop 后 sheet 的 context 即失效,不能再 read)。
    final provider = sheetContext.read<TaskProvider>();
    Navigator.pop(sheetContext);
    await provider.deleteTask(task.id);
  }
}

Widget _kv(String k, String v, ThemeData theme, {Color? color}) {
  return Container(
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
    decoration: BoxDecoration(
      color: theme.pfSurface,
      border: Border(bottom: BorderSide(color: theme.pfLine)),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 84,
          child: Text(k, style: TextStyle(fontSize: 14, color: theme.pfMuted)),
        ),
        Expanded(
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: color ?? theme.colorScheme.onSurface,
            ),
          ),
        ),
      ],
    ),
  );
}

/// 下拉选择行(surface-2 底,右对齐当前值 + ▾)。
class _DropdownField extends StatelessWidget {
  const _DropdownField({
    required this.value,
    required this.options,
    required this.onChanged,
    this.trailing,
  });

  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopupMenuButton<String>(
      initialValue: value,
      onSelected: onChanged,
      constraints: const BoxConstraints(minWidth: 220),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      color: theme.pfSurface,
      itemBuilder: (_) => options.isEmpty
          // 空选项兜底:否则弹出零内容菜单,真机上形如一层点不开的
          // 透明蒙层(所属项目在 provider 未加载完时会短暂为空)。
          ? [
              PopupMenuItem(
                enabled: false,
                height: 44,
                child: Text(
                  I18n.t('sheet.noOptions'),
                  style: TextStyle(fontSize: 14),
                ),
              ),
            ]
          : [
              for (final o in options)
                PopupMenuItem(
                  value: o,
                  height: 44,
                  child: Text(
                    o,
                    style: TextStyle(
                      fontSize: 15,
                      color: o == value
                          ? theme.pfBrand
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                ),
            ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: theme.pfSurface2,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: theme.pfLine),
        ),
        child: Row(
          children: [
            Expanded(child: Text(value, style: const TextStyle(fontSize: 15))),
            ?trailing,
            Icon(Icons.expand_more, size: 20, color: theme.pfMuted),
          ],
        ),
      ),
    );
  }
}

/// 到期日快捷 chips(终稿 P2):今天 / 明天 / 本周 / 无 + 自定义(弹原
/// 「日期 → 时间」双 picker);下方小字回显当前值。
class _QuickDueChips extends StatelessWidget {
  const _QuickDueChips({
    required this.dueAt,
    required this.onSelect,
    required this.onPickCustom,
  });

  final DateTime? dueAt;

  /// chips 直选(无 = null)。
  final ValueChanged<DateTime?> onSelect;

  /// 「自定义」弹双 picker(结果经父级 setState 回流)。
  final VoidCallback onPickCustom;

  static DateTime _atDay(DateTime day, {int hour = 18, int minute = 0}) =>
      DateTime(day.year, day.month, day.day, hour, minute);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    // 本周 = 本周日(weekday 7)
    final sunday = today.add(Duration(days: 7 - now.weekday));

    bool sameDay(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;

    final d = dueAt;
    final isToday = d != null && sameDay(d, today);
    final isTomorrow = d != null && sameDay(d, tomorrow);
    final isThisWeek = d != null && sameDay(d, sunday);
    final isNone = d == null;
    final isCustom = d != null && !isToday && !isTomorrow && !isThisWeek;

    final options = <(String, bool, VoidCallback)>[
      (
        I18n.t('tasks.today'),
        isToday,
        () => onSelect(_atDay(today, hour: now.hour, minute: now.minute)),
      ),
      (
        I18n.t('tasks.tomorrow'),
        isTomorrow,
        () => onSelect(_atDay(tomorrow, hour: now.hour, minute: now.minute)),
      ),
      (I18n.t('tasks.thisWeek'), isThisWeek, () => onSelect(_atDay(sunday))),
      (I18n.t('sheet.none'), isNone, () => onSelect(null)),
      (I18n.t('sheet.custom'), isCustom, onPickCustom),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, active, onTap) in options)
              GestureDetector(
                onTap: onTap,
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: active ? theme.pfBrand50 : theme.pfSurface2,
                    borderRadius: BorderRadius.circular(PfRadii.pill),
                    border: Border.all(
                      color: active ? theme.pfBrand : theme.pfLine,
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: active ? theme.pfBrand700 : theme.pfMuted,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (d != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              I18n.t('sheet.current').replaceFirst('%s', _fmtDateTime(d)),
              style: TextStyle(fontSize: 12, color: theme.pfMuted),
            ),
          ),
      ],
    );
  }
}

/// 保存主按钮(终稿 P2):品牌色胶囊(99px 圆角),父级用 80% 宽居中。
class _SaveButton extends StatelessWidget {
  const _SaveButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: theme.pfBrand,
          borderRadius: BorderRadius.circular(PfRadii.pill),
          boxShadow: theme.pfBrandShadow,
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// 自定义重复规则编辑器(桌面 RepeatCustomDialog 的内联版):
/// 开始/结束(datetime)→ 频率 N + 类型(天/周/月/年)→ 周类型选星期几、
/// 月类型选每月几号。needPick 校验在 _submit(_rcValidate)统一做。
class _RepeatCustomEditor extends StatelessWidget {
  const _RepeatCustomEditor({
    required this.start,
    required this.end,
    required this.interval,
    required this.type,
    required this.weekdays,
    required this.monthDays,
    required this.onStart,
    required this.onEnd,
    required this.onInterval,
    required this.onType,
    required this.onToggleWeekday,
    required this.onToggleMonthDay,
  });

  final DateTime start;
  final DateTime end;
  final int interval; // 0-99(core 存储值;UI 展示「每 N」= interval+1)
  final String type; // day/week/month/year(core CustomConfig.type)
  final Set<int> weekdays; // 1=一 … 7=日
  final Set<int> monthDays; // 1-31
  final ValueChanged<DateTime> onStart;
  final ValueChanged<DateTime> onEnd;
  final ValueChanged<int> onInterval;
  final ValueChanged<String> onType;
  final ValueChanged<int> onToggleWeekday;
  final ValueChanged<int> onToggleMonthDay;

  static const _weekLabels = ['一', '二', '三', '四', '五', '六', '日'];
  static const _typeLabels = {
    'day': '天',
    'week': '周',
    'month': '月',
    'year': '年',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.pfSurface2,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: theme.pfLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RcDateTimeRow(
            label: I18n.t('sheet.start'),
            value: start,
            onPick: onStart,
          ),
          const SizedBox(height: 8),
          _RcDateTimeRow(label: I18n.t('sheet.end'), value: end, onPick: onEnd),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(I18n.t('sheet.every'), style: TextStyle(fontSize: 14)),
              const SizedBox(width: 8),
              Expanded(
                child: _StepperField(
                  value: interval + 1,
                  min: 1,
                  max: 100,
                  onChanged: (v) => onInterval(v - 1),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _typeLabels[type] ?? '周',
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ),
          const SizedBox(height: 10),
          PfSegmented.soft(
            options: const [
              ('day', '天'),
              ('week', '周'),
              ('month', '月'),
              ('year', '年'),
            ],
            selected: type,
            onSelect: onType,
          ),
          if (type == 'week') ...[
            const SizedBox(height: 10),
            _caption(I18n.t('sheet.weekdaysAtLeast1'), theme),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 1; i <= 7; i++)
                  _circle(
                    theme,
                    label: _weekLabels[i - 1],
                    on: weekdays.contains(i),
                    onTap: () => onToggleWeekday(i),
                  ),
              ],
            ),
          ],
          if (type == 'month') ...[
            const SizedBox(height: 10),
            _caption(I18n.t('sheet.monthDaysAtLeast1'), theme),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var d = 1; d <= 31; d++)
                  _dayChip(
                    theme,
                    day: d,
                    on: monthDays.contains(d),
                    onTap: () => onToggleMonthDay(d),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _caption(String text, ThemeData theme) =>
      Text(text, style: TextStyle(fontSize: 12, color: theme.pfMuted));

  Widget _circle(
    ThemeData theme, {
    required String label,
    required bool on,
    required VoidCallback onTap,
  }) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? theme.pfBrand : Colors.transparent,
        border: Border.all(color: on ? theme.pfBrand : theme.pfLine),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: on ? FontWeight.w700 : FontWeight.w400,
          color: on ? Colors.white : theme.colorScheme.onSurface,
        ),
      ),
    ),
  );

  Widget _dayChip(
    ThemeData theme, {
    required int day,
    required bool on,
    required VoidCallback onTap,
  }) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Container(
      width: 36,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        color: on ? theme.pfBrand : Colors.transparent,
        border: Border.all(color: on ? theme.pfBrand : theme.pfLine),
      ),
      child: Text(
        '$day',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: on ? FontWeight.w700 : FontWeight.w400,
          color: on ? Colors.white : theme.colorScheme.onSurface,
        ),
      ),
    ),
  );
}

/// 编辑器内的 datetime 行:label 左,值按钮右;点按弹「日期 → 时间」。
class _RcDateTimeRow extends StatelessWidget {
  const _RcDateTimeRow({
    required this.label,
    required this.value,
    required this.onPick,
  });

  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onPick;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: value,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 10),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: value.hour, minute: value.minute),
    );
    if (time == null || !context.mounted) return;
    onPick(DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(
            label,
            style: TextStyle(fontSize: 13, color: theme.pfMuted),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            onTap: () => _pick(context),
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: theme.pfSurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.pfLine),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _fmtDateTime(value),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  Icon(Icons.edit_calendar, size: 16, color: theme.pfMuted),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 步进器(- 值 +),surface-2 底。
class _StepperField extends StatelessWidget {
  const _StepperField({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
  });

  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.pfSurface2,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: theme.pfLine),
      ),
      child: Row(
        children: [
          _btn(
            Icons.remove,
            () => onChanged((value - step).clamp(min, max)),
            theme,
            value > min,
          ),
          Expanded(
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          _btn(
            Icons.add,
            () => onChanged((value + step).clamp(min, max)),
            theme,
            value < max,
          ),
        ],
      ),
    );
  }

  Widget _btn(
    IconData icon,
    VoidCallback onTap,
    ThemeData theme,
    bool enabled,
  ) {
    return IconButton(
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 18, color: enabled ? theme.pfBrand : theme.pfLine),
    );
  }
}
