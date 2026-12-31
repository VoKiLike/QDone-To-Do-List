import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/constants/app_constants.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/qdone_route_masthead.dart';
import 'package:qdone/features/assistant/data/assistant_host.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/data/keeper_release_catalog.dart';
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

class _KeeperSettingsPageState extends ConsumerState<KeeperSettingsPage> {
  static const catalog = KeeperReleaseCatalog();
  late final sources = catalog.read();
  bool busy = false;
  bool openingSource = false;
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

  Future<void> openSource(String id) async {
    if (busy || openingSource) return;
    openingSource = true;
    try {
      if (!await catalog.open(id) && mounted) {
        if (id == 'huggingface') {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Не удалось открыть браузер'),
              content: const SelectableText(AppConstants.keeperRepository),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Закрыть'),
                ),
              ],
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Не удалось открыть источник в браузере. Можно установить файл с телефона.',
              ),
            ),
          );
        }
      }
    } finally {
      openingSource = false;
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
                  Text(
                    'Источники загрузки',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Откройте репозиторий в браузере. Если доступен подписанный файл .qkeeper, скачайте его и выберите выше «Установить из файла» или «Заменить из файла». QDone не скачивает файлы самостоятельно.',
                  ),
                  FutureBuilder<Map<String, String>>(
                    future: sources,
                    builder: (ctx, snap) => Column(
                      children: [
                        for (final (id, name) in const [
                          ('huggingface', 'Скачать KEEPER Lite с Hugging Face'),
                          ('qbix', 'Облако QBiX'),
                        ])
                          ListTile(
                            key: ValueKey('keeper-source-$id'),
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              id == 'qbix'
                                  ? Icons.cloud_outlined
                                  : Icons.download_outlined,
                            ),
                            title: Text(name),
                            subtitle: Text(
                              snap.data?[id] != null
                                  ? id == 'huggingface'
                                        ? 'QBiXTeam/keeper-lite · Может потребоваться вход; наличие файла проверяйте в браузере.'
                                        : Uri.parse(snap.data![id]!).host
                                  : 'Публичный файл пока не опубликован',
                            ),
                            enabled:
                                !busy && canInstall && snap.data?[id] != null,
                            trailing: Icon(
                              snap.data?[id] != null
                                  ? Icons.open_in_new
                                  : Icons.lock_clock_outlined,
                            ),
                            onTap: !busy && canInstall && snap.data?[id] != null
                                ? () => openSource(id)
                                : null,
                          ),
                      ],
                    ),
                  ),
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
