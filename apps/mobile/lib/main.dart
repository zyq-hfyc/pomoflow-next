import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:workmanager/workmanager.dart';

import 'providers/auth_provider.dart';
import 'providers/conflict_provider.dart';
import 'providers/language_provider.dart';
import 'providers/nav_provider.dart';
import 'providers/notification_template_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/task_provider.dart';
import 'providers/theme_provider.dart';
import 'services/background_sync.dart';
import 'services/notification_service.dart';
import 'services/sync_client.dart';
import 'services/task_reminder_engine.dart';
import 'pages/login_page.dart';
import 'pages/home_page.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 本地通知初始化(P3c):web 短路,Android/iOS 建 channel。
  await NotificationService.initialize();
  // 后台自动同步(workmanager):native 平台初始化 + 按开关注册周期任务;
  // web 短路(SyncScheduler.apply 内部 kIsWeb 判断)。
  await _initBackgroundSync();
  // 启动时同步预热 sqflite(失败降级内存 demo);web 平台 `open()` 内部走 `kIsWeb` 走 demo
  final task = await _safeTaskProvider();
  // 计时/专注参数(SharedPreferences;失败回默认值,不阻断启动)。
  final settings = await _safeSettings();
  runApp(PomoFlowApp(taskProvider: task, settingsProvider: settings));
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
  });

  final TaskProvider taskProvider;
  final SettingsProvider settingsProvider;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()..initialize()),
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
                title: 'PomoFlow',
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
                home: _Root(),
              );
            },
          );
        },
      ),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  @override
  void initState() {
    super.initState();
    // 用户 2026-09-07 反馈:任务/休息结束无通知、任务提醒不到点。
    // 根因:Android 13+ 通知权限从未申请(原 `requestPermission` 只在
    // 「我的」铃铛按钮首次点按触发,用户没点过就一直没授权,系统通知
    // 静默失败)。启动后第一帧主动请求一次,iOS / Android 统一。
    // 用户拒绝不影响流程,后续还可在「我的」铃铛入口再开。
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (kIsWeb) return;
      final granted = await NotificationService.requestPermission();
      if (granted) {
        debugPrint('[notif] post-launch permission granted');
      } else {
        debugPrint('[notif] post-launch permission denied or unavailable');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.initialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return auth.isLoggedIn ? const HomePage() : const LoginPage();
  }
}
