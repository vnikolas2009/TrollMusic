import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_motion.dart';
import '../../core/utils/selection.dart';
import '../../data/models/track.dart';
import 'cover_art.dart';

/// Выбор нескольких треков: поиск, «Выбрать все» для найденных и счётчик.
/// Возвращает выбранные треки или `null`, если шторку закрыли.
Future<List<Track>?> pickTracks(
  BuildContext context, {
  required List<Track> candidates,
  String title = 'Добавить треки',
  String doneLabel = 'Добавить',
}) {
  return showModalBottomSheet<List<Track>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.surfaceAlt,
    builder: (_) => _PickTracksSheet(
      candidates: candidates,
      title: title,
      doneLabel: doneLabel,
    ),
  );
}

class _PickTracksSheet extends StatefulWidget {
  const _PickTracksSheet({
    required this.candidates,
    required this.title,
    required this.doneLabel,
  });

  final List<Track> candidates;
  final String title;
  final String doneLabel;

  @override
  State<_PickTracksSheet> createState() => _PickTracksSheetState();
}

class _PickTracksSheetState extends State<_PickTracksSheet> {
  final Set<String> _selected = {};
  String _query = '';

  List<Track> get _visible => [
        for (final t in widget.candidates)
          if (matchesQuery(_query, [t.title, t.artist, t.album])) t,
      ];

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final ids = [for (final t in visible) t.id];
    final all = allSelected(_selected, ids);
    final some = !all && ids.any(_selected.contains);

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                AnimatedSwitcher(
                  duration: AppMotion.base,
                  switchInCurve: AppMotion.emphasized,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: animation, child: child),
                  ),
                  child: FilledButton(
                    key: ValueKey(_selected.isEmpty),
                    onPressed: _selected.isEmpty
                        ? null
                        : () => Navigator.pop(context, [
                              for (final t in widget.candidates)
                                if (_selected.contains(t.id)) t,
                            ]),
                    child: Text(
                      _selected.isEmpty
                          ? widget.doneLabel
                          : '${widget.doneLabel} (${_selected.length})',
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Поиск по названию и исполнителю',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: AppColors.surfaceHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          CheckboxListTile(
            tristate: true,
            value: all ? true : (some ? null : false),
            enabled: ids.isNotEmpty,
            activeColor: AppColors.accent,
            checkColor: Colors.black,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              _query.trim().isEmpty ? 'Выбрать все (${ids.length})' : 'Выбрать найденные (${ids.length})',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onChanged: (_) => setState(() {
              final next = toggleSelectAll(_selected, ids);
              _selected
                ..clear()
                ..addAll(next);
            }),
          ),
          const Divider(height: 1),
          Expanded(
            child: visible.isEmpty
                ? const Center(child: Text('Ничего не найдено'))
                : ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final track = visible[i];
                      final picked = _selected.contains(track.id);
                      return AnimatedContainer(
                        duration: AppMotion.fast,
                        curve: AppMotion.emphasized,
                        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                        decoration: BoxDecoration(
                          color: picked
                              ? AppColors.accent.withValues(alpha: 0.14)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: CheckboxListTile(
                          value: picked,
                          activeColor: AppColors.accent,
                          checkColor: Colors.black,
                          controlAffinity: ListTileControlAffinity.trailing,
                          secondary: CoverArt(path: track.artworkPath, size: 44, radius: 8),
                          title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          onChanged: (v) => setState(() {
                            if (v ?? false) {
                              _selected.add(track.id);
                            } else {
                              _selected.remove(track.id);
                            }
                          }),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
