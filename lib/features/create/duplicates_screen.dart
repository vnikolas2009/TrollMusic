import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/duplicates.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/track.dart';
import '../../shared/widgets/confirm_dialog.dart';
import '../../shared/widgets/cover_art.dart';

/// Одинаковые треки в медиатеке: у каждой группы отмечен тот, что останется
/// (по умолчанию с текстом, обложкой и лучшим битрейтом; выбор можно
/// поменять нажатием). Остальные удаляются, а их плейлисты, избранное и
/// текст переходят к оставленному.
class DuplicatesScreen extends ConsumerStatefulWidget {
  const DuplicatesScreen({super.key});

  @override
  ConsumerState<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends ConsumerState<DuplicatesScreen> {
  final _chosen = <String, String>{};
  bool _busy = false;

  String _key(List<Track> group) => (group.map((t) => t.id).toList()..sort()).join('|');

  Track _keeper(List<Track> group) {
    final library = ref.read(libraryProvider);
    final chosenId = _chosen[_key(group)];
    for (final t in group) {
      if (t.id == chosenId) return t;
    }
    return pickKeeper(group, hasLyrics: (t) => library.hasLyrics(t.id));
  }

  Future<void> _merge(List<List<Track>> groups, {required bool all}) async {
    if (groups.isEmpty || _busy) return;
    final removing = groups.fold<int>(0, (n, g) => n + g.length - 1);
    final ok = await confirmAction(
      context,
      title: all ? 'Объединить все дубли?' : 'Объединить дубли?',
      message: 'Будет удалено файлов: $removing. Плейлисты, избранное и текст '
          'перенесутся на оставленный трек.',
      confirmLabel: 'Объединить',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final library = ref.read(libraryProvider);
    final storage = ref.read(storageProvider);
    for (final group in groups) {
      final keeper = _keeper(group);
      final remove = [for (final t in group) if (t.id != keeper.id) t.id];
      await library.mergeInto(keeper.id, remove);
      for (final id in remove) {
        await storage.deleteTrack(id);
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Удалено дублей: $removing')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    final library = ref.watch(libraryProvider);
    final groups = findDuplicateGroups(tracks);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Дубли'),
        actions: [
          if (groups.length > 1)
            TextButton(
              onPressed: _busy ? null : () => _merge(groups, all: true),
              child: const Text('Объединить все'),
            ),
        ],
      ),
      body: groups.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Дублей не найдено',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: groups.length,
              itemBuilder: (context, i) {
                final group = groups[i];
                final keeper = _keeper(group);
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.outline),
                  ),
                  child: Column(
                    children: [
                      for (final t in group)
                        ListTile(
                          onTap: () => setState(() => _chosen[_key(group)] = t.id),
                          leading: CoverArt(path: t.artworkPath, size: 44, radius: 8),
                          title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            [
                              t.artist,
                              formatDuration(t.duration),
                              if (t.bitrate != null) '${t.bitrate} кбит/с',
                              if (library.hasLyrics(t.id)) 'есть текст',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: t.id == keeper.id
                              ? Icon(Icons.check_circle_rounded, color: AppColors.accent)
                              : Icon(Icons.radio_button_unchecked, color: AppColors.textSecondary),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _busy ? null : () => _merge([group], all: false),
                            child: const Text('Оставить отмеченный'),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
