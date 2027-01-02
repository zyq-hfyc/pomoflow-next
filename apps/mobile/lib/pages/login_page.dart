import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/agreement_api.dart';
import '../services/api_client.dart';
import '../services/consent_store.dart';
import '../theme/tokens.dart';
import '../widgets/pf_controls.dart';
import 'agreement_page.dart';
import 'forgot_password_page.dart';
import '../i18n.dart';

/// 登录/注册页(§4.5 认证区):
/// - 品牌 logo(渐变橙 64×64 r20 + 白字 P)+ 屏标题;
/// - seg2 两段(登录|注册,r14 选中品牌填充);
/// - 字段 50 高 r14 聚焦品牌边;邮箱注册带验证码 60s 倒计时;
/// - 微信扫码入口(占位,待资质 ADR-012);
/// - 顶部服务器地址配置(移动端特有,桌面端无)。
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  late final _tabCtrl = TabController(length: 2, vsync: this);
  final _serverCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _pass2Ctrl = TextEditingController();
  final _codeCtrl = TextEditingController();

  bool _obscurePass = true;
  bool _busy = false;
  String? _error;
  int _cooldown = 0;

  // 登录 Tab 内子模式(账密 / 邮箱);注册 Tab 内子模式(邮箱 / 账号)
  bool _emailMode = false;
  bool _regEmailMode = true;

  // === 协议勾选(合规批,与桌面 AuthCard 同语义)=========================
  // 清单为空/拉取失败 → 勾选行隐藏不阻塞登录(fail-open);勾选时记录
  // 版本到 ConsentStore,新版发布后 isPrivacyAccepted 比对失败自动复位。
  List<AgreementSummary> _agreeList = const [];
  bool _agreed = false;

  bool get _needConsent => _agreeList.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _serverCtrl.text = ApiClient.instance.baseUrl;
    unawaited(_refreshAgreements());
  }

  Future<void> _refreshAgreements() async {
    try {
      final list = await AgreementApi.fetchList();
      if (!mounted) return;
      setState(() {
        _agreeList = list;
      });
      final accepted = await ConsentStore.isPrivacyAccepted(list);
      if (!mounted) return;
      setState(() => _agreed = accepted);
    } catch (_) {
      // fail-open:保持空清单,勾选行不渲染
    }
  }

  /// 勾选/取消勾选:勾选 = 本地记录当前版本(与桌面 recordConsents 同)。
  void _toggleAgreed(bool? v) {
    setState(() => _agreed = v ?? false);
    if (v ?? false) {
      unawaited(ConsentStore.record(_agreeList));
    }
  }

  /// 微信式提交门(与桌面 AuthCard gate 同语义):未勾选点登录/注册 →
  /// 拦截对话框,「同意并继续」自动勾选并继续原提交,「不同意」丢弃。
  Future<void> _gate(Future<void> Function() run) async {
    if (!_needConsent || _agreed) {
      await run();
      return;
    }
    final agreedNow = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => _ConsentInterceptDialog(list: _agreeList),
    );
    if (agreedNow ?? false) {
      await ConsentStore.record(_agreeList);
      if (!mounted) return;
      setState(() => _agreed = true);
      await run();
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _serverCtrl.dispose();
    _userCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _pass2Ctrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveServer() async {
    final url = _serverCtrl.text.trim();
    if (url.isEmpty) {
      setState(() => _error = I18n.t('auth.errServerUrl'));
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      setState(() => _error = I18n.t('auth.errUrlScheme'));
      return;
    }
    await ApiClient.instance.setServerUrl(url);
    setState(() => _error = null);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(I18n.t('auth.serverSaved')),
          duration: Duration(seconds: 1),
        ),
      );
    }
  }

  Future<void> _doLogin(AuthProvider auth) async {
    if (_busy) return;
    final useEmail = _tabCtrl.index == 0 && _emailMode;
    final user = _userCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;
    if (useEmail
        ? email.isEmpty || pass.isEmpty
        : user.isEmpty || pass.isEmpty) {
      setState(() => _error = I18n.t('auth.errIncomplete'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (useEmail) {
        await auth.loginEmail(email, pass);
      } else {
        await auth.login(user, pass);
      }
      // 登录成功后补报同意留痕(尽力而为;注册路径 consent 随注册请求走)
      if (_needConsent) {
        unawaited(
          auth.reportConsent([
            for (final a in _agreeList)
              (agreementType: a.agreementType, version: a.version),
          ]),
        );
      }
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _doRegister(AuthProvider auth) async {
    if (_busy) return;
    final useEmail = _regEmailMode;
    final pass = _passCtrl.text;
    final pass2 = _pass2Ctrl.text;
    if (pass != pass2) {
      setState(() => _error = I18n.t('auth.errPasswordMismatch'));
      return;
    }
    if (pass.length < 8) {
      setState(() => _error = I18n.t('auth.errPasswordShort'));
      return;
    }
    if (useEmail && _emailCtrl.text.trim().isEmpty) {
      setState(() => _error = I18n.t('auth.errEmailEmpty'));
      return;
    }
    if (!useEmail && _userCtrl.text.trim().isEmpty) {
      setState(() => _error = I18n.t('auth.errUserEmpty'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final agreedItems = [
      for (final a in _agreeList)
        (agreementType: a.agreementType, version: a.version),
    ];
    try {
      if (useEmail) {
        await auth.registerEmail(
          _emailCtrl.text.trim(),
          _codeCtrl.text.trim(),
          pass,
          agreedAgreements: agreedItems,
        );
      } else {
        await auth.register(
          _userCtrl.text.trim(),
          pass,
          agreedAgreements: agreedItems,
        );
      }
      // 注册成功 = 服务端已留痕,本地版本记录跟上(下次免勾)
      unawaited(ConsentStore.record(_agreeList));
    } on ApiException catch (e) {
      setState(() => _error = e.message);
      // AGREEMENT_STALE(后管发了新版)→ 重拉清单复位勾选,提示重新同意。
      // code 来自 JSON 信封 error.code;username 注册路径服务端返回纯文本,
      // 机器码嵌在消息前缀("CODE: message"),contains 兜底两条路径。
      if (e.code == 'AGREEMENT_STALE' ||
          e.message.contains('AGREEMENT_STALE')) {
        unawaited(_refreshAgreements());
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    if (_busy || _cooldown > 0) return;
    final email = _emailCtrl.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = I18n.t('auth.errEmailFormat'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AuthProvider>().sendCode(email, 'register');
      setState(() => _cooldown = 60);
      _tick();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _tick() {
    Future.delayed(const Duration(seconds: 1), () {
      if (!mounted || _cooldown <= 0) return;
      setState(() => _cooldown--);
      if (_cooldown > 0) _tick();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.read<AuthProvider>();
    return Scaffold(
      backgroundColor: theme.pfBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _logo(),
                  const SizedBox(height: 14),
                  Text(
                    _tabCtrl.index == 0
                        ? I18n.t('auth.welcomeBack')
                        : I18n.t('auth.createAccount'),
                    textAlign: TextAlign.center,
                    style: PfType.screenTitle.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _tabCtrl.index == 0
                        ? I18n.t('auth.loginSubtitle')
                        : I18n.t('auth.registerSubtitle'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: theme.pfMuted),
                  ),
                  const SizedBox(height: 22),
                  PfSegmented.filled(
                    options: [
                      (0, I18n.t('auth.login')),
                      (1, I18n.t('auth.register')),
                    ],
                    selected: _tabCtrl.index,
                    onSelect: (i) {
                      _tabCtrl.index = i;
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: 18),
                  // managed 构建不渲染服务器地址行(2026-12-26 用户需求:
                  // 正式版不对客户暴露服务器信息;地址出厂烘焙无需展示)。
                  // 开发/测试版保持可配置(VM 地址自填)。
                  if (!ApiClient.kManagedBuild) _serverField(theme),
                  const SizedBox(height: 14),
                  if (_tabCtrl.index == 0) ..._buildLoginTab(auth),
                  if (_tabCtrl.index == 1) ..._buildRegisterTab(auth),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: theme.colorScheme.error,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 品牌 logo:V14 插画(与桌面端图标同源 assets/icon/app_icon.png)。
  /// 2026-12-25 用户对齐:V14 即正式品牌,此前的渐变橙白 P 为误用,已撤。
  Widget _logo() {
    return Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.asset(
          'assets/icon/app_icon.png',
          width: 64,
          height: 64,
          fit: BoxFit.cover,
          cacheWidth: 128,
        ),
      ),
    );
  }

  Widget _serverField(ThemeData theme) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: theme.pfSurface2,
        borderRadius: BorderRadius.circular(PfRadii.sm),
        border: Border.all(color: theme.pfLine),
      ),
      child: Row(
        children: [
          Icon(Icons.dns_outlined, size: 16, color: theme.pfMuted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _serverCtrl,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                hintText: I18n.t('auth.serverHint'),
                border: InputBorder.none,
                isDense: true,
                filled: false,
              ),
            ),
          ),
          GestureDetector(
            onTap: _saveServer,
            child: Text(
              I18n.t('common.save'),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: theme.pfBrand700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildLoginTab(AuthProvider auth) => [
    PfSegmented.filled(
      options: [
        (false, I18n.t('auth.tabAccount')),
        (true, I18n.t('auth.email')),
      ],
      selected: _emailMode,
      onSelect: (v) => setState(() => _emailMode = v),
      height: 42,
    ),
    const SizedBox(height: 14),
    if (!_emailMode)
      PfSheetTextField(controller: _userCtrl, hint: I18n.t('auth.username')),
    if (_emailMode)
      PfSheetTextField(
        controller: _emailCtrl,
        hint: I18n.t('auth.email'),
        keyboardType: TextInputType.emailAddress,
      ),
    const SizedBox(height: 13),
    PfSheetTextField(
      controller: _passCtrl,
      hint: I18n.t('auth.password'),
      obscure: _obscurePass,
      suffix: IconButton(
        icon: Icon(
          _obscurePass ? Icons.visibility_off : Icons.visibility,
          size: 18,
        ),
        onPressed: () => setState(() => _obscurePass = !_obscurePass),
      ),
    ),
    const SizedBox(height: 6),
    Align(
      alignment: Alignment.centerRight,
      child: TextButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ForgotPasswordPage()),
        ),
        child: Text(
          I18n.t('auth.forgotPassword'),
          style: const TextStyle(fontSize: 13),
        ),
      ),
    ),
    const SizedBox(height: 8),
    PfPrimaryButton(
      label: I18n.t('auth.login'),
      onTap: _busy ? null : () => unawaited(_gate(() => _doLogin(auth))),
    ),
    const SizedBox(height: 12),
    _agreeRow(),
    const SizedBox(height: 12),
    _wxButton(),
  ];

  List<Widget> _buildRegisterTab(AuthProvider auth) {
    final theme = Theme.of(context);
    return [
      PfSegmented.filled(
        options: [
          (true, I18n.t('auth.registerEmailTab')),
          (false, I18n.t('auth.registerAccountTab')),
        ],
        selected: _regEmailMode,
        onSelect: (v) => setState(() => _regEmailMode = v),
        height: 42,
      ),
      const SizedBox(height: 14),
      if (_regEmailMode) ...[
        PfSheetTextField(
          controller: _emailCtrl,
          hint: I18n.t('auth.email'),
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 13),
        Row(
          children: [
            Expanded(
              child: PfSheetTextField(
                controller: _codeCtrl,
                hint: I18n.t('auth.code'),
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _cooldown > 0 || _busy ? null : _sendCode,
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.pfSurface,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: theme.pfLine),
                ),
                child: Text(
                  _cooldown > 0 ? '${_cooldown}s' : I18n.t('auth.sendCode'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _cooldown > 0 ? theme.pfMuted : theme.pfBrand700,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 13),
      ],
      if (!_regEmailMode)
        PfSheetTextField(
          controller: _userCtrl,
          hint: I18n.t('auth.usernameHint'),
        ),
      const SizedBox(height: 13),
      PfSheetTextField(
        controller: _passCtrl,
        hint: I18n.t('auth.passwordHint'),
        obscure: _obscurePass,
        suffix: IconButton(
          icon: Icon(
            _obscurePass ? Icons.visibility_off : Icons.visibility,
            size: 18,
          ),
          onPressed: () => setState(() => _obscurePass = !_obscurePass),
        ),
      ),
      const SizedBox(height: 13),
      PfSheetTextField(
        controller: _pass2Ctrl,
        hint: I18n.t('auth.confirmPassword'),
        obscure: _obscurePass,
      ),
      const SizedBox(height: 16),
      PfPrimaryButton(
        label: I18n.t('auth.registerAndLogin'),
        onTap: _busy ? null : () => unawaited(_gate(() => _doRegister(auth))),
      ),
      const SizedBox(height: 12),
      _agreeRow(),
      const SizedBox(height: 12),
      _wxButton(),
    ];
  }

  /// 协议勾选行(微信式):「已阅读并同意《A》《B》」,协议名可点开全文。
  /// 清单为空(fail-open)不渲染。
  Widget _agreeRow() {
    if (!_needConsent) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 20,
          height: 20,
          child: Checkbox(value: _agreed, onChanged: _toggleAgreed),
        ),
        const SizedBox(width: 6),
        Text(
          I18n.t('agree.agreeLine'),
          style: TextStyle(fontSize: 12, color: theme.pfMuted),
        ),
        for (var i = 0; i < _agreeList.length; i++) ...[
          if (i > 0)
            Text(
              I18n.t('agree.and'),
              style: TextStyle(fontSize: 12, color: theme.pfMuted),
            ),
          Flexible(
            child: GestureDetector(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AgreementPage(
                    agreementType: _agreeList[i].agreementType,
                    title: _agreeList[i].titleIn(I18n.lang),
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  '《${_agreeList[i].title.isNotEmpty ? _agreeList[i].titleIn(I18n.lang) : AgreementApi.localTitle(_agreeList[i].agreementType)}》',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.pfBrand700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// 微信登录占位(.wx-btn):待资质,置灰提示。
  Widget _wxButton() {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: () => ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(I18n.t('auth.wechatPlanned')))),
      child: Container(
        height: 50,
        decoration: BoxDecoration(
          color: theme.pfSurface,
          borderRadius: BorderRadius.circular(PfRadii.sm),
          border: Border.all(color: theme.pfLine),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('💬', style: TextStyle(fontSize: 16)),
            const SizedBox(width: 9),
            Text(
              I18n.t('auth.wechatLogin'),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: theme.pfMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 未勾选协议时的拦截对话框(微信式):正文列出协议名(点开全文),
/// 「不同意」关闭返回,「同意并继续」回 true 让 [_LoginPageState._gate]
/// 自动勾选并继续原提交。barrierDismissible=false 强制二选一。
class _ConsentInterceptDialog extends StatelessWidget {
  const _ConsentInterceptDialog({required this.list});

  final List<AgreementSummary> list;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      backgroundColor: theme.pfSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        I18n.t('agree.dialogTitle'),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            I18n.t('agree.dialogBody'),
            style: TextStyle(fontSize: 13, color: theme.pfMuted, height: 1.5),
          ),
          const SizedBox(height: 8),
          for (final a in list)
            GestureDetector(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AgreementPage(
                    agreementType: a.agreementType,
                    title: a.titleIn(I18n.lang),
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  '《${a.title.isNotEmpty ? a.titleIn(I18n.lang) : AgreementApi.localTitle(a.agreementType)}》',
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.pfBrand700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
      actions: [
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(
                  I18n.t('agree.disagree'),
                  style: TextStyle(fontSize: 14, color: theme.pfMuted),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: theme.pfBrand,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  I18n.t('agree.agreeAndContinue'),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
