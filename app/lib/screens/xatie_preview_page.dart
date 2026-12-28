import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/dish_photo_store.dart';
import '../data/models.dart';
import '../xatie/xatie_gallery.dart';
import '../xatie/xatie_painter.dart';
import '../xatie/xatie_photo.dart';
import '../xatie/xatie_result.dart';
import '../xatie/xatie_service.dart';

/// 席帖预览：进来只出卡，存图和分享都由人点，不自动落相册也不自动外发。
class XatiePreviewPage extends StatefulWidget {
  const XatiePreviewPage({
    super.key,
    required this.shop,
    this.photoStore,
    this.photoSource,
    this.renderer,
    this.saver,
    this.sharer,
    this.now,
  });

  final Shop shop;
  final DishPhotoStore? photoStore;
  final XatiePhotoSource? photoSource;
  final XatieRenderer? renderer;
  final XatieGallerySaver? saver;
  final XatieSharer? sharer;
  final DateTime Function()? now;

  @override
  State<XatiePreviewPage> createState() => _XatiePreviewPageState();
}

class _XatiePreviewPageState extends State<XatiePreviewPage> {
  XatieService? _service;
  XatiePrepared? _prepared;
  XatieFailure? _failure;
  bool _loading = true;
  bool _saving = false;
  bool _sharing = false;
  String? _feedback;
  bool _feedbackIsError = false;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _service = _createService();
    _startPrepare(initial: true);
  }

  @override
  void didUpdateWidget(covariant XatiePreviewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        !identical(oldWidget.shop, widget.shop) ||
        !identical(oldWidget.photoStore, widget.photoStore) ||
        !identical(oldWidget.photoSource, widget.photoSource) ||
        !identical(oldWidget.renderer, widget.renderer) ||
        !identical(oldWidget.saver, widget.saver) ||
        !identical(oldWidget.sharer, widget.sharer) ||
        !identical(oldWidget.now, widget.now);
    if (!changed) return;
    _service = _createService();
    _saving = false;
    _sharing = false;
    _startPrepare();
  }

  @override
  void dispose() {
    _requestToken++;
    super.dispose();
  }

  XatieService _createService() {
    final XatiePhotoSource source;
    final injected = widget.photoSource;
    final store = widget.photoStore;
    if (injected != null) {
      source = injected;
    } else if (store is FileDishPhotoStore) {
      source = XatieFilePhotoSource(
        photosDirectory: store.photosDirectory.path,
      );
    } else {
      source = const XatieEmptyPhotoSource();
    }
    return XatieService(
      photoSource: source,
      renderer: widget.renderer,
      saver: widget.saver,
      sharer: widget.sharer,
      clock: widget.now,
    );
  }

  void _startPrepare({bool initial = false}) {
    final token = ++_requestToken;
    if (!initial) {
      setState(() {
        _loading = true;
        _prepared = null;
        _failure = null;
        _feedback = null;
        _feedbackIsError = false;
      });
    }
    _prepare(token);
  }

  Future<void> _prepare(int token) async {
    final service = _service;
    if (service == null) return;
    XatiePrepareResult result;
    try {
      result = await service.prepare(widget.shop);
    } catch (_) {
      result = const XatiePrepareFailed(
        XatieFailure(XatieFailureCode.renderFailed),
      );
    }
    if (!mounted || token != _requestToken) return;
    setState(() {
      _loading = false;
      switch (result) {
        case XatiePrepared():
          _prepared = result;
          _failure = null;
        case XatiePrepareFailed(:final failure):
          _prepared = null;
          _failure = failure;
      }
    });
  }

  Future<void> _save() async {
    final prepared = _prepared;
    final service = _service;
    if (prepared == null || service == null || _saving || _sharing) return;
    final token = _requestToken;
    setState(() {
      _saving = true;
      _feedback = null;
      _feedbackIsError = false;
    });
    XatieSaveOutcome outcome;
    try {
      outcome = await service.save(prepared);
    } catch (_) {
      outcome = const XatieSaveFailed(
        XatieFailure(XatieFailureCode.saveFailed),
      );
    }
    if (!mounted || token != _requestToken) return;
    setState(() {
      _saving = false;
      switch (outcome) {
        case XatieSaveSuccess():
          _feedback = '已存进相册。';
          _feedbackIsError = false;
        case XatieSaveFailed(:final failure):
          _feedback = failure.message;
          _feedbackIsError = true;
      }
    });
  }

  Future<void> _share() async {
    final prepared = _prepared;
    final service = _service;
    if (prepared == null || service == null || _saving || _sharing) return;
    final token = _requestToken;
    setState(() {
      _sharing = true;
      _feedback = null;
      _feedbackIsError = false;
    });
    XatieShareOutcome outcome;
    try {
      outcome = await service.share(prepared);
    } catch (_) {
      outcome = const XatieShareFailed(
        XatieFailure(XatieFailureCode.shareFailed),
      );
    }
    if (!mounted || token != _requestToken) return;
    setState(() {
      _sharing = false;
      switch (outcome) {
        case XatieShareSucceeded() || XatieShareCancelled():
          _feedback = null;
          _feedbackIsError = false;
        case XatieShareFailed(:final failure):
          _feedback = failure.message;
          _feedbackIsError = true;
      }
    });
  }

  Widget _buildPreview() {
    if (_loading) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          CircularProgressIndicator(color: AppColors.primary),
          SizedBox(height: 16),
          Text(
            '正在出帖…',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
          ),
        ],
      );
    }
    final prepared = _prepared;
    if (prepared != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Center(
          child: AspectRatio(
            aspectRatio: 3 / 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x263E2C23),
                    blurRadius: 22,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(
                  prepared.pngBytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
        ),
      );
    }
    final failure = _failure;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(
            Icons.error_outline_rounded,
            size: 42,
            color: AppColors.danger,
          ),
          const SizedBox(height: 12),
          Text(
            failure?.message ?? '这张席帖没画出来，请重试',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 15),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: 150,
            child: FilledButton.icon(
              key: const ValueKey<String>('xatie-retry-button'),
              onPressed: () => _startPrepare(),
              style: warmFilledButtonStyle(),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canAct = _prepared != null && !_saving && !_sharing;
    final feedback = _feedback;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text('留一帖'),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(child: Center(child: _buildPreview())),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
              child: SizedBox(
                height: 24,
                child: Center(
                  child: Text(
                    feedback ?? '',
                    key: const ValueKey<String>('xatie-feedback'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _feedbackIsError
                          ? AppColors.danger
                          : AppColors.secondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey<String>('xatie-save-button'),
                      onPressed: canAct ? _save : null,
                      style: warmFilledButtonStyle(),
                      icon: const Icon(Icons.download_rounded, size: 20),
                      label: const Text('存图'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('xatie-share-button'),
                      onPressed: canAct ? _share : null,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        disabledForegroundColor: const Color(0xFFC9B3A4),
                        minimumSize: const Size.fromHeight(56),
                        side: BorderSide(
                          color: canAct
                              ? AppColors.primary
                              : const Color(0xFFE7D3C5),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      icon: const Icon(Icons.ios_share_rounded, size: 20),
                      label: const Text('分享'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
