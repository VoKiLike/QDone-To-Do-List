import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/qdone_route_masthead.dart';
import 'package:qdone/features/assistant/data/assistant_host.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/presentation/assistant_personalization.dart';
import 'package:qdone/features/assistant/presentation/keeper_thinking.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';

import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';

/// Separate destination reachable from both menu layouts and the chat.
class KeeperSettingsPage extends ConsumerStatefulWidget {
  const KeeperSettingsPage({super.key});
  @override
  ConsumerState<KeeperSettingsPage> createState() => _KeeperSettingsPageState();
}

class _KeeperSettingsPageState extends ConsumerState<KeeperSettingsPage>
    with WidgetsBindingObserver {
  bool busy = false;
  bool downloading = false;
  bool cancelling = false;
  double? fraction;
  int bytes = 0;
  String phase = 'loading';
  Timer? timer;
  int generation = 0;
  bool polling = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (downloading && state == AppLifecycleState.paused) unawaited(cancel());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    if (downloading) {
      unawaited(
        KeeperBridge.channel
            .invokeMethod<bool>('hubCancel')
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
    super.dispose();
  }

  Future<void> cancel() async {
    if (cancelling || phase == 'installing') return;
    if (mounted) setState(() => cancelling = true);
    try {
      await KeeperBridge.channel.invokeMethod<bool>('hubCancel');
    } on PlatformException {
      /* The owning request reports its own outcome. */
    } on MissingPluginException {
      /* Engine detached during page dismissal. */
    }
  }

  Future<void> poll(int request) async {
    if (polling) return;
    polling = true;
    try {
      final s = await KeeperBridge.channel.invokeMapMethod<String, dynamic>(
        'hubProgress',
      );
      if (!mounted || request != generation || !downloading || s == null) {
        return;
      }
      final n = s['received'] as int? ?? 0, total = s['expected'] as int? ?? -1;
      setState(() {
        bytes = n;
        phase = s['phase'] as String? ?? 'loading';
        fraction = total > 0 ? (n / total).clamp(0, 1).toDouble() : null;
      });
    } on PlatformException {
      /* Progress is advisory, install result is final. */
    } on MissingPluginException {
      /* Engine detached. */
    } finally {
      polling = false;
    }
  }

  Future<void> download([String? url]) async {
    if (busy) return;
    final request = ++generation;
    setState(() {
      busy = true;
      downloading = true;
      cancelling = false;
      bytes = 0;
      fraction = null;
      phase = 'loading';
      notice = null;
    });
    timer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => unawaited(poll(request)),
    );
    try {
      final ok = await KeeperBridge.channel.invokeMethod<bool>('hubInstall', {
        if (url != null) 'url': url,
      });
      if (mounted) {
        notice = ok == true
            ? 'Кипер Lite установлен и проверен.'
            : 'Установка отменена.';
      }
    } on PlatformException catch (e) {
      if (mounted) {
        notice = switch (e.code) {
          'private' =>
            'Нет публичного доступа к модели на Hugging Face. Выберите доступную ссылку или установите файл с телефона.',
          'notFound' =>
            'Файл модели не найден на Hugging Face. Проверьте ссылку или выберите локальный файл.',
          'url' =>
            'Нужна HTTPS-ссылка Hugging Face на файл .qkeeper, а не на страницу модели.',
          'redirect' =>
            'Загрузка остановлена: адрес перенаправления не разрешён.',
          'size' =>
            'Файл пуст, загружен не полностью или превышает лимит 35 МиБ.',
          'cancelled' => 'Загрузка отменена.',
          'network' || 'timeout' =>
            'Не удалось скачать модель. Проверьте подключение и повторите.',
          'incompatible' ||
          'abi' => 'Модель несовместима с этой версией приложения.',
          'older' => 'У вас уже более новая версия модели. Она не изменена.',
          'busy' => 'Другая установка уже выполняется.',
          _ =>
            'Не удалось проверить подписанный файл QBiX. Установленная модель не заменена.',
        };
      }
    } catch (_) {
      if (mounted) {
        notice = 'Не удалось установить модель. Можно выбрать файл с телефона.';
      }
    } finally {
      timer?.cancel();
      if (mounted) {
        ref.invalidate(keeperInstallationProvider);
        ref.invalidate(keeperStatusProvider);
        setState(() {
          busy = false;
          downloading = false;
        });
      }
    }
  }

  Future<void> enterLink() async {
    String value = '';
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ссылка на модель'),
        content: TextField(
          autofocus: true,
          keyboardType: TextInputType.url,
          maxLength: 1040,
          decoration: const InputDecoration(
            hintText: 'https://huggingface.co/…/модель.qkeeper',
            helperText: 'Подписанный файл QBiX. Без токена доступа.',
            helperMaxLines: 2,
          ),
          onChanged: (text) => value = text.trim(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, value),
            child: const Text('Установить'),
          ),
        ],
      ),
    );
    if (!mounted || url == null) return;
    if (url.isEmpty) {
      setState(() => notice = 'Вставьте ссылку на файл .qkeeper.');
      return;
    }
    await download(url);
  }

  String? notice;

  Future<void> change(bool remove) async {
    if (busy) return;
    if (remove) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Удалить Кипер Lite?'),
          content: const Text(
            'Задачи, диалоги и профиль останутся на телефоне.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Удалить'),
            ),
          ],
        ),
      );
      if (!mounted || confirm != true || busy) return;
    }
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      const bridge = KeeperBridge();
      final ok = await (remove ? bridge.remove() : bridge.install());
      if (!mounted) return;
      notice = ok
          ? (remove ? 'Модель удалена.' : 'Кипер Lite установлен и проверен.')
          : (remove ? 'Не удалось удалить модель.' : 'Установка отменена.');
    } on PlatformException catch (error) {
      if (!mounted) return;
      notice = error.code == 'incompatible'
          ? 'Этой модели нужен другой протокол. Обновите QDone или выберите совместимую модель.'
          : 'Не удалось проверить файл .qkeeper. Выберите оригинальный комплект QBiX.';
    } catch (_) {
      if (!mounted) return;
      notice =
          'Не удалось изменить установку. Проверьте, что это один из поддерживаемых комплектов .qkeeper.';
    } finally {
      if (mounted) {
        ref.invalidate(keeperInstallationProvider);
        ref.invalidate(keeperStatusProvider);
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preferences = ref.watch(settingsControllerProvider).valueOrNull;
    final voiceAvailable =
        ref.watch(voiceAvailabilityProvider).valueOrNull == true;
    final installation = ref.watch(keeperInstallationProvider).valueOrNull;
    final status = installation?.availability;
    final canInstall =
        status != null && status != KeeperAvailability.unsupported;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: QDoneRouteMasthead(
        header: const QDoneRouteHeading('Локальный помощник', back: true),
        body: (ctx, top) => ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            top + 8,
            16,
            MediaQuery.paddingOf(ctx).bottom + 20,
          ),
          children: [
            GlassPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.memory_rounded,
                        color: AppColors.primaryFor(ctx),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Кипер Lite',
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(switch (status) {
                    KeeperAvailability.ready =>
                      'Установлен · версия ${installation!.version}. Разбирает задачи на устройстве.',
                    KeeperAvailability.absent =>
                      'Пока не установлен. Выберите комплект, чтобы Кип мог разбирать задачи без интернета.',
                    KeeperAvailability.invalid =>
                      'Не удалось открыть установленный комплект. Его можно заменить или удалить.',
                    KeeperAvailability.unsupported =>
                      'В этой сборке нет движка Кипера Lite. Доступен чат с ручными шаблонами.',
                    null => 'Проверяем установку на устройстве…',
                  }),
                  const SizedBox(height: 14),
                  QDoneActionKey(
                    primary: true,
                    inviteOnMount: true,
                    key: const ValueKey('keeper-source-huggingface'),
                    onPressed: canInstall && !busy ? () => download() : null,
                    icon: Icons.download_rounded,
                    label: 'Установить с Hugging Face',
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Источник: QBiXTeam/keeper-lite. Интернет нужен только для загрузки; задачи и диктовка остаются на устройстве.',
                  ),
                  if (downloading) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: phase == 'loading' ? fraction : null,
                    ),
                    Text(
                      phase != 'loading'
                          ? 'Проверяем и устанавливаем модель…'
                          : cancelling
                          ? 'Отменяем…'
                          : 'Загружено: ${(bytes / 1048576).toStringAsFixed(1)} МиБ',
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: cancelling || phase == 'installing'
                            ? null
                            : cancel,
                        child: const Text('Отменить загрузку'),
                      ),
                    ),
                  ],
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const ValueKey('keeper-custom-url'),
                      onPressed: canInstall && !busy ? enterLink : null,
                      icon: const Icon(Icons.link),
                      label: const Text('Установить по своей ссылке'),
                    ),
                  ),
                  QDoneActionKey(
                    key: const ValueKey('keeper-local-install'),
                    onPressed: canInstall && !busy ? () => change(false) : null,
                    icon: Icons.file_open_outlined,
                    label: busy
                        ? 'Подождите…'
                        : status == KeeperAvailability.ready
                        ? 'Заменить из файла'
                        : 'Установить из файла',
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Подписанный файл .qkeeper от QBiX или прежний комплект 0.9/0.11. Распаковывать не нужно.',
                  ),
                  if (status == KeeperAvailability.ready ||
                      status == KeeperAvailability.invalid)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: busy ? null : () => change(true),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Удалить модель'),
                      ),
                    ),
                  if (notice != null)
                    Semantics(liveRegion: true, child: Text(notice!)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            GlassPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Переписка', style: Theme.of(ctx).textTheme.titleMedium),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.forum_outlined),
                    title: const Text('Открыть чат'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.go('/assistant'),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.history_rounded),
                    title: const Text('История диалогов'),
                    subtitle: const Text(
                      'Выбрать или удалить диалог на устройстве',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      ref.read(assistantNewChatSignalProvider.notifier).state =
                          -1;
                      context.go('/assistant');
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            GlassPanel(
              child: SwitchListTile.adaptive(
                key: const ValueKey('assistant-auto-start-voice'),
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.mic_none_rounded),
                title: const Text('Начинать новый чат голосом'),
                subtitle: Text(
                  voiceAvailable
                      ? 'После открытия нового чата, если доступ к микрофону уже разрешён. Запись не отправляется автоматически.'
                      : 'Голосовой ввод недоступен на этом устройстве.',
                ),
                value: preferences?.autoStartVoice ?? false,
                onChanged: preferences == null || !voiceAvailable
                    ? null
                    : (enabled) => ref
                          .read(settingsControllerProvider.notifier)
                          .setAutoStartVoice(enabled),
              ),
            ),
            const SizedBox(height: 12),
            const GlassPanel(child: KeeperMotionChooser()),
            const SizedBox(height: 12),
            const GlassPanel(
              child: AssistantPersonalizationPanel(
                host: AndroidAssistantHost(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
