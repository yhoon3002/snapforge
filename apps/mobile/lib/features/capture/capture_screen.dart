import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/card_gen_service.dart';
import '../../data/models/game_models.dart';
import 'card_reveal_screen.dart';
import 'frame_capture.dart';

class CaptureScreen extends StatefulWidget {
  const CaptureScreen({super.key});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _noCamera = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _noCamera = true);
        return;
      }
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller =
          CameraController(back, ResolutionPreset.high, enableAudio: false);
      await controller.initialize();
      if (!mounted) return;
      setState(() => _controller = controller);
    } catch (_) {
      if (mounted) setState(() => _noCamera = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      c.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _busy) {
      if (_noCamera) {
        _showError('카메라가 필요해요 — 실기기에서 촬영해 주세요');
      }
      return;
    }
    setState(() => _busy = true); // 셔터 스피너 = "제작 중…"
    try {
      final bytes = await _grabFrameJpeg(c); // 무음(스트림 프레임)
      final owned = await generateCardFromPhoto(bytes);
      if (!mounted) return;
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => CardRevealScreen(
          card: _revealedFromOwned(owned),
          generated: owned,
        ),
      ));
    } catch (e) {
      _showError('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 무음 캡처: 프리뷰 스트림에서 현재 프레임 1장을 잡아 JPEG로. takePicture 셔터음 회피.
  /// 첫 프레임 5초 타임아웃 + finally로 항상 스트림 정지(무한 대기·스트림 누수 방지).
  Future<Uint8List> _grabFrameJpeg(CameraController c) async {
    final completer = Completer<CameraImage>();
    await c.startImageStream((image) {
      if (!completer.isCompleted) completer.complete(image);
    });
    try {
      final frame =
          await completer.future.timeout(const Duration(seconds: 5));
      return await cameraFrameToJpeg(frame);
    } finally {
      await c.stopImageStream(); // 타임아웃·변환 예외 포함 어떤 경로에서도 정지
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('생성 실패: $msg')));
  }

  RevealedCard _revealedFromOwned(OwnedCard o) => RevealedCard(
        name: o.name,
        element: o.element,
        rarity: o.rarity,
        effectName: o.effectName,
        effectDesc: o.effectDesc,
        attack: o.attack,
        health: o.health,
        speed: o.speed,
        special: o.special,
      );

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (controller != null && controller.value.isInitialized)
            _CameraView(controller: controller)
          else
            _FallbackView(noCamera: _noCamera),
          SafeArea(
            child: Align(
                alignment: Alignment.topCenter,
                child: const _AntiCheatBanner()),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 32),
                child: _ShutterButton(busy: _busy, onTap: _capture),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraView extends StatelessWidget {
  final CameraController controller;
  const _CameraView({required this.controller});

  @override
  Widget build(BuildContext context) {
    final size = controller.value.previewSize;
    if (size == null) return const SizedBox.shrink();
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: size.height, // 세로 화면이라 가로/세로 교체
          height: size.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }
}

class _FallbackView extends StatelessWidget {
  final bool noCamera;
  const _FallbackView({required this.noCamera});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0A0A0C),
      child: Center(
        child: noCamera
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.no_photography_outlined,
                      size: 40, color: Colors.white.withValues(alpha: 0.4)),
                  const SizedBox(height: 10),
                  Text('카메라를 찾을 수 없어요\n실기기에서 확인해 주세요',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                          fontSize: 12)),
                ],
              )
            : const CircularProgressIndicator(),
      ),
    );
  }
}

class _AntiCheatBanner extends StatelessWidget {
  const _AntiCheatBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.screen_rotation, size: 16, color: AppColors.gold),
          const SizedBox(width: 8),
          Text('폰을 천천히 움직여 실물인지 확인해요',
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9), fontSize: 12)),
        ],
      ),
    );
  }
}

class _ShutterButton extends StatelessWidget {
  final bool busy;
  final VoidCallback onTap;
  const _ShutterButton({required this.busy, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        width: 74,
        height: 74,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 4),
        ),
        child: Center(
          child: busy
              ? const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                      strokeWidth: 3, color: Colors.white))
              : Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                      shape: BoxShape.circle, color: Colors.white),
                ),
        ),
      ),
    );
  }
}
