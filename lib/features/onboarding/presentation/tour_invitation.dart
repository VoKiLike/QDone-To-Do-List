import 'package:qdone/features/onboarding/presentation/tour_targets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/qdone_settings_feedback.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device-local onboarding UI state; intentionally not part of task backups.
const tourAcknowledgedKey = 'qdone.tour.acknowledged.v1';

final tourInvitationProvider = StateNotifierProvider<TourInvitation, bool>(
  (ref) => TourInvitation(ref.watch(sharedPreferencesProvider)),
);

class TourInvitation extends StateNotifier<bool> {
  TourInvitation(this.prefs)
    : super(prefs.getBool(tourAcknowledgedKey) != true);
  final SharedPreferences prefs;

  Future<void> acknowledge() async {
    if (!state) return;
    state = false;
    try {
      await prefs.setBool(tourAcknowledgedKey, true);
    } catch (e) {
      // The guide still opens if the launcher cannot persist preferences.
      debugPrint(
        'QDone: could not persist tour acknowledgment (${e.runtimeType})',
      );
    }
  }
}

void openQDoneTour(BuildContext context, WidgetRef ref) {
  ref.read(tourInvitationProvider.notifier).acknowledge();
  ref.read(liveTourProvider.notifier).state = TourStop.add;
}

/// Non-blocking, so a first launch from a widget or an urgent task is never
/// hijacked. Once dismissed this is just a zero-size sliver child.
class QDoneTourInvitation extends ConsumerWidget {
  const QDoneTourInvitation({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(tourInvitationProvider)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassPanel(
        padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 4, 4),
        child: Row(
          children: [
            Expanded(
              child: QDoneSettingsEntry(
                padding: EdgeInsets.zero,
                leading: Icon(
                  Icons.explore_outlined,
                  color: AppColors.primaryFor(context),
                ),
                title: 'Знакомство с QDone',
                subtitle: 'Пройти экскурсию',
                trailing: const Icon(Icons.arrow_forward_rounded, size: 18),
                onTap: () => openQDoneTour(context, ref),
              ),
            ),
            IconButton(
              key: const ValueKey('tour-dismiss-invitation'),
              tooltip: 'Скрыть приглашение',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: ref.read(tourInvitationProvider.notifier).acknowledge,
            ),
          ],
        ),
      ),
    );
  }
}
