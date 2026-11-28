import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:palette_generator/palette_generator.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/backdrop_colors.dart';
import '../../core/utils/lrc_parser.dart';
import '../../core/utils/quote_lines.dart';
import '../../data/models/track.dart';
import '../../shared/widgets/cover_art.dart';

enum _CardStyle {
  cover('Обложка'),
  dark('Тёмный'),
  light('Светлый');

  const _CardStyle(this.title);
  final String title;
}

/// Карточка с цитатой: выбираются до шести строк текста, получается картинка
/// с обложкой, названием и исполнителем, которой можно поделиться.
class QuoteCardScreen extends ConsumerStatefulWidget {
  const QuoteCardScreen({super.key, required this.trackId});

  final String trackId;

  @override
  ConsumerState<QuoteCardScreen> createState() => _QuoteCardScreenState();
}

class _QuoteCardScreenState extends ConsumerState<QuoteCardScreen> {
  final _boundaryKey = GlobalKey();
  List<int> _selected = const [];
  _CardStyle _style = _CardStyle.cover;
  List<Color> _colors = const [];
  bool _sharing = false;

  Track? get _track => ref.read(libraryProvider).trackById(widget.trackId);

  @override
  void initState() {
    super.initState();
    _loadColors();
  }

  Future<void> _loadColors() async {
    final path = _track?.artworkPath;
    if (path == null || path.isEmpty || !File(path).existsSync()) return;
    try {
      final palette = await PaletteGenerator.fromImageProvider(
        FileImage(File(path)),
        size: const Size(120, 120),
      );
      final colors = pickBackdropColors([
        palette.darkMutedColor?.color,
        palette.vibrantColor?.color,
        palette.dominantColor?.color,
      ], max: 2);
      if (mounted) setState(() => _colors = colors);
    } catch (_) {}
  }

  List<String> _lines() {
    final raw = ref.read(libraryProvider).lyricsFor(widget.trackId);
    if (raw == null || raw.trim().isEmpty) return const [];
    final parsed = LrcParser.parse(raw);
    final lines = parsed.lines.isNotEmpty
        ? [for (final l in parsed.lines) l.text]
        : LrcParser.plainLines(raw);
    return lines;
  }

  BoxDecoration _decoration() {
    switch (_style) {
      case _CardStyle.dark:
        return const BoxDecoration(color: Color(0xFF121212));
      case _CardStyle.light:
        return const BoxDecoration(color: Color(0xFFF4F1EA));
      case _CardStyle.cover:
        final a = _colors.isNotEmpty ? _colors.first : const Color(0xFF2B2B2B);
        final b = _colors.length > 1 ? _colors[1] : Color.lerp(a, Colors.black, 0.55)!;
        return BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(a, Colors.black, 0.25)!,
              Color.lerp(b, Colors.black, 0.6)!,
            ],
          ),
        );
    }
  }

  Color get _textColor => _style == _CardStyle.light ? const Color(0xFF1B1B1B) : Colors.white;

  Future<void> _share(BuildContext buttonContext) async {
    if (_sharing || _selected.isEmpty) return;
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    setState(() => _sharing = true);
    try {
      final boundary =
          _boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('не удалось получить изображение');
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'quote_${DateTime.now().millisecondsSinceEpoch}.png'));
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      final track = _track;
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: track == null ? null : '${track.title} — ${track.artist}',
        sharePositionOrigin: origin,
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось поделиться: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = _track;
    final lines = _lines();
    final quote = quoteTexts(lines, _selected);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Карточка с цитатой'),
        actions: [
          Builder(
            builder: (buttonContext) => TextButton.icon(
              onPressed: quote.isEmpty || _sharing ? null : () => _share(buttonContext),
              icon: const Icon(Icons.ios_share_rounded, size: 18),
              label: const Text('Поделиться'),
            ),
          ),
        ],
      ),
      body: track == null || lines.isEmpty
          ? Center(
              child: Text(
                'У трека нет текста',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: AspectRatio(
                      aspectRatio: 4 / 5,
                      child: RepaintBoundary(
                        key: _boundaryKey,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          decoration: _decoration(),
                          padding: const EdgeInsets.all(28),
                          child: _CardContent(
                            track: track,
                            quote: quote,
                            color: _textColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final style in _CardStyle.values)
                      ChoiceChip(
                        label: Text(style.title),
                        selected: _style == style,
                        onSelected: (_) => setState(() => _style = style),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Выберите строки (до $quoteMaxLines): ${_selected.length}',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 4),
                for (var i = 0; i < lines.length; i++)
                  if (lines[i].trim().isNotEmpty)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _selected.contains(i),
                      title: Text(lines[i]),
                      onChanged: (_) => setState(() => _selected = toggleQuoteLine(_selected, i)),
                    ),
              ],
            ),
    );
  }
}

class _CardContent extends StatelessWidget {
  const _CardContent({required this.track, required this.quote, required this.color});

  final Track track;
  final List<String> quote;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.format_quote_rounded, size: 40, color: color.withValues(alpha: 0.55)),
        const SizedBox(height: 8),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 284,
                child: Text(
                  quote.isEmpty ? 'Выберите строки ниже' : quote.join('\n'),
                  style: TextStyle(
                    color: color.withValues(alpha: quote.isEmpty ? 0.5 : 1),
                    fontSize: 26,
                    height: 1.3,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            CoverArt(path: track.artworkPath, size: 48, radius: 10, animate: false),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color.withValues(alpha: 0.7), fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
