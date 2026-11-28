import 'dart:io';

import 'package:flutter/material.dart';

import '../../data/models/playlist.dart';
import 'cover_art.dart';

/// Обложка плейлиста: своя картинка, а если её нет, мозаика из обложек
/// треков. При смене картинки она плавно проявляется.
class PlaylistCover extends StatelessWidget {
  const PlaylistCover({
    super.key,
    required this.playlist,
    this.size = 56,
    this.radius = 12,
  });

  final Playlist playlist;
  final double size;
  final double radius;

  /// Есть ли у плейлиста своя обложка и существует ли её файл.
  static bool hasCustom(Playlist playlist) {
    final path = playlist.coverPath;
    return path != null && path.isNotEmpty && File(path).existsSync();
  }

  @override
  Widget build(BuildContext context) {
    final Widget child = hasCustom(playlist)
        ? CoverArt(
            key: ValueKey(playlist.coverPath),
            path: playlist.coverPath,
            size: size,
            radius: radius,
            placeholderIcon: Icons.queue_music_rounded,
          )
        : CoverMosaic(
            key: const ValueKey('mosaic'),
            paths: [for (final t in playlist.tracks) t.artworkPath],
            size: size,
            radius: radius,
            icon: Icons.queue_music_rounded,
          );
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: Curves.easeOutCubic,
        child: child,
      ),
    );
  }
}
