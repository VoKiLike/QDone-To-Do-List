import 'package:flutter/material.dart';
import 'package:qdone/features/assistant/data/assistant_host.dart';
import 'package:qdone/features/assistant/domain/local_profile.dart';

/// Opened only from Assistant settings; no global startup probes or writes.
class AssistantPersonalizationPanel extends StatefulWidget {
  const AssistantPersonalizationPanel({super.key, required this.host});
  final AssistantHost host;
  @override
  State<AssistantPersonalizationPanel> createState() => _PanelState();
}

class _PanelState extends State<AssistantPersonalizationPanel> {
  late final _name = TextEditingController(),
      _prefs = TextEditingController(),
      _facts = TextEditingController();
  late final _probe = widget.host
      .hardware()
      .then<String?>((v) => v.description)
      .catchError((Object _) => null);
  bool _enabled = false,
      _stored = false,
      _loading = true,
      _busy = false,
      _readFailed = false;
  String? _notice;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final current = await widget.host.readProfile();
      if (!mounted) return;
      _name.text = current.name;
      _prefs.text = current.preferences;
      _facts.text = current.facts;
      setState(() {
        _loading = false;
        _stored = !current.isEmpty;
        _enabled = _stored;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _readFailed = true;
          _notice = 'Профиль недоступен. Исходные данные не изменены.';
        });
      }
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final LocalAssistantProfile next;
    try {
      next = LocalAssistantProfile(
        name: _name.text,
        preferences: _prefs.text,
        facts: _facts.text,
      );
      if (next.isEmpty) {
        throw const FormatException('Заполните хотя бы одно поле.');
      }
    } on FormatException catch (e) {
      setState(() => _notice = e.message);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.host.saveProfile(next);
      if (mounted) {
        setState(() {
          _busy = false;
          _stored = true;
          _notice = 'Профиль сохранён на устройстве.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _notice = 'Не удалось сохранить профиль.';
        });
      }
    }
  }

  Future<void> _change(bool enabled) async {
    if (_busy || _loading) return;
    if (!enabled && _stored) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Удалить профиль помощника?'),
          content: const Text(
            'Имя, предпочтения и заметка будут удалены с этого устройства. Задачи и диалоги останутся без изменений.',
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
      if (yes != true || !mounted) return;
      setState(() => _busy = true);
      try {
        await widget.host.deleteProfile();
      } catch (_) {
        if (mounted) {
          setState(() {
            _busy = false;
            _notice = 'Не удалось удалить профиль.';
          });
        }
        return;
      }
      if (!mounted) return;
    }
    if (!enabled) {
      _name.clear();
      _prefs.clear();
      _facts.clear();
    }
    setState(() {
      _enabled = enabled;
      _busy = false;
      _notice = !enabled && _stored ? 'Профиль удалён.' : null;
      if (!enabled) _stored = false;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _prefs.dispose();
    _facts.dispose();
    super.dispose();
  }

  Widget _field(
    String key,
    String label,
    int limit,
    TextEditingController input,
  ) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextField(
      key: ValueKey(key),
      controller: input,
      maxLength: limit,
      enableIMEPersonalizedLearning: false,
      autocorrect: false,
      enableSuggestions: false,
      enabled: !_busy,
      maxLines: key == 'assistant-profile-name' ? 1 : 2,
      decoration: InputDecoration(labelText: label, alignLabelWithHint: true),
    ),
  );
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: const Text('Мой профиль'),
        key: const ValueKey('assistant-profile-toggle'),
        value: _enabled,
        subtitle: const Text(
          'Только то, что вы укажете сами. Выключение удаляет сохранённые сведения.',
        ),
        onChanged: _loading || _busy || _readFailed ? null : _change,
      ),
      if (_enabled) ...[
        _field(
          'assistant-profile-name',
          'Как к вам обращаться',
          LocalAssistantProfile.nameLimit,
          _name,
        ),
        _field(
          'assistant-profile-prefs',
          'Предпочтения в планировании',
          LocalAssistantProfile.preferencesLimit,
          _prefs,
        ),
        _field(
          'assistant-profile-facts',
          'Заметки для профиля',
          LocalAssistantProfile.factsLimit,
          _facts,
        ),
        const Text(
          'Профиль хранится отдельно от задач и их резервных копий. Не указывайте пароли. Кипер Lite 0.9 пока не использует профиль при разборе задач.',
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.tonalIcon(
            key: const ValueKey('assistant-profile-save'),
            onPressed: _busy ? null : _save,
            icon: const Icon(Icons.check_rounded),
            label: const Text('Сохранить профиль'),
          ),
        ),
      ],
      if (_notice != null) Semantics(liveRegion: true, child: Text(_notice!)),
      FutureBuilder<String?>(
        future: _probe,
        builder: (ctx, snap) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.phone_android_rounded),
          title: const Text('Ресурсы устройства'),
          subtitle: Text(
            snap.connectionState != ConnectionState.done
                ? 'Проверяем…'
                : (snap.data ??
                      'Нет данных Android. Работа планировщика не ограничена.'),
          ),
        ),
      ),
    ],
  );
}
