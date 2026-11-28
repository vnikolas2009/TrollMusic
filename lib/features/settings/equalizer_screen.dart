import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/settings_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/equalizer.dart';
import '../../shared/widgets/jelly_slider.dart';
import '../../shared/widgets/spring_switch_tile.dart';

/// Эквалайзер: пресеты, пять полос и подъём баса. Работает на Android;
/// на iOS настройки сохраняются, но движок воспроизведения их не применяет.
class EqualizerScreen extends ConsumerStatefulWidget {
  const EqualizerScreen({super.key});

  @override
  ConsumerState<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends ConsumerState<EqualizerScreen> {
  void _apply() => ref.read(audioHandlerProvider).applyEqualizer();

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final audio = ref.read(audioHandlerProvider);
    final supported = audio.equalizerSupported;
    final curve = eqCurveFor(settings.eqPreset, settings.eqCustom);
    final enabled = supported && settings.eqEnabled;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Эквалайзер и бас'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (!supported)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'Эквалайзер работает только на Android: на iOS движок '
                'воспроизведения не даёт доступа к частотным полосам.',
                style: TextStyle(color: AppColors.textSecondary, height: 1.35),
              ),
            ),
          SpringSwitchTile(
            title: 'Включить эквалайзер',
            value: settings.eqEnabled,
            onChanged: (v) {
              if (!supported) return;
              setState(() => settings.eqEnabled = v);
              _apply();
            },
          ),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 220),
            opacity: enabled ? 1 : 0.4,
            child: IgnorePointer(
              ignoring: !enabled,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final preset in eqPresets)
                          ChoiceChip(
                            label: Text(preset.title),
                            selected: settings.eqPreset == preset.id,
                            onSelected: (_) {
                              setState(() => settings.eqPreset = preset.id);
                              _apply();
                            },
                          ),
                        ChoiceChip(
                          label: const Text('Своя'),
                          selected: settings.eqPreset == eqCustomId,
                          onSelected: (_) {
                            setState(() {
                              settings.eqCustom = curve;
                              settings.eqPreset = eqCustomId;
                            });
                            _apply();
                          },
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 230,
                    child: Row(
                      children: [
                        for (var i = 0; i < eqPointCount; i++)
                          Expanded(
                            child: Column(
                              children: [
                                Expanded(
                                  child: RotatedBox(
                                    quarterTurns: 3,
                                    child: Slider(
                                      min: -1,
                                      max: 1,
                                      value: curve[i],
                                      onChanged: (v) {
                                        final next = [...curve]..[i] = v;
                                        setState(() {
                                          settings.eqCustom = next;
                                          settings.eqPreset = eqCustomId;
                                        });
                                      },
                                      onChangeEnd: (_) => _apply(),
                                    ),
                                  ),
                                ),
                                Text(
                                  eqPointLabels[i],
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Усиление баса',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          '${(settings.eqBass * 100).round()}%',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: JellyValueSlider(
                      value: settings.eqBass,
                      min: 0,
                      max: 1,
                      step: 0.05,
                      labelBuilder: (v) => '${(v * 100).round()}%',
                      onChanged: (v) {
                        setState(() => settings.eqBass = v);
                        _apply();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
