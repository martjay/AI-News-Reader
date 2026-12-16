import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:news_core/news_core.dart';
import 'package:video_player/video_player.dart';

import '../../services/open_link.dart';
import '../theme/tokens.dart';

class ReaderVideo extends StatefulWidget {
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
  State<ReaderVideo> createState() => _ReaderVideoState();
}

class _ReaderVideoState extends State<ReaderVideo> {
  VideoPlayerController? _controller;
  Future<Uint8List?>? _poster;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    final poster = widget.posterUrl;
    if (poster != null && poster.isNotEmpty) _poster = _loadPoster(poster);
  }

  @override
  void dispose() {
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

  Future<void> _play() async {
    if (_busy) return;
    final existing = _controller;
    if (existing != null && existing.value.isInitialized) {
      if (existing.value.isPlaying) {
        await existing.pause();
      } else {
        await existing.play();
      }
      if (mounted) setState(() {});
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
      controller.addListener(() {
        if (mounted) setState(() {});
      });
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

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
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
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (ready)
                  GestureDetector(onTap: _play, child: VideoPlayer(controller))
                else if (_poster != null)
                  FutureBuilder<Uint8List?>(
                    future: _poster,
                    builder: (context, snapshot) {
                      final bytes = snapshot.data;
                      if (bytes == null || bytes.isEmpty) return const SizedBox.expand();
                      return Image.memory(bytes, fit: BoxFit.cover);
                    },
                  ),
                if (!ready || !controller.value.isPlaying)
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
    );
  }
}
