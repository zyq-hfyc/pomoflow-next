import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/task.dart';
import '../providers/task_provider.dart';
import '../theme/tokens.dart';
import '../widgets/pf_controls.dart';
import '../widgets/pf_sheet.dart';
import '../i18n.dart';

/// 随手记统一创建 Sheet(终稿 B2 `journal_create_sheet.dart`):
/// 四类(待办/小记/愿望/年度规划)chip 切换 + 标题 + 内容 + 标签。
void showJournalCreateSheet(BuildContext context) {
  pfSheet(
    context,
    title: I18n.t('jcreate.newJournal'),
    body: (ctx) => const JournalCreateForm(),
  );
}

/// 随手记创建表单(公开给统一新建流内嵌;独立入口走 [showJournalCreateSheet])。
/// [showKindChips] = false 时隐藏类型 chips(统一新建流的类型在入口选)。
class JournalCreateForm extends StatefulWidget {
  const JournalCreateForm({
    this.initialKind = JournalKind.note,
    this.showKindChips = true,
    super.key,
  });

  final JournalKind initialKind;
  final bool showKindChips;

  @override
  State<JournalCreateForm> createState() => _JournalCreateFormState();
}

class _JournalCreateFormState extends State<JournalCreateForm> {
  late JournalKind _kind = widget.initialKind;
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    final content = _bodyCtrl.text.trim();
    if (title.isEmpty && content.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(I18n.t('jcreate.errTitleOrContent'))),
      );
      return;
    }
    final tags = _tagsCtrl.text
        .split(RegExp(r'[,，]'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    final provider = context.read<TaskProvider>();
    final id = await provider.nextId();
    await provider.addJournal(
      PfJournal(
        id: id,
        kind: _kind,
        title: title,
        content: content,
        tags: tags,
      ),
    );
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          I18n.t('jcreate.kindSaved').replaceFirst('%s', _kind.label),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 类型选择:四类 chip(待办/小记/愿望/年度规划);统一新建流
        // 已在入口选过类型 → 隐藏(2026-09-15)
        if (widget.showKindChips)
          PfFormField(
            label: I18n.t('jcreate.type'),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in JournalKind.values)
                  GestureDetector(
                    onTap: () => setState(() => _kind = k),
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: _kind == k ? theme.pfBrand50 : theme.pfSurface2,
                        borderRadius: BorderRadius.circular(PfRadii.pill),
                        border: Border.all(
                          color: _kind == k ? theme.pfBrand : theme.pfLine,
                        ),
                      ),
                      child: Text(
                        '${k.emoji} ${k.label}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _kind == k ? theme.pfBrand700 : theme.pfMuted,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        PfFormField(
          label: I18n.t('sheet.titleField'),
          child: PfSheetTextField(
            controller: _titleCtrl,
            hint: I18n.t('jcreate.nameHint'),
            maxLength: 200, // core validate 同款上限
          ),
        ),
        PfFormField(
          label: I18n.t('jcreate.content'),
          child: PfSheetTextField(
            controller: _bodyCtrl,
            hint: I18n.t('jcreate.contentHint'),
            maxLines: 5,
            maxLength: 5000,
          ),
        ),
        PfFormField(
          label: I18n.t('sheet.tags'),
          child: PfSheetTextField(
            controller: _tagsCtrl,
            hint: I18n.t('sheet.tagsHint'),
          ),
        ),
        const SizedBox(height: 6),
        PfPrimaryButton(label: I18n.t('common.save'), onTap: _submit),
      ],
    );
  }
}
