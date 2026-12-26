import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../i18n.dart';

/// 帮助与反馈页:用户手册 / 常见问题 / 联系我们 三段。
/// 内容对齐桌面端 HelpPage(共享语义而非共享代码)——手册与 FAQ 按
/// 移动端实际交互改写,联系方式与反馈格式照搬桌面。
class HelpPage extends StatelessWidget {
  const HelpPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: theme.pfBg,
        appBar: AppBar(
          backgroundColor: theme.pfBg,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: true,
          automaticallyImplyLeading: false,
          title: Text(
            I18n.t('me.helpFeedback'),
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
          bottom: TabBar(
            labelColor: theme.pfBrand700,
            unselectedLabelColor: theme.pfMuted,
            indicatorColor: theme.pfBrand700,
            tabs: [
              Tab(text: I18n.t('help.userManual')),
              Tab(text: I18n.t('help.faq')),
              Tab(text: I18n.t('help.contactUs')),
            ],
          ),
        ),
        body: const TabBarView(
          children: [_ManualTab(), _FaqTab(), _ContactTab()],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 数据(手册与 FAQ 按移动端实际功能编写;联系方式对齐桌面端 HelpPage)
// ---------------------------------------------------------------------------

class _ManualSection {
  const _ManualSection(this.title, this.items);

  final String title;
  final List<String> items;
}

List<_ManualSection> _kManual = [
  _ManualSection(I18n.t('help.tabPomodoro'), [
    I18n.t('help.pom1'),
    I18n.t('help.pom2'),
    I18n.t('help.pom3'),
    I18n.t('help.pom4'),
    I18n.t('help.pom5'),
  ]),
  _ManualSection(I18n.t('help.tabTasks'), [
    I18n.t('help.task1'),
    I18n.t('help.task2'),
    I18n.t('help.task3'),
    I18n.t('help.task4'),
    I18n.t('help.task5'),
    I18n.t('help.task6'),
    I18n.t('help.task7'),
  ]),
  _ManualSection(I18n.t('help.tabNotifications'), [
    I18n.t('help.notif1'),
    I18n.t('help.notif2'),
    I18n.t('help.notif3'),
    I18n.t('help.notif4'),
  ]),
  _ManualSection(I18n.t('help.tabRepeats'), [
    I18n.t('help.repeat1'),
    I18n.t('help.repeat2'),
    I18n.t('help.repeat3'),
  ]),
  _ManualSection(I18n.t('help.tabJournal'), [
    I18n.t('help.journal1'),
    I18n.t('help.journal2'),
    I18n.t('help.journal3'),
    I18n.t('help.journal4'),
    I18n.t('help.journal5'),
    I18n.t('help.journal6'),
  ]),
  _ManualSection(I18n.t('tasks.tabStats'), [
    I18n.t('help.stats1'),
    I18n.t('help.stats2'),
    I18n.t('help.stats3'),
    I18n.t('help.stats4'),
  ]),
  _ManualSection(I18n.t('help.tabAccountSync'), [
    I18n.t('help.account1'),
    I18n.t('help.account2'),
    I18n.t('help.account3'),
    I18n.t('help.account4'),
    I18n.t('help.account5'),
    I18n.t('help.account6'),
  ]),
  _ManualSection(I18n.t('help.tabSettings'), [
    I18n.t('help.settings1'),
    I18n.t('help.settings2'),
    I18n.t('help.settings3'),
  ]),
];

class _FaqItem {
  const _FaqItem(this.q, this.a);

  final String q;
  final String a;
}

List<_FaqItem> _kFaq = [
  _FaqItem(I18n.t('help.faqQ1'), I18n.t('help.faqA1')),
  _FaqItem(I18n.t('help.faqQ2'), I18n.t('help.faqA2')),
  _FaqItem(I18n.t('help.faqQ3'), I18n.t('help.faqA3')),
  _FaqItem(I18n.t('help.faqQ4'), I18n.t('help.faqA4')),
  _FaqItem(I18n.t('help.faqQ5'), I18n.t('help.faqA5')),
  _FaqItem(I18n.t('help.faqQ6'), I18n.t('help.faqA6')),
  _FaqItem(I18n.t('help.faqQ7'), I18n.t('help.faqA7a') + I18n.t('help.faqA7b')),
  _FaqItem(I18n.t('help.faqQ8'), I18n.t('help.faqA8')),
  _FaqItem(I18n.t('help.faqQ9'), I18n.t('help.faqA9')),
  _FaqItem(I18n.t('help.faqQ10'), I18n.t('help.faqA10')),
  _FaqItem(I18n.t('help.faqQ11'), I18n.t('help.faqA11')),
];

// ---------------------------------------------------------------------------
// 三个 Tab
// ---------------------------------------------------------------------------

class _ManualTab extends StatelessWidget {
  const _ManualTab();

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      itemCount: _kManual.length,
      itemBuilder: (context, i) {
        final sec = _kManual[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _HelpCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sec.title,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                for (final item in sec.items) ...[
                  _BulletRow(text: item),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FaqTab extends StatelessWidget {
  const _FaqTab();

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      itemCount: _kFaq.length,
      itemBuilder: (context, i) {
        final faq = _kFaq[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _HelpCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Q:${faq.q}',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  faq.a,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Theme.of(context).pfMuted,
                    height: 1.55,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ContactTab extends StatelessWidget {
  const _ContactTab();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        _HelpCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                I18n.t('help.contactUs'),
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 6),
              Text(
                I18n.t('help.contactLead'),
                style: TextStyle(fontSize: 13.5, color: theme.pfMuted),
              ),
              SizedBox(height: 12),
              _KvRow(label: I18n.t('auth.email'), value: '522988349@qq.com'),
              _KvRow(label: I18n.t('help.phone'), value: '18688994926'),
              _KvRow(
                label: I18n.t('help.workHours'),
                value: I18n.t('help.workHoursValue'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _HelpCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                I18n.t('help.feedbackTitle'),
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                I18n.t('help.feedbackBody'),
                style: TextStyle(fontSize: 13.5, color: theme.pfMuted),
              ),
              const SizedBox(height: 12),
              Text(
                I18n.t('help.subjectFormat'),
                style: TextStyle(fontSize: 12.5, color: theme.pfMuted),
              ),
              const SizedBox(height: 4),
              _MonoBox(text: I18n.t('help.subjectExample1')),
              const SizedBox(height: 2),
              Text(
                I18n.t('help.subjectExampleNote'),
                style: TextStyle(fontSize: 11.5, color: theme.pfMuted),
              ),
              const SizedBox(height: 10),
              Text(
                I18n.t('help.bodyShouldInclude'),
                style: TextStyle(fontSize: 12.5, color: theme.pfMuted),
              ),
              const SizedBox(height: 6),
              _BulletRow(text: I18n.t('help.bodyDesc')),
              const SizedBox(height: 6),
              _BulletRow(text: I18n.t('help.bodyContact')),
              const SizedBox(height: 6),
              _BulletRow(text: I18n.t('help.bodySteps')),
              SizedBox(height: 10),
              Text(
                I18n.t('help.example'),
                style: TextStyle(fontSize: 12.5, color: theme.pfMuted),
              ),
              SizedBox(height: 4),
              _MonoBox(
                text:
                    I18n.t('help.subjectExample2') +
                    I18n.t('help.exampleBody1') +
                    I18n.t('help.exampleBody2') +
                    I18n.t('help.exampleContact'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 共享小部件
// ---------------------------------------------------------------------------

/// 内容卡:与 settings_page._Card 同语言(surface + line 边 + 阴影)。
class _HelpCard extends StatelessWidget {
  const _HelpCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.pfSurface,
        borderRadius: BorderRadius.circular(PfRadii.lg),
        border: Border.all(color: theme.pfLine),
        boxShadow: theme.pfShadowSm,
      ),
      child: child,
    );
  }
}

class _BulletRow extends StatelessWidget {
  const _BulletRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6.5),
          child: Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: theme.pfBrand700,
              shape: BoxShape.circle,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              color: theme.pfMuted,
              height: 1.55,
            ),
          ),
        ),
      ],
    );
  }
}

class _KvRow extends StatelessWidget {
  const _KvRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: theme.pfMuted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13.5, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonoBox extends StatelessWidget {
  const _MonoBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.pfBg,
        borderRadius: BorderRadius.circular(PfRadii.sm),
        border: Border.all(color: theme.pfLine),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, height: 1.5, color: theme.pfMuted),
      ),
    );
  }
}
