import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:workmanager/workmanager.dart';

import 'i18n.dart';
import 'providers/auth_provider.dart';
import 'providers/conflict_provider.dart';
import 'providers/language_provider.dart';
import 'providers/nav_provider.dart';
import 'providers/notification_template_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/task_provider.dart';
import 'providers/theme_provider.dart';
import 'services/agreement_api.dart';
import 'services/api_client.dart';
import 'services/background_sync.dart';
import 'services/consent_store.dart';
import 'services/notification_service.dart';
import 'services/sync_client.dart';
import 'services/task_reminder_engine.dart';
import 'pages/login_page.dart';
import 'pages/home_page.dart';
import 'pages/privacy_gate_page.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 合规批(2027-01-02):通知 channel + 后台同步(workmanager,会触发
  // 联网任务)全部挪到 [ensurePostConsentServices],首启门同意后才初始化
  // —— 审核红线「用户同意隐私政策前不得初始化任何联网/采集能力」。
  // sqflite/SharedPreferences 是纯本地读取,保持原位不阻断启动。
  final consentAccepted = await ConsentStore.isPrivacyAccepted();
  if (consentAccepted) {
    await ensurePostConsentServices();
  }
  // 启动时同步预热 sqflite(失败降级内存 demo);web 平台 `open()` 内部走 `kIsWeb` 走 demo
  final task = await _safeTaskProvider();
  // 计时/专注参数(SharedPreferences;失败回默认值,不阻断启动)。
  final settings = await _safeSettings();
  runApp(
    PomoFlowApp(
      taskProvider: task,
      settingsProvider: settings,
      consentAccepted: consentAccepted,
    ),
  );
}

/// 同意后才能初始化的联网/推送能力(通知 channel + 后台同步)。
/// 幂等:main() 正常路径与首启门放行路径只执行一次。
bool _postConsentServicesDone = false;

Future<void> ensurePostConsentServices() async {
  if (_postConsentServicesDone) return;
  _postConsentServicesDone = true;
  // 本地通知初始化(P3c):web 短路,Android/iOS 建 channel。
  await NotificationService.initialize();
  // 后台自动同步(workmanager):native 平台初始化 + 按开关注册周期任务;
  // web 短路(SyncScheduler.apply 内部 kIsWeb 判断)。
  await _initBackgroundSync();
}

Future<SettingsProvider> _safeSettings() async {
  try {
    return await SettingsProvider.load();
  } on Exception catch (e) {
    // ignore: avoid_print
    print('SettingsProvider.load failed, using defaults: $e');
    return SettingsProvider.defaults(); // 二次失败用全默认值实例
  }
}

Future<void> _initBackgroundSync() async {
  if (kIsWeb) return; // workmanager 不支持 web
  try {
    await Workmanager().initialize(callbackDispatcher);
    await SyncScheduler.apply();
  } on Exception catch (e) {
    debugPrint('background sync init failed: $e');
  }
}

Future<TaskProvider> _safeTaskProvider() async {
  try {
    return await TaskProvider.open();
  } catch (e, st) {
    // ignore: avoid_print
    print('TaskProvider.open failed, falling back to demo: $e\n$st');
    return TaskProvider.demo();
  }
}

class PomoFlowApp extends StatelessWidget {
  const PomoFlowApp({
    super.key,
    required this.taskProvider,
    required this.settingsProvider,
    required this.consentAccepted,
  });

  final TaskProvider taskProvider;
  final SettingsProvider settingsProvider;

  /// main() 判定的隐私同意态:未同意时 AuthProvider.initialize 短路,
  /// 由 _Root 首启门放行后带 true 补跑(见 AuthProvider.initialize 注释)。
  final bool consentAccepted;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) =>
              AuthProvider()..initialize(consentAccepted: consentAccepted),
        ),
        ChangeNotifierProvider(create: (_) => ThemeProvider()..initialize()),
        // I6 批:中英双语(桌面 LanguageSetting 移动端等价)
        ChangeNotifierProvider(create: (_) => LanguageProvider()..initialize()),
        ChangeNotifierProvider(
          create: (_) => NotificationTemplateProvider()..initialize(),
        ),
        ChangeNotifierProvider(create: (_) => NavProvider()),
        // SQLite-backed data layer(P3d-Phase-1)。失败时 main 已降级 demo,
        // 这里直接 value 注入已 hydrate 的实例。
        ChangeNotifierProvider<TaskProvider>.value(value: taskProvider),
        ChangeNotifierProvider<SettingsProvider>.value(value: settingsProvider),
        // P2 冲突可视化:仅当 DB 可用时注册(demo 模式 db == null)。
        if (taskProvider.db != null)
          ChangeNotifierProvider<ConflictProvider>(
            create: (_) => ConflictProvider(taskProvider.db!)..refresh(),
          ),
      ],
      child: Builder(
        builder: (context) {
          // P3d-B-Phase-2:Provider 树就绪后,注入 SyncClient 依赖。
          // AuthProvider 必须先 .initialize() → 走 Builder 让其 rebuild 后再装。
          final auth = context.read<AuthProvider>();
          // P1:mutator markPending 需要设备/账号身份,与 SyncClient 同源注入。
          taskProvider.setSyncContext(
            deviceId: () => auth.deviceId,
            userId: () => auth.userId,
          );
          SyncClient.configure(
            db: () =>
                taskProvider.db ??
                (throw StateError('TaskProvider 是 demo 模式,db 不可用')),
            deviceId: () => auth.deviceId,
            userId: () => auth.userId,
          );
          // 提醒触发引擎(P3d):providers 就绪后注入并启动 30s 周期检查
          // (含启动补弹;resumed/专注结束/新建任务另有即时触发)。
          TaskReminderEngine.attach(
            taskProvider,
            context.read<NotificationTemplateProvider>(),
          );
          return Consumer<ThemeProvider>(
            builder: (context, theme, _) {
              // I6 批:语言切换跟随(zh/en),同时驱动内建控件本地化
              final lang = context.watch<LanguageProvider>().lang;
              return MaterialApp(
                // 品牌名跟随 app 语言(zh=时笺/en=PomoFlow);builder 已 watch
                // LanguageProvider,切换即 rebuild(启动器名走 Android 资源)
                title: I18n.t('app.name'),
                debugShowCheckedModeBanner: false,
                // 系统大字体钳制(2026-09-16 审计:maxScaleFactor 1.3 防爆版)
                builder: (context, child) => MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: child!,
                ),
                // 语言切换(I6 批):跟随 LanguageProvider,内建控件本地化
                // 已随 supportedLocales 备好;App 自身文案由 I18n.t() 消费。
                locale: Locale(lang),
                supportedLocales: const [Locale('zh'), Locale('en')],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                theme: buildAppTheme(),
                darkTheme: buildAppDarkTheme(),
                themeMode: theme.mode,
                // 语言切换实时生效的关键:home 不能 const —— const 子树会被
                // Flutter 常量优化跳过,MaterialApp rebuild 时整棵页面树不重建,
                // I18n.t 的文案全部停留在旧语言(真机:切 EN 后二级页中文残留,
                // 重启才生效;2026-12-26 修复)。路由页均为非 const 构造,无碍。
                home: _Root(consentAccepted: consentAccepted),
              );
            },
          );
        },
      ),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root({required this.consentAccepted});

  /// main() 判定的隐私同意态(透传 AuthProvider 初始化门)。
  final bool consentAccepted;

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  /// consent bootstrap(本地记录 + 服务端清单)是否完成。
  bool _gateResolved = false;

  /// 是否需要首启隐私门(未同意且服务端有已发布协议)。
  bool _gateRequired = false;

  @override
  void initState() {
    super.initState();
    _bootstrapConsent();
  }

  /// 首启门判定:未同意 → 拉公开协议清单;清单为空/拉取失败 → fail-open
  /// 本次启动跳过门(不写本地记录,下次启动重试;避免无服务端环境 App
  /// 不可用)。有清单 → [PrivacyGatePage]。
  Future<void> _bootstrapConsent() async {
    var required = !await ConsentStore.isPrivacyAccepted();
    if (required) {
      try {
        // 首启(consentAccepted=false)时 AuthProvider.initialize 短路,
        // ApiClient 尚未初始化 → baseUrl 为空 → fetchList 抛 noServer 被
        // 下面 catch 吞成 fail-open,首启门永远不弹(2027-01-02 web 目检
        // 抓出)。initialize() 纯本地读(SharedPreferences/secure storage),
        // 无联网,不违反「同意前零联网」红线;与 AuthProvider 内的调用幂等。
        await ApiClient.instance.initialize();
        final list = await AgreementApi.fetchList();
        required = list.isNotEmpty;
      } catch (_) {
        required = false; // fail-open
      }
    }
    if (!mounted) return;
    setState(() {
      _gateResolved = true;
      _gateRequired = required;
    });
    if (!required && !widget.consentAccepted) {
      // 未同意但 fail-open 放行:补跑联网服务初始化 + 登录态恢复
      // (AuthProvider.create 时已被 consentAccepted=false 短路)。
      unawaited(_afterConsent());
    }
  }

  /// 同意(或 fail-open 放行)后的初始化:联网服务 + 通知权限 + 登录态。
  Future<void> _afterConsent() async {
    await ensurePostConsentServices();
    // 用户 2026-09-07 反馈修复(通知权限首启请求):原在启动第一帧,
    // 合规批挪到同意后 —— 申请通知权限也属「同意前的能力初始化」红线。
    // 用户拒绝不影响流程,后续还可在「我的」铃铛入口再开。
    if (!kIsWeb) {
      final granted = await NotificationService.requestPermission();
      debugPrint(
        '[notif] post-consent permission '
        '${granted ? 'granted' : 'denied or unavailable'}',
      );
    }
    if (!mounted) return;
    unawaited(context.read<AuthProvider>().initialize(consentAccepted: true));
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!_gateResolved) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_gateRequired) {
      // 门分支不能等 auth.initialized:首启时 AuthProvider 被短路,要等
      // 门同意后的 _afterConsent 才置位 —— 等它就互相等,永远 spinner
      // (2027-01-02 与上方 ApiClient 初始化同一处死锁的另一半)。
      return PrivacyGatePage(
        onAccepted: () {
          setState(() => _gateRequired = false);
          unawaited(_afterConsent());
        },
      );
    }
    if (!auth.initialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return auth.isLoggedIn ? const HomePage() : const LoginPage();
  }
}
