import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/project.dart';
import '../providers/task_provider.dart';
import '../theme/tokens.dart';
import '../widgets/pf_sheet.dart';
import '../i18n.dart';

/// 项目层级管理(P3):3 级嵌套 + display_order 排序 + 新建/编辑/删除 + 改父。
///
/// mobile 用 sheet 而非 page(对齐 task_create_sheet 形态);展示以 depth 决定
/// 缩进,默认只读 entry(长按弹操作菜单);桌面端是拖拽改父,mobile P0 用菜单。
void showProjectManagerSheet(BuildContext context) {
  pfSheet(
    context,
    title: I18n.t('pm.title'),
    heightFactor: .78,
    body: (ctx) => const _ProjectManagerBody(),
  );
}

class _ProjectManagerBody extends StatefulWidget {
  const _ProjectManagerBody();

  @override
  State<_ProjectManagerBody> createState() => _ProjectManagerBodyState();
}

class _ProjectManagerBodyState extends State<_ProjectManagerBody> {
  @override
  void initState() {
    super.initState();
    // 兜底刷新(防御 Provider 初始化时机差异)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<TaskProvider>().reloadProjects();
    });
  }

  Future<void> _editProject(PfProject? existing, {String? parentId}) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _EditProjectDialog(
        existing: existing,
        parentName: parentId == null || parentId.isEmpty
            ? null
            : context
                  .read<TaskProvider>()
                  .projects
                  .where((p) => p.id == parentId)
                  .map((p) => p.name)
                  .firstOrNull,
      ),
    );
    if (name == null || !mounted) return;
    final provider = context.read<TaskProvider>();
    await provider.upsertProject(
      id:
          existing?.id ??
          (parentId == null || parentId.isEmpty
              ? 'proj-${DateTime.now().millisecondsSinceEpoch}'
              : 'proj-$parentId-${DateTime.now().millisecondsSinceEpoch}'),
      name: name,
      parentId: parentId ?? existing?.parentId ?? '',
    );
  }

  Future<void> _confirmDelete(PfProject p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(I18n.t('pm.deleteProject')),
        content: Text(
          '${I18n.t('pm.deleteConfirm').replaceFirst('%s', p.name)}'
          '${I18n.t('pm.deleteBody')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<TaskProvider>().deleteProject(p.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final projects = context.watch<TaskProvider>().projects;
    final tree = buildProjectTree(projects);

    // 不用 Expanded/有界 ListView:pfSheet 的 body 在 SingleChildScrollView
    // (无界高度)里,顶层 Column 的 flex 子项会抛 unbounded 异常 →
    // sheet 内容渲染失败只剩蒙层(真机 Bug,同 tasks_page._pickSheet /
    // 设置页通知文案两例)。shrinkWrap + NeverScrollable 平铺交给外层滚。
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tree.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                I18n.t('pm.empty'),
                style: TextStyle(color: theme.pfMuted),
              ),
            ),
          )
        else
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            itemCount: tree.length,
            itemBuilder: (ctx, i) {
              final node = tree[i];
              // 同级邻位(I2 批:上移/下移可启用性)
              final siblings =
                  projects
                      .where((q) => q.parentId == node.project.parentId)
                      .toList()
                    ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
              final si = siblings.indexWhere((q) => q.id == node.project.id);
              return _ProjectRow(
                node: node,
                canMoveUp: si > 0,
                canMoveDown: si < siblings.length - 1,
                onEdit: () => _editProject(node.project),
                onAddChild: () => _editProject(null, parentId: node.project.id),
                onDelete: () => _confirmDelete(node.project),
                onReparent: () => _reparent(node.project),
                onMove: (up) => context.read<TaskProvider>().moveProject(
                  node.project.id,
                  up: up,
                ),
              );
            },
          ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  I18n.t('pm.longPressHint'),
                  style: TextStyle(fontSize: 12, color: theme.pfMuted),
                ),
              ),
              TextButton.icon(
                onPressed: () => _editProject(null),
                icon: const Icon(Icons.add, size: 16),
                label: Text(I18n.t('pm.newTop')),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _reparent(PfProject p) async {
    final projects = context.read<TaskProvider>().projects;
    // 不能选自己 / 自己的后代(避免循环)
    final descendants = _collectDescendants(p.id, projects);
    final selectable = projects
        .where((q) => q.id != p.id && !descendants.contains(q.id))
        .toList();
    final newParent = await showDialog<String?>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(I18n.t('pm.changeParent')),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Text(I18n.t('pm.setToTop')),
          ),
          for (final opt in selectable)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, opt.id),
              child: Text(
                I18n.t('pm.changeToChild').replaceFirst('%s', opt.name),
              ),
            ),
        ],
      ),
    );
    if (newParent == null || !mounted) return;
    // 重设 display_order 到目标父级末尾
    final siblings = projects.where((q) => q.parentId == newParent).length;
    await context.read<TaskProvider>().upsertProject(
      id: p.id,
      name: p.name,
      color: p.color,
      parentId: newParent,
    );
    // 单独再更新 display_order 因为 upsertProject 自动追加末尾
    // (上面 upsert 已重排,这里不再需要二次写)
    if (siblings > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(I18n.t('pm.parentChanged').replaceFirst('%s', p.name)),
        ),
      );
    }
  }

  Set<String> _collectDescendants(String rootId, List<PfProject> all) {
    final out = <String>{rootId};
    bool changed = true;
    while (changed) {
      changed = false;
      for (final p in all) {
        if (out.contains(p.parentId) && !out.contains(p.id)) {
          out.add(p.id);
          changed = true;
        }
      }
    }
    return out;
  }
}

class _ProjectRow extends StatelessWidget {
  const _ProjectRow({
    required this.node,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onEdit,
    required this.onAddChild,
    required this.onDelete,
    required this.onReparent,
    required this.onMove,
  });

  final PfProjectNode node;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onEdit;
  final VoidCallback onAddChild;
  final VoidCallback onDelete;
  final VoidCallback onReparent;
  final void Function(bool up) onMove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final depth = node.depth;
    final canHaveChildren = depth < 2; // maxDepth = 3,depth 2 是叶子
    return InkWell(
      onTap: onEdit,
      onLongPress: () => _showActions(context),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: EdgeInsets.fromLTRB(12.0 + depth * 20, 10, 8, 10),
        decoration: BoxDecoration(
          color: theme.pfSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.pfLine),
        ),
        child: Row(
          children: [
            Icon(
              depth == 0
                  ? Icons.folder_outlined
                  : Icons.subdirectory_arrow_right,
              size: 16,
              color: theme.pfMuted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                node.project.name,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (canHaveChildren)
              IconButton(
                onPressed: onAddChild,
                icon: Icon(Icons.add, size: 18, color: theme.pfBrand700),
                tooltip: I18n.t('pm.addChild'),
              ),
            IconButton(
              onPressed: onEdit,
              icon: Icon(Icons.edit, size: 16, color: theme.pfMuted),
              tooltip: I18n.t('pm.rename'),
            ),
          ],
        ),
      ),
    );
  }

  void _showActions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(I18n.t('pm.rename')),
              onTap: () {
                Navigator.pop(ctx);
                onEdit();
              },
            ),
            ListTile(
              leading: const Icon(Icons.account_tree_outlined),
              title: Text(I18n.t('pm.changeParent')),
              onTap: () {
                Navigator.pop(ctx);
                onReparent();
              },
            ),
            // 同级排序(桌面拖拽排序的移动端等价物;邻位不存在时置灰)
            ListTile(
              leading: const Icon(Icons.arrow_upward_outlined),
              title: Text(I18n.t('pm.moveUp')),
              enabled: canMoveUp,
              onTap: canMoveUp
                  ? () {
                      Navigator.pop(ctx);
                      onMove(true);
                    }
                  : null,
            ),
            ListTile(
              leading: const Icon(Icons.arrow_downward_outlined),
              title: Text(I18n.t('pm.moveDown')),
              enabled: canMoveDown,
              onTap: canMoveDown
                  ? () {
                      Navigator.pop(ctx);
                      onMove(false);
                    }
                  : null,
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('删除'),
              onTap: () {
                Navigator.pop(ctx);
                onDelete();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _EditProjectDialog extends StatefulWidget {
  const _EditProjectDialog({this.existing, this.parentName});

  final PfProject? existing;
  final String? parentName;

  @override
  State<_EditProjectDialog> createState() => _EditProjectDialogState();
}

class _EditProjectDialogState extends State<_EditProjectDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.existing?.name ?? '',
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null
            ? I18n.t('pm.newProject')
            : I18n.t('pm.renameProject'),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.parentName != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                I18n.t('pm.parentName')
                    .replaceFirst('%s', widget.parentName ?? ''),
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          TextField(
            controller: _ctrl,
            autofocus: true,
            maxLength: 200, // core validate 同款上限
            decoration: InputDecoration(hintText: I18n.t('pm.projectName')),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () {
            final v = _ctrl.text.trim();
            if (v.isNotEmpty) Navigator.pop(context, v);
          },
          child: Text(I18n.t('common.save')),
        ),
      ],
    );
  }
}
