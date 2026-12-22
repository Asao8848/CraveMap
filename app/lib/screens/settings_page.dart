import 'dart:async' show unawaited;

import 'package:material_ui/material_ui.dart';

import '../core/amap_key_store.dart';
import '../core/theme.dart';
import '../data/backup_file_gateway.dart';
import '../data/backup_service.dart';

enum _BackupAction { export, import }

/// 设置：备份与换机、更换高德地图 Key。两件事都只动本机。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.backupService,
    this.fileGateway,
    this.onChangeKey,
    this.onRestored,
  });

  /// 备份服务与系统文件面板；两个都在才显示「备份和换机」。
  final BackupService? backupService;
  final BackupFileGateway? fileGateway;

  /// 保存新 Key 并重建地图；为 null 时不显示换 Key 卡片。
  final Future<void> Function(String key)? onChangeKey;

  /// 导入替换成功后通知主界面刷新记录与图片缓存。
  final VoidCallback? onRestored;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final TextEditingController _keyController = TextEditingController();
  final FocusNode _fieldFocus = FocusNode();

  _BackupAction? _running;
  bool _obscureKey = true;
  bool _savingKey = false;
  String? _keyError;

  bool get _backupBusy => _running != null;

  @override
  void dispose() {
    _keyController.dispose();
    _fieldFocus.dispose();
    final service = widget.backupService;
    if (service != null) unawaited(service.discardPendingImport());
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------------
  // 备份导出 / 导入
  // ---------------------------------------------------------------------------

  String _suggestedBackupName(DateTime now) {
    String two(int value) => value.toString().padLeft(2, '0');
    final date = '${now.year}${two(now.month)}${two(now.day)}';
    final time = '${two(now.hour)}${two(now.minute)}';
    return '馋-备份-$date-$time.zip';
  }

  Future<void> _exportBackup() async {
    final service = widget.backupService;
    final gateway = widget.fileGateway;
    if (service == null || gateway == null || _backupBusy) return;
    setState(() => _running = _BackupAction.export);
    String? zipPath;
    try {
      zipPath = await service.createExportArchive();
      final saved = await gateway.saveBackupZip(
        sourcePath: zipPath,
        suggestedName: _suggestedBackupName(DateTime.now()),
      );
      if (!mounted) return;
      _showMessage(saved ? '备份存好了，收好这个文件。' : '没保存，备份没导出。');
    } on BackupException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('备份没打成，原记录没动。再试一次。');
    } finally {
      if (zipPath != null) {
        await BackupService.discardExportZip(zipPath);
      }
      if (mounted) setState(() => _running = null);
    }
  }

  Future<void> _importBackup() async {
    final service = widget.backupService;
    final gateway = widget.fileGateway;
    if (service == null || gateway == null || _backupBusy) return;
    setState(() => _running = _BackupAction.import);
    BackupPreview? preview;
    try {
      final zipPath = await gateway.pickBackupZip();
      if (zipPath == null) return;
      preview = await service.stageImport(zipPath);
      if (!mounted) return;
      final confirmed = await _confirmImport(preview);
      if (confirmed != true) return;
      await service.commitImport(preview);
      preview = null;
      widget.onRestored?.call();
      _showMessage('导入好了，现在是包里的记录。');
    } on BackupException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('导入没成，现有记录没动。');
    } finally {
      final staged = preview;
      if (staged != null) {
        await service.discardImport(staged);
      }
      if (mounted) setState(() => _running = null);
    }
  }

  Future<bool?> _confirmImport(BackupPreview preview) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppColors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          '用这个备份包覆盖？',
          style: Theme.of(dialogContext).textTheme.titleLarge,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '将导入 ${preview.shopCount} 家店、${preview.dishCount} 道菜、'
              '${preview.photoCount} 张照片。',
              key: const ValueKey<String>('import-preview-counts'),
              style: Theme.of(dialogContext).textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '现有的店铺、菜品和照片会被包里的内容替换；替换前会把旧库在本机留一份。',
              style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('import-cancel-button'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey<String>('import-confirm-button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: warmFilledButtonStyle().copyWith(
              minimumSize: const WidgetStatePropertyAll<Size>(
                Size(0, 46),
              ),
              padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
                EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              ),
              shape: const WidgetStatePropertyAll<OutlinedBorder>(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(14)),
                ),
              ),
            ),
            child: const Text('覆盖并导入'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 更换高德 Key
  // ---------------------------------------------------------------------------

  void _onKeyChanged(String value) {
    if (_keyError == null) return;
    setState(() => _keyError = null);
  }

  Future<void> _saveKey() async {
    final onChangeKey = widget.onChangeKey;
    if (onChangeKey == null || _savingKey) return;
    final normalized = normalizeAmapKey(_keyController.text);
    if (normalized.isEmpty) {
      setState(() => _keyError = '还差一把 Key，填上才能开吃。');
      _fieldFocus.requestFocus();
      return;
    }
    if (!looksLikeAmapAndroidKey(normalized)) {
      setState(() => _keyError = '这把 Key 的形状不对：应是 32 位字母或数字，再核对一下。');
      _fieldFocus.requestFocus();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _savingKey = true;
      _keyError = null;
    });
    try {
      await onChangeKey(normalized);
      if (!mounted) return;
      _keyController.clear();
      setState(() => _savingKey = false);
      _showMessage('换好了，地图会用新的 Key。');
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savingKey = false;
        _keyError = '没能存到本机，再点一次试试。';
      });
    }
  }

  // ---------------------------------------------------------------------------
  // 界面
  // ---------------------------------------------------------------------------

  Widget _buildCard({
    required IconData icon,
    required String title,
    required String description,
    required List<Widget> children,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.warmWash,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 19, color: AppColors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            description,
            style: textTheme.bodySmall?.copyWith(fontSize: 13.5, height: 1.6),
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }

  Widget _buildBackupCard() {
    final exporting = _running == _BackupAction.export;
    final importing = _running == _BackupAction.import;
    return _buildCard(
      icon: Icons.inventory_2_outlined,
      title: '备份和换机',
      description: '把店、菜和照片打成一个备份包，包里含真实位置。只存到你选的本机位置，不上传服务器。换手机时选这个包导入就行。',
      children: <Widget>[
        FilledButton(
          key: const ValueKey<String>('settings-export-backup'),
          onPressed: _backupBusy ? null : _exportBackup,
          style: warmFilledButtonStyle(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (exporting)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              else
                const Icon(Icons.file_upload_outlined, size: 19),
              const SizedBox(width: 8),
              Text(exporting ? '正在打包…' : '导出备份'),
            ],
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          key: const ValueKey<String>('settings-import-backup'),
          onPressed: _backupBusy ? null : _importBackup,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            disabledForegroundColor: AppColors.textSecondary,
            minimumSize: const Size.fromHeight(52),
            side: const BorderSide(color: AppColors.border, width: 1.2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (importing)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: AppColors.primary,
                  ),
                )
              else
                const Icon(Icons.settings_backup_restore_outlined, size: 19),
              const SizedBox(width: 8),
              Text(importing ? '正在读备份包…' : '从备份包导入'),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          '导入会先检查整包，让你确认会进来多少店、菜和照片；确认之后才替换。',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12.5,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildKeyCard() {
    return _buildCard(
      icon: Icons.key_outlined,
      title: '高德地图 Key',
      description: '换一把新的 Android Key。只存在这台手机的应用里，不写日志，也不进备份包；店、菜和照片不受影响。',
      children: <Widget>[
        TextField(
          key: const ValueKey<String>('settings-amap-key-field'),
          controller: _keyController,
          focusNode: _fieldFocus,
          enabled: !_savingKey,
          obscureText: _obscureKey,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: _onKeyChanged,
          onSubmitted: (_) => _saveKey(),
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 15.5,
            letterSpacing: 0.4,
          ),
          decoration: warmInputDecoration(
            label: '新的高德 Android Key',
            hint: _obscureKey ? '粘贴新的 32 位 Key' : '32 位字母或数字',
            errorText: _keyError,
            suffixIcon: IconButton(
              key: const ValueKey<String>('settings-key-visibility'),
              tooltip: _obscureKey ? '显示' : '隐藏',
              onPressed: _savingKey
                  ? null
                  : () => setState(() => _obscureKey = !_obscureKey),
              icon: Icon(
                _obscureKey
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                color: AppColors.textSecondary,
                size: 20,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(
          key: const ValueKey<String>('settings-amap-key-save'),
          onPressed: _savingKey ? null : _saveKey,
          style: warmFilledButtonStyle(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (_savingKey)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              else
                const Icon(Icons.sync_alt_rounded, size: 20),
              const SizedBox(width: 8),
              Text(_savingKey ? '正在保存…' : '保存并更换'),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final showBackup =
        widget.backupService != null && widget.fileGateway != null;
    final showKey = widget.onChangeKey != null;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: AppColors.textPrimary,
        title: Text('设置', style: Theme.of(context).textTheme.titleLarge),
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => FocusScope.of(context).unfocus(),
        child: SafeArea(
          top: false,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
            children: <Widget>[
              if (showKey) _buildKeyCard(),
              if (showKey && showBackup) const SizedBox(height: 14),
              if (showBackup) _buildBackupCard(),
              if (!showKey && !showBackup)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Center(
                    child: Text(
                      '这里暂时没有可以改的设置。',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
