import 'package:qdone/features/onboarding/presentation/tour_targets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/neon_controls.dart';
import 'package:qdone/core/widgets/qdone_settings_feedback.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/assistant/data/voice_input.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';

class WidgetSettings extends ConsumerStatefulWidget {
  const WidgetSettings({super.key, required this.settings, this.guide = false});
  final bool guide;

  final UserSettings settings;

  @override
  ConsumerState<WidgetSettings> createState() => _WidgetSettingsState();
}

class _WidgetSettingsState extends ConsumerState<WidgetSettings>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('qdone/widget_host');
  static const _voiceChannel = MethodChannel('qdone/voice_widget');
  bool _busy = false;
  int _refreshTurns = 0;
  double? _dragTransparency;
  int? _installed;
  bool _canPin = false;
  int? _voiceInstalled;
  bool _canPinVoice = false;
  bool? _voiceAvailable;
  bool? _microphoneAllowed;
  String _launcherLabel = 'QDone';
  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_isAndroid) _refreshHost();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isAndroid && state == AppLifecycleState.resumed) _refreshHost();
  }

  Future<void> _refreshHost() async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>('status');
      if (mounted && result != null) {
        setState(() {
          _installed = result['installed'] as int?;
          _canPin = result['canPin'] == true;
          _voiceInstalled = result['voiceInstalled'] as int?;
          _canPinVoice = result['canPinVoice'] == true;
          _launcherLabel = result['appLabel'] as String? ?? 'QDone';
        });
        if (_voiceInstalled != null) {
          const voice = AndroidVoiceInput();
          final available = await voice.availability();
          final allowed = await voice.hasPermission();
          if (mounted) {
            setState(() {
              _voiceAvailable = available;
              _microphoneAllowed = allowed;
            });
          }
        }
      }
    } on PlatformException {
      // Existing widget settings remain usable if a launcher rejects the call.
    } on MissingPluginException {
      // Also permits running settings widget tests without an Android launcher.
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.tokens(context);
    final settings = widget.settings;
    final transparency = (_dragTransparency ?? settings.widgetTransparency)
        .clamp(0.0, 1.0)
        .toDouble();
    final percent = (transparency * 100).round();
    final controller = ref.read(settingsControllerProvider.notifier);
    return GlassPanel(
      padding: const EdgeInsets.all(18),
      blurSigma: 0,
      shadowBlurRadius: 0,
      child: QDoneSettingsInkSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.widgets_outlined, color: colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Виджет Android',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _installed == 0
                  ? 'Виджет ещё не добавлен на домашний экран.'
                  : 'Настройте виджет для домашнего экрана.',
              style: TextStyle(color: colors.subdued),
            ),
            const SizedBox(height: 14),
            if (!_isAndroid)
              const Text('Виджет доступен на домашнем экране Android.')
            else ...[
              Text(
                'Палитра виджета',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                children: [
                  for (final style in WidgetColorStyle.values)
                    ChoiceChip(
                      label: Text(style.label),
                      selected: style == settings.widgetColorStyle,
                      shape: QDoneShape.of(context, radius: 12, cut: 12),
                      onSelected: _busy
                          ? null
                          : (selected) {
                              if (selected) {
                                _apply(
                                  () => controller.setWidgetColorStyle(style),
                                  appearanceOnly: true,
                                );
                              }
                            },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                key: widget.guide ? TourTarget.widgetMode.key : null,
                segments: const [
                  ButtonSegment(value: false, label: Text('План')),
                  ButtonSegment(value: true, label: Text('Фокус')),
                ],
                selected: {settings.compactWidget},
                onSelectionChanged: _busy
                    ? null
                    : (value) => _apply(
                        () => controller.setCompactWidget(value.single),
                      ),
              ),
              const SizedBox(height: 8),
              Text(
                settings.compactWidget
                    ? 'Одна задача и её время. Для компактного виджета.'
                    : 'Проведите вверх по списку на домашнем экране, чтобы увидеть следующие задачи. Кнопка ↗ открывает весь план в QDone.',
                style: TextStyle(color: colors.subdued),
              ),
              if (!settings.compactWidget) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Expanded(child: Text('Максимум задач в списке')),
                    IconButton(
                      tooltip: 'Меньше задач',
                      onPressed: _busy || settings.widgetTaskLimit <= 1
                          ? null
                          : () => _apply(
                              () => controller.setWidgetTaskLimit(
                                settings.widgetTaskLimit - 1,
                              ),
                            ),
                      icon: const Icon(Icons.remove),
                    ),
                    Text(settings.widgetTaskLimit.toString()),
                    IconButton(
                      tooltip: 'Больше задач',
                      onPressed:
                          _busy ||
                              settings.widgetTaskLimit >=
                                  UserSettings.maxWidgetTasks
                          ? null
                          : () => _apply(
                              () => controller.setWidgetTaskLimit(
                                settings.widgetTaskLimit + 1,
                              ),
                            ),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
              ],
              if (!settings.compactWidget)
                Wrap(
                  spacing: 6,
                  children: [
                    for (final limit in const [5, 20, 50, 100])
                      ChoiceChip(
                        label: Text('До $limit'),
                        selected: settings.widgetTaskLimit == limit,
                        shape: QDoneShape.of(context, radius: 12, cut: 12),
                        onSelected: _busy
                            ? null
                            : (selected) {
                                if (selected) {
                                  _apply(
                                    () => controller.setWidgetTaskLimit(limit),
                                  );
                                }
                              },
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              Text('Прозрачность фона: $percent%'),
              Slider(
                value: transparency,
                divisions: 100,
                label: '$percent%',
                semanticFormatterCallback: (v) =>
                    'Прозрачность фона: ${(v * 100).round()}%',
                onChanged: _busy
                    ? null
                    : (v) => setState(() => _dragTransparency = v),
                onChangeEnd: _busy
                    ? null
                    : (v) async {
                        await _apply(
                          () => controller.setWidgetTransparency(v),
                          appearanceOnly: true,
                        );
                        if (mounted) setState(() => _dragTransparency = null);
                      },
              ),
              Text(
                'Чем выше значение, тем лучше видны обои. Под текстом остаётся подложка для чтения.',
                style: TextStyle(color: colors.subdued),
              ),
              SwitchListTile(
                shape: QDoneShape.of(context, radius: 14, cut: 17),
                contentPadding: EdgeInsets.zero,
                title: const Text('Показывать выполненные'),
                subtitle: const Text('Только задачи, выполненные сегодня'),
                value: settings.widgetShowsCompleted,
                onChanged: _busy
                    ? null
                    : (value) => _apply(
                        () => controller.setWidgetShowsCompleted(value),
                      ),
              ),
              SwitchListTile(
                shape: QDoneShape.of(context, radius: 14, cut: 17),
                contentPadding: EdgeInsets.zero,
                title: const Text('Показывать просроченные задачи'),
                subtitle: const Text('Невыполненные задачи за предыдущие дни'),
                value: settings.widgetShowsOverdue,
                onChanged: _busy
                    ? null
                    : (value) =>
                          _apply(() => controller.setWidgetShowsOverdue(value)),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  NeonActionButton(
                    onPressed: _busy ? null : _requestPin,
                    icon: const Icon(Icons.add_to_home_screen_outlined),
                    label: Text(_canPin ? 'Добавить на экран' : 'Как добавить'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () {
                            setState(() => _refreshTurns++);
                            _apply(null);
                          },
                    icon: AnimatedRotation(
                      turns: _refreshTurns.toDouble(),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 460),
                      curve: Curves.easeOutCubic,
                      child: const Icon(Icons.sync_rounded),
                    ),
                    label: const Text('Обновить'),
                  ),
                ],
              ),
              if (_voiceInstalled != null) ...[
                const SizedBox(height: 18),
                Divider(color: colors.line.withValues(alpha: 0.6)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.mic_none_rounded, color: colors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'QDone Voice',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Диктовка с рабочего экрана. Размер можно менять, палитра и прозрачность общие.',
                  style: TextStyle(color: colors.subdued),
                ),
                if (_voiceInstalled! > 0)
                  Text(
                    'Добавлено на рабочий экран',
                    style: TextStyle(color: colors.primary),
                  ),
                const SizedBox(height: 6),
                Text(
                  _voiceAvailable == false
                      ? 'Голосовой ввод недоступен на этом устройстве.'
                      : _microphoneAllowed == true
                      ? 'Микрофон: разрешён'
                      : _microphoneAllowed == false
                      ? 'Микрофон: разрешение не выдано'
                      : 'Проверяем доступ к микрофону…',
                  style: TextStyle(color: colors.subdued),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('widget-voice-pin'),
                      onPressed: _busy || _voiceAvailable == false
                          ? null
                          : () => _requestPin(voice: true),
                      icon: const Icon(Icons.add_to_home_screen_outlined),
                      label: Text(
                        _canPinVoice
                            ? 'Добавить QDone Voice'
                            : 'Как добавить Voice',
                      ),
                    ),
                    if (_voiceAvailable != false && _microphoneAllowed == false)
                      TextButton(
                        key: const ValueKey('widget-voice-permission'),
                        onPressed: _busy ? null : _requestVoicePermission,
                        child: const Text('Разрешить микрофон'),
                      ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _publish() async {
    final settings =
        ref.read(settingsControllerProvider).valueOrNull ?? widget.settings;
    final service = ref.read(homeWidgetSyncServiceProvider);
    await service.publishSnapshot(
      await service.buildRollingSnapshot(
        taskRepository: ref.read(taskRepositoryProvider),
        settings: settings,
        asOf: DateTime.now(),
      ),
    );
  }

  Future<void> _apply(
    Future<void> Function()? update, {
    bool appearanceOnly = false,
  }) async {
    setState(() => _busy = true);
    try {
      await update?.call();
      if (!mounted) return;
      if (appearanceOnly) {
        // The native renderer reads this committed setting directly; changing
        // opacity must not wait for SQLite or publish a stale task list.
        await ref.read(homeWidgetSyncServiceProvider).redraw();
      } else {
        await _publish();
      }
      if (update == null) {
        await _refreshHost();
        _snack(
          _installed == 0
              ? 'Данные готовы. Сначала добавьте виджет на домашний экран.'
              : 'Обновление передано домашнему экрану.',
        );
      }
    } catch (_) {
      _snack('Не удалось обновить виджет. Попробуйте ещё раз.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestPin({bool voice = false}) async {
    if (!(voice ? _canPinVoice : _canPin)) {
      await _showManualInstructions(voice: voice);
      return;
    }
    setState(() => _busy = true);
    try {
      if (!voice) await _publish();
      if (!mounted) return;
      final requested = await _channel.invokeMethod<bool>(
        'requestPin',
        voice ? const {'kind': 'voice'} : null,
      );
      if (requested == true) {
        _snack('Подтвердите добавление на домашний экран.');
      } else {
        await _showManualInstructions(voice: voice);
      }
    } catch (_) {
      await _showManualInstructions(voice: voice);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestVoicePermission() async {
    setState(() => _busy = true);
    try {
      await _voiceChannel.invokeMethod<bool>('requestPermission');
      await _refreshHost();
      if (_microphoneAllowed != true) {
        _snack('Доступ можно разрешить в системных настройках QDone.');
      }
    } catch (_) {
      _snack('Доступ можно разрешить в системных настройках QDone.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showManualInstructions({bool voice = false}) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Добавить виджет ${voice ? 'QDone Voice' : _launcherLabel}',
        ),
        content: Text(
          'На домашнем экране зажмите пустое место. На некоторых Huawei '
          'нужно свести два пальца. Откройте «Виджеты», найдите $_launcherLabel '
          'и перетащите ${voice ? 'QDone Voice' : 'его'} на экран.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
  }

  void _snack(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }
}
