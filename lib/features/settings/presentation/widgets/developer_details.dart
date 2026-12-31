import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qdone/core/constants/app_constants.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/qdone_settings_feedback.dart';

/// Both menu styles use the same local brand assets and explicit external link.
/// Opening About neither contacts the site nor reads the clipboard.
class DeveloperDetails extends StatefulWidget {
  const DeveloperDetails({super.key});

  // The original 1712 × 504 wordmark has transparent margins. Reserve its
  // true aspect ratio before decoding, and never cache a 3.3 MiB full raster
  // just to draw an 18 dp footer mark on the phone.
  static double wordmarkHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(18);
  static ImageProvider wordmarkFor(BuildContext context) => ResizeImage(
    const AssetImage('assets/images/qbix_wordmark.png'),
    height: (wordmarkHeight(context) * MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(1, 504),
  );

  @override
  State<DeveloperDetails> createState() => _DeveloperDetailsState();
}

class _DeveloperDetailsState extends State<DeveloperDetails> {
  static const _host = MethodChannel('qdone/about');
  late final Future<String?> _version = _readVersion();
  bool _opening = false;

  Future<String?> _readVersion() async {
    try {
      return await _host.invokeMethod<String>('version');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> _openWebsite() => _openExternal(
    method: 'openStudioWebsite',
    title: 'Сайт команды',
    address: AppConstants.studioWebsite,
  );

  Future<void> _openUpdates() => _openExternal(
    method: 'openAppUpdates',
    title: 'Не удалось открыть браузер',
    address: AppConstants.appReleases,
  );

  Future<void> _openExternal({
    required String method,
    required String title,
    required String address,
  }) async {
    if (_opening) return;
    _opening = true;
    try {
      var opened = false;
      try {
        opened = await _host.invokeMethod<bool>(method) == true;
      } on MissingPluginException {
        // A non-Android build can still show the exact, selectable address.
      } on PlatformException {
        // The OEM browser may be disabled or absent.
      }
      if (!opened && mounted) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: SelectableText(address),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Закрыть'),
              ),
            ],
          ),
        );
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FutureBuilder<String?>(
        future: _version,
        builder: (_, state) {
          final version = state.data;
          if (version == null || version.isEmpty) {
            return const SizedBox.shrink();
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Версия $version',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          );
        },
      ),
      Semantics(
        container: true,
        label: 'Разработчик: ${AppConstants.studioName}',
        excludeSemantics: true,
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Разработчик:', style: Theme.of(context).textTheme.labelLarge),
            Image(
              image: DeveloperDetails.wordmarkFor(context),
              width: DeveloperDetails.wordmarkHeight(context) * 1712 / 504,
              height: DeveloperDetails.wordmarkHeight(context),
              color: AppColors.foreground(context),
              colorBlendMode: BlendMode.srcIn,
              filterQuality: FilterQuality.medium,
            ),
          ],
        ),
      ),
      QDoneSettingsEntry(
        key: const ValueKey('qdone-app-updates'),
        leading: const Icon(Icons.system_update_alt_rounded),
        title: 'Проверить обновления на GitHub',
        subtitle:
            'Откроется браузер. Скачайте официальный APK и установите через Android.',
        trailing: const Icon(Icons.open_in_new_rounded),
        onTap: _openUpdates,
      ),
      QDoneSettingsEntry(
        leading: const Icon(Icons.language_rounded),
        title: 'Сайт команды',
        subtitle: 'qbixteam.ru',
        trailing: const Icon(Icons.open_in_new_rounded),
        onTap: _openWebsite,
      ),
    ],
  );
}
