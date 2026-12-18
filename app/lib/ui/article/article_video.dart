import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:news_core/news_core.dart';
import 'package:video_player/video_player.dart';

import '../../core/settings.dart';
import '../../l10n/app_localizations.dart';
import '../../services/open_link.dart';
import '../theme/tokens.dart';

class ReaderVideo extends ConsumerStatefulWidget {
  const ReaderVideo({
    super.key,
    required this.videoUrl,
    required this.palette,
    this.posterUrl,
    this.articleUrl = '',
  });

  final String videoUrl;
  final String? posterUrl;
  final String articleUrl;
  final AppPalette palette;

  @override
  ConsumerState<ReaderVideo> createState() => _ReaderVideoState();
}

class _ReaderVideoState extends ConsumerState<ReaderVideo> {
  VideoPlayerController? _controller;
  Future<Uint8List?>? _poster;
  Timer? _hideTimer;
  var _busy = false;
  var _playing = false;
  var _hover = false;
  var _bar = false;
  var _scrubbing = false;
  double? _volumeDrag;
  var _lastHeard = 1.0;

  bool get _holding => _scrubbing || _volumeDrag != null;

  @override
  void initState() {
    super.initState();
    final poster = widget.posterUrl;
    if (poster != null && poster.isNotEmpty) _poster = _loadPoster(poster);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller?.removeListener(_onPlayback);
    _controller?.dispose();
    super.dispose();
  }

  Future<Uint8List?> _loadPoster(String url) async {
    final client = FetchClient(timeout: const Duration(seconds: 20));
    try {
      return Uint8List.fromList(await client.getBytes(url, headers: {
        if (widget.articleUrl.isNotEmpty) 'Referer': widget.articleUrl,
        'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
      }));
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  void _onPlayback() {
    final playing = _controller?.value.isPlaying ?? false;
    if (!mounted || playing == _playing) return;
    setState(() => _playing = playing);
  }

  void _showBar() {
    _hideTimer?.cancel();
    if (!_bar && mounted) setState(() => _bar = true);
  }

  void _scheduleHide({Duration delay = const Duration(milliseconds: 280)}) {
    _hideTimer?.cancel();
    if (_holding || _hover) return;
    _hideTimer = Timer(delay, () {
      if (!mounted || _hover || _holding || !_bar) return;
      setState(() => _bar = false);
    });
  }

  void _enter(PointerEnterEvent event) {
    final pointer = event.kind == PointerDeviceKind.mouse || event.kind == PointerDeviceKind.trackpad;
    _hover = pointer;
    _showBar();
    if (!pointer) _scheduleHide(delay: const Duration(milliseconds: 2200));
  }

  void _leave(PointerExitEvent event) {
    _hover = false;
    _scheduleHide();
  }

  void _onSurfaceTap() {
    _play();
    if (_hover) return;
    _showBar();
    _scheduleHide(delay: const Duration(milliseconds: 2200));
  }

  Future<void> _play() async {
    if (_busy) return;
    final existing = _controller;
    if (existing != null && existing.value.isInitialized) {
      if (existing.value.isPlaying) {
        await existing.pause();
      } else {
        await existing.play();
      }
      return;
    }
    setState(() => _busy = true);
    try {
      final file = await _cache(widget.videoUrl);
      if (!mounted) return;
      final controller = VideoPlayerController.file(file);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      final saved = ref.read(settingsProvider).videoVolume.clamp(0.0, 1.0);
      if (saved > 0) _lastHeard = saved;
      await controller.setVolume(saved);
      controller.addListener(_onPlayback);
      setState(() {
        _controller = controller;
        _busy = false;
      });
      await controller.play();
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      await openOriginal(widget.videoUrl);
    }
  }

  Future<File> _cache(String url) async {
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}news-video');
    await dir.create(recursive: true);
    final name = sha256.convert(utf8.encode(url)).toString().substring(0, 20);
    final file = File('${dir.path}${Platform.pathSeparator}$name.mp4');
    if (await file.exists() && await file.length() > 10000) return file;
    final client = FetchClient(timeout: const Duration(seconds: 60));
    try {
      final bytes = await client.getBytes(url, headers: {
        'Referer': 'https://x.com/',
        'Accept': '*/*',
      });
      if (bytes.length < 10000) throw Exception('short video');
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } finally {
      client.close();
    }
  }

  void _setVolume(double value, {required bool persist}) {
    final next = value.clamp(0.0, 1.0);
    if (next > 0) _lastHeard = next;
    final wasHolding = _holding;
    setState(() => _volumeDrag = persist ? null : next);
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      controller.setVolume(next);
    }
    if (!persist) {
      if (!wasHolding) _showBar();
      return;
    }
    ref.read(settingsProvider.notifier).mutate(
          (current) => current.copyWith(videoVolume: next),
          persist: true,
        );
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final savedVolume = ref.watch(settingsProvider.select((s) => s.videoVolume)).clamp(0.0, 1.0);
    ref.listen<double>(settingsProvider.select((s) => s.videoVolume), (previous, next) {
      final active = _controller;
      if (active == null || !active.value.isInitialized || _volumeDrag != null) return;
      active.setVolume(next.clamp(0.0, 1.0));
    });
    final volume = (_volumeDrag ?? savedVolume).clamp(0.0, 1.0);
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    final aspect = ready && controller.value.aspectRatio > 0 ? controller.value.aspectRatio : 16 / 9;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        child: Material(
          color: palette.bgMuted,
          child: AspectRatio(
            aspectRatio: aspect,
            child: MouseRegion(
              onEnter: _enter,
              onExit: _leave,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (ready)
                    GestureDetector(
                      onTap: _onSurfaceTap,
                      child: VideoPlayer(controller),
                    )
                  else if (_poster != null)
                    FutureBuilder<Uint8List?>(
                      future: _poster,
                      builder: (context, snapshot) {
                        final bytes = snapshot.data;
                        if (bytes == null || bytes.isEmpty) return const SizedBox.expand();
                        return Image.memory(bytes, fit: BoxFit.cover);
                      },
                    ),
                  if (ready)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        ignoring: !_bar,
                        child: AnimatedOpacity(
                          opacity: _bar ? 1 : 0,
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOut,
                          child: _ControlBar(
                            controller: controller,
                            palette: palette,
                            active: _bar,
                            volume: volume,
                            volumeTooltip:
                                '${AppLocalizations.of(context).speechVolume} ${(volume * 100).round()}%',
                            onScrubbing: (scrubbing) {
                              _scrubbing = scrubbing;
                              if (scrubbing) {
                                _showBar();
                              } else {
                                _scheduleHide();
                              }
                            },
                            onVolume: (value) => _setVolume(value, persist: false),
                            onVolumeEnd: (value) => _setVolume(value, persist: true),
                            onMute: () => _setVolume(volume <= 0 ? _lastHeard : 0, persist: true),
                          ),
                        ),
                      ),
                    ),
                  if (!ready || !_playing)
                    Center(
                      child: IconButton(
                        onPressed: _busy ? null : _play,
                        iconSize: 36,
                        style: IconButton.styleFrom(
                          backgroundColor: palette.bg.withValues(alpha: 0.72),
                          foregroundColor: palette.fg,
                        ),
                        icon: _busy
                            ? SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2, color: palette.fg),
                              )
                            : const Icon(LucideIcons.play),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ControlBar extends StatelessWidget {
  const _ControlBar({
    required this.controller,
    required this.palette,
    required this.active,
    required this.volume,
    required this.volumeTooltip,
    required this.onScrubbing,
    required this.onVolume,
    required this.onVolumeEnd,
    required this.onMute,
  });

  final VideoPlayerController controller;
  final AppPalette palette;
  final bool active;
  final double volume;
  final String volumeTooltip;
  final ValueChanged<bool> onScrubbing;
  final ValueChanged<double> onVolume;
  final ValueChanged<double> onVolumeEnd;
  final VoidCallback onMute;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            palette.bg.withValues(alpha: 0),
            palette.bg.withValues(alpha: 0.88),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 14, 4, 2),
        child: Row(
          children: [
            Expanded(
              child: _Playhead(
                controller: controller,
                palette: palette,
                active: active,
                onScrubbing: onScrubbing,
              ),
            ),
            const SizedBox(width: 14),
            IconButton(
              tooltip: volumeTooltip,
              onPressed: onMute,
              color: palette.fg,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              padding: EdgeInsets.zero,
              icon: Icon(
                volume <= 0
                    ? LucideIcons.volumeOff
                    : (volume < 0.5 ? LucideIcons.volume1 : LucideIcons.volume2),
                size: 16,
              ),
            ),
            SizedBox(
              width: 84,
              child: _thinSlider(
                palette: palette,
                value: volume,
                onChanged: onVolume,
                onChangeEnd: onVolumeEnd,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Playhead extends StatefulWidget {
  const _Playhead({
    required this.controller,
    required this.palette,
    required this.active,
    required this.onScrubbing,
  });

  final VideoPlayerController controller;
  final AppPalette palette;
  final bool active;
  final ValueChanged<bool> onScrubbing;

  @override
  State<_Playhead> createState() => _PlayheadState();
}

class _PlayheadState extends State<_Playhead> {
  Timer? _throttle;
  Timer? _seekTimer;
  var _dirty = false;
  double? _drag;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTick);
  }

  @override
  void didUpdateWidget(_Playhead oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTick);
      widget.controller.addListener(_onTick);
    }
  }

  @override
  void dispose() {
    _throttle?.cancel();
    _seekTimer?.cancel();
    widget.controller.removeListener(_onTick);
    super.dispose();
  }

  void _onTick() {
    if (!mounted || !widget.active || _drag != null) return;
    if (_throttle != null) {
      _dirty = true;
      return;
    }
    setState(() {});
    _throttle = Timer(const Duration(milliseconds: 250), () {
      _throttle = null;
      if (!_dirty || !mounted || _drag != null) return;
      _dirty = false;
      setState(() {});
    });
  }

  double _fractionOf(VideoPlayerValue value) {
    final total = value.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (value.position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  void _seek(double fraction) {
    final duration = widget.controller.value.duration;
    if (duration <= Duration.zero) return;
    final ms = (duration.inMilliseconds * fraction.clamp(0.0, 1.0)).round();
    widget.controller.seekTo(Duration(milliseconds: ms));
  }

  void _preview(double fraction) {
    if (_drag == null) widget.onScrubbing(true);
    setState(() => _drag = fraction);
    _seekTimer ??= Timer(const Duration(milliseconds: 180), () {
      _seekTimer = null;
      final next = _drag;
      if (next != null) _seek(next);
    });
  }

  void _end(double fraction) {
    _seekTimer?.cancel();
    _seekTimer = null;
    setState(() => _drag = null);
    _seek(fraction);
    widget.onScrubbing(false);
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.controller.value;
    final fraction = _drag ?? _fractionOf(value);
    final position = value.duration * fraction;
    return Row(
      children: [
        Expanded(
          child: _thinSlider(
            palette: widget.palette,
            value: fraction,
            onChanged: _preview,
            onChangeEnd: _end,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${_clock(position)} / ${_clock(value.duration)}',
          style: TextStyle(
            color: widget.palette.fg,
            fontSize: 11,
            fontFeatures: const [FontFeature.tabularFigures()],
            fontFamily: AppType.uiFont,
            fontFamilyFallback: AppType.fallback,
          ),
        ),
      ],
    );
  }
}

Widget _thinSlider({
  required AppPalette palette,
  required double value,
  required ValueChanged<double> onChanged,
  required ValueChanged<double> onChangeEnd,
}) {
  return SliderTheme(
    data: SliderThemeData(
      padding: EdgeInsets.zero,
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      activeTrackColor: palette.primary,
      inactiveTrackColor: palette.border,
      thumbColor: palette.fg,
      overlayColor: palette.primary.withValues(alpha: 0.16),
    ),
    child: Slider(
      min: 0,
      max: 1,
      value: value.clamp(0.0, 1.0),
      onChanged: onChanged,
      onChangeEnd: onChangeEnd,
    ),
  );
}

String _clock(Duration duration) {
  final total = duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:$mm:$ss';
  return '$minutes:$ss';
}
