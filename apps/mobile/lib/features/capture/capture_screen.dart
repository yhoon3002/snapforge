import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/card_gen_service.dart';
import '../../data/models/game_models.dart';
import 'card_reveal_screen.dart';
import 'frame_capture.dart';

enum _Phase { idle, recognizing, generating }

class CaptureScreen extends StatefulWidget {
  const CaptureScreen({super.key});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _noCamera = false;

  Uint8List? _captured; // null = live camera; non-null = frame preview
  _Phase _phase = _Phase.idle;
  String? _recogLabel; // shown during generating phase

  bool get _busy => _phase != _Phase.idle;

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

  // ── Shutter: grab frame → show preview (no backend call yet) ─────────────
  Future<void> _capture() async {
    final c = _controller;
    if (_busy || _captured != null) return;
    if (c == null || !c.value.isInitialized) {
      if (_noCamera) _showError('카메라가 필요해요 — 실기기에서 촬영해 주세요');
      return;
    }
    try {
      final bytes = await _grabFrameJpeg(c);
      setState(() => _captured = bytes);
    } catch (e) {
      _showError('$e');
    }
  }

  // ── Silent frame capture helper (keep exactly as before) ─────────────────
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
      await c.stopImageStream();
    }
  }

  // ── Two-call flow ─────────────────────────────────────────────────────────
  Future<void> _recognizeAndProceed(Uint8List bytes) async {
    if (_phase != _Phase.idle) return;
    setState(() => _phase = _Phase.recognizing);
    try {
      final r = await recognizePhoto(bytes);
      if (!mounted) return;
      if (r.status == 'retake') {
        // 물체가 안 잡힘 — 라이브로 복귀(finally가 _captured 초기화) + 안내.
        _showError(r.message ?? '물체가 안 잡혔어요 — 조준 박스 안에 두고 다시 찍어주세요');
      } else if (r.status == 'hit') {
        _openReveal(r.card!);
      } else {
        final card = r.card!;
        setState(() {
          _phase = _Phase.generating;
          _recogLabel =
              '${card.name} 인식! 공격 ${card.attack} · 체력 ${card.health}';
        });
        final owned = await generateArt(bytes, r);
        if (!mounted) return;
        _openReveal(owned);
      }
    } catch (e) {
      _showError('$e');
    } finally {
      if (mounted) {
        setState(() {
          _phase = _Phase.idle;
          _captured = null;
          _recogLabel = null;
        });
      }
    }
  }

  void _openReveal(OwnedCard owned) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CardRevealScreen(
          card: _revealedFromOwned(owned), generated: owned),
    ));
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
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

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Background: live camera or fallback
          if (controller != null && controller.value.isInitialized)
            _CameraView(controller: controller)
          else
            _FallbackView(noCamera: _noCamera),

          // Anti-cheat banner (always visible)
          SafeArea(
            child: Align(
                alignment: Alignment.topCenter,
                child: const _AntiCheatBanner()),
          ),

          // Aim reticle (only on live camera, idle, no preview)
          if (controller != null &&
              controller.value.isInitialized &&
              _captured == null &&
              _phase == _Phase.idle)
            const _ReticleOverlay(),

          // Frame preview overlay (idle + captured)
          if (_captured != null && _phase == _Phase.idle)
            _PreviewOverlay(
              bytes: _captured!,
              onRetake: () => setState(() => _captured = null),
              onConfirm: () => _recognizeAndProceed(_captured!),
            ),

          // Processing overlay (recognizing or generating)
          if (_phase != _Phase.idle)
            _ProcessingOverlay(
              phase: _phase,
              recogLabel: _recogLabel,
            ),

          // Shutter button (only when live camera, idle, no preview)
          if (_captured == null && _phase == _Phase.idle)
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 32),
                  child: _ShutterButton(busy: false, onTap: _capture),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Private widgets ────────────────────────────────────────────────────────

class _PreviewOverlay extends StatelessWidget {
  final Uint8List bytes;
  final VoidCallback onRetake;
  final VoidCallback onConfirm;
  const _PreviewOverlay(
      {required this.bytes,
      required this.onRetake,
      required this.onConfirm});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.memory(bytes, fit: BoxFit.cover),
        // Dim overlay for legibility
        Container(color: Colors.black.withValues(alpha: 0.35)),
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 40, left: 32, right: 32),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onRetake,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        textStyle: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      child: const Text('재촬영'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FilledButton(
                      onPressed: onConfirm,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.gold,
                        foregroundColor: const Color(0xFF412402),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        textStyle: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      child: const Text('이걸로'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReticleOverlay extends StatelessWidget {
  const _ReticleOverlay();

  @override
  Widget build(BuildContext context) {
    final side = MediaQuery.of(context).size.width * 0.72;
    return IgnorePointer(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: side,
              height: side,
              decoration: BoxDecoration(
                border: Border.all(
                    color: AppColors.gold.withValues(alpha: 0.9), width: 2.5),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Text('이 안에 물체를 두세요',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProcessingOverlay extends StatelessWidget {
  final _Phase phase;
  final String? recogLabel;
  const _ProcessingOverlay({required this.phase, this.recogLabel});

  @override
  Widget build(BuildContext context) {
    final label =
        phase == _Phase.recognizing ? '인식 중…' : (recogLabel ?? '생성 중…');
    final sublabel = phase == _Phase.generating ? '생성 중…' : null;
    return Container(
      color: Colors.black.withValues(alpha: 0.72),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.white),
            const SizedBox(height: 20),
            Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600)),
            if (sublabel != null) ...[
              const SizedBox(height: 6),
              Text(sublabel,
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: 13)),
            ],
          ],
        ),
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
          width: size.height, // portrait: swap w/h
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
