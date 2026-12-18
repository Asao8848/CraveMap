import 'package:material_ui/material_ui.dart';

import '../core/amap_key_store.dart';
import '../core/theme.dart';

/// 第一次装好 app 后的引导：先亮品牌，再把高德 Key 填上；不填不放行。
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, required this.onSubmit});

  /// 校验通过后交给上层保存；抛错时页面留在原地并提示重试。
  final Future<void> Function(String key) onSubmit;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final TextEditingController _keyController = TextEditingController();
  final FocusNode _fieldFocus = FocusNode();
  bool _obscure = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _keyController.dispose();
    _fieldFocus.dispose();
    super.dispose();
  }

  void _onKeyChanged(String value) {
    if (_error == null) return;
    setState(() => _error = null);
  }

  Future<void> _submit() async {
    if (_saving) return;
    final normalized = normalizeAmapKey(_keyController.text);
    if (normalized.isEmpty) {
      setState(() => _error = '还差一把 Key，填上才能开吃。');
      _fieldFocus.requestFocus();
      return;
    }
    if (!looksLikeAmapAndroidKey(normalized)) {
      setState(() => _error = '这把 Key 的形状不对：应是 32 位字母或数字，再核对一下。');
      _fieldFocus.requestFocus();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSubmit(normalized);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '没能存到本机，再点一次试试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => FocusScope.of(context).unfocus(),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0xFFFFF0E1),
                AppColors.background,
                AppColors.background,
              ],
              stops: <double>[0, 0.42, 1],
            ),
          ),
          child: SafeArea(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final usableHeight = constraints.maxHeight > 58
                    ? constraints.maxHeight - 58
                    : 0.0;
                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(24, 30, 24, 28),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: usableHeight),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const _BrandLockup(),
                            const SizedBox(height: 26),
                            _buildSetupCard(context),
                            const SizedBox(height: 6),
                            const _KeyHelpPanel(),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSetupCard(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.border),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x143E2C23),
            blurRadius: 30,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 24,
                height: 24,
                decoration: const BoxDecoration(
                  color: AppColors.warmWash,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.map_outlined,
                  size: 15,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '第一次用，先把地图叫醒',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text('配好你的高德 Key', style: textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            '底图、定位和打点，都要一把自己的高德 Android Key。填这一次就好，只存在这台手机里。',
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
              fontSize: 14.5,
              height: 1.65,
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            key: const ValueKey<String>('onboarding-amap-key-field'),
            controller: _keyController,
            focusNode: _fieldFocus,
            enabled: !_saving,
            obscureText: _obscure,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: _onKeyChanged,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              letterSpacing: 0.6,
            ),
            decoration: warmInputDecoration(
              label: '高德 Android Key',
              hint: _obscure ? '粘贴你的 32 位 Key' : '32 位字母或数字',
              errorText: _error,
              suffixIcon: IconButton(
                key: const ValueKey<String>('onboarding-key-visibility'),
                tooltip: _obscure ? '显示 Key' : '藏起 Key',
                onPressed: _saving
                    ? null
                    : () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: AppColors.textSecondary,
                  size: 21,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey<String>('onboarding-amap-key-save'),
              onPressed: _saving ? null : _submit,
              style: warmFilledButtonStyle(),
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('配好了，开吃'),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(top: 1.5),
                child: Icon(
                  Icons.lock_outline_rounded,
                  size: 14,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '只存在本机。第一次打开地图前，还会单独问你同不同意高德隐私说明。',
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BrandLockup extends StatelessWidget {
  const _BrandLockup();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(25),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x38D97A4A),
                blurRadius: 24,
                offset: Offset(0, 9),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(25),
            child: Image.asset(
              'assets/branding/app_icon_master.png',
              width: 84,
              height: 84,
              fit: BoxFit.cover,
              cacheWidth: 252,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          '馋',
          style: TextStyle(
            fontFamily: kDisplayFont,
            fontSize: 38,
            height: 1.1,
            fontWeight: FontWeight.w400,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 5),
        const Padding(
          padding: EdgeInsets.only(left: 4),
          child: Text(
            '馋有回甘　席有余人',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: kDisplayFont,
              fontSize: 23,
              height: 1.3,
              fontWeight: FontWeight.w400,
              color: AppColors.primary,
              letterSpacing: 4,
            ),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          '只记自己吃过的店，和当时那口馋。',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontSize: 13,
            height: 1.5,
            color: AppColors.textSecondary,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }
}

class _KeyHelpPanel extends StatefulWidget {
  const _KeyHelpPanel();

  @override
  State<_KeyHelpPanel> createState() => _KeyHelpPanelState();
}

class _KeyHelpPanelState extends State<_KeyHelpPanel> {
  static const List<String> _steps = <String>[
    '去高德开放平台（lbs.amap.com）注册，完成个人开发者认证。',
    '控制台里创建应用，添加 Key，服务平台选「Android 平台」。',
    '绑定包名 com.linwan.food_map，SHA1 填你打包用的签名证书指纹（自己打的 debug 包，填 debug 签名的 SHA1）。',
    '把生成的 32 位 Key 复制回来，粘在上面。',
  ];

  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        TextButton.icon(
          key: const ValueKey<String>('onboarding-key-help-toggle'),
          onPressed: () => setState(() => _open = !_open),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.textSecondary,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            textStyle: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          icon: const Icon(
            Icons.help_outline_rounded,
            size: 18,
            color: AppColors.primary,
          ),
          label: Text(_open ? '收起申请步骤' : '还没有 Key？点这里看怎么拿'),
        ),
        if (_open)
          Container(
            key: const ValueKey<String>('onboarding-key-help'),
            width: double.infinity,
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            decoration: BoxDecoration(
              color: AppColors.warmWash,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var index = 0; index < _steps.length; index++) ...<Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        width: 21,
                        height: 21,
                        margin: const EdgeInsets.only(top: 1),
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${index + 1}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _steps[index],
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13.2,
                            height: 1.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (index != _steps.length - 1) const SizedBox(height: 12),
                ],
                const SizedBox(height: 14),
                const Text(
                  '只认「Android 平台」的 Key；Web 服务 Key 在地图上用不了。',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.2,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
