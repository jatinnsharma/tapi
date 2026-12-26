import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/firebase_status.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/scenery.dart';
import '../../../core/ui/confirm_destructive.dart';
import '../../auth/application/auth_service.dart';
import '../../home/app_features.dart';
import '../../offline/data/offline_pack_store.dart';
import 'delete_account_dialog.dart';

/// Downloaded offline city maps.
final _offlinePacksProvider = FutureProvider.autoDispose<List<PackInfo>>(
  (ref) => OfflinePackStore.instance.all(),
);

/// `/settings` (You → Settings): account, app preferences, safety, offline
/// maps and privacy in one place.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final firebaseReady = ref.watch(firebaseReadyProvider);
    final user = firebaseReady ? ref.watch(authStateProvider).value : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          if (firebaseReady)
            AppListGroup(
              title: 'Account',
              children: user == null
                  ? [
                      SettingsTile(
                        icon: Icons.login_rounded,
                        feature: FeatureTint.travel,
                        title: 'Sign in',
                        subtitle: 'Back up your trips and travel with friends',
                        onTap: () => context.push('/login'),
                      ),
                    ]
                  : [
                      AppListTile(
                        leading: const FeatureIcon(
                          icon: Icons.person_outline,
                          feature: FeatureTint.travel,
                          size: 40,
                        ),
                        title: user.email ?? 'Signed in',
                        subtitle: 'Signed in',
                      ),
                      SettingsTile(
                        icon: Icons.logout_rounded,
                        feature: FeatureTint.explore,
                        title: 'Sign out',
                        onTap: () async {
                          final ok = await confirmDestructive(
                            context,
                            title: 'Sign out?',
                            message:
                                'Your trips and memories stay on this phone.',
                            confirmLabel: 'Sign out',
                          );
                          if (ok) await ref.read(authServiceProvider).signOut();
                        },
                      ),
                      SettingsTile(
                        icon: Icons.delete_forever_outlined,
                        feature: FeatureTint.safety,
                        title: 'Delete account',
                        subtitle: 'Removes your profile, friends and posts',
                        onTap: () => showDeleteAccountDialog(context, user.uid),
                      ),
                    ],
            ),
          AppListGroup(
            title: 'App',
            children: [
              SettingsTile(
                icon: preferencesFeature.icon,
                feature: preferencesFeature.tint,
                title: 'Preferences & reminders',
                subtitle: 'What you like, pace, budget, reminders and battery',
                onTap: () => context.push('/preferences'),
              ),
              SettingsTile(
                icon: safetyFeature.icon,
                feature: safetyFeature.tint,
                title: safetyFeature.name,
                subtitle: 'Your emergency contacts and helplines',
                onTap: () => context.push('/safety'),
              ),
              SettingsTile(
                icon: Icons.apps_rounded,
                feature: FeatureTint.travel,
                title: 'Everything in Tabi',
                subtitle: 'All that the app can do for you',
                onTap: () => context.push('/features'),
              ),
            ],
          ),
          if (OfflinePackStore.instance.available) const _OfflineMapsGroup(),
          if (user != null)
            AppListGroup(
              title: 'Privacy',
              children: [
                SettingsTile(
                  icon: Icons.lock_outline_rounded,
                  feature: FeatureTint.passport,
                  title: 'Privacy',
                  subtitle: 'Who sees your map, blocked and muted people',
                  onTap: () => context.push('/settings/privacy'),
                ),
              ],
            ),
          AppListGroup(
            title: 'About',
            children: [
              SettingsTile(
                icon: Icons.photo_camera_outlined,
                feature: FeatureTint.memories,
                title: 'Photo and map credits',
                subtitle: 'Who took the pictures of the cities',
                onTap: () => context.push('/settings/credits'),
              ),
              SettingsTile(
                icon: Icons.description_outlined,
                feature: FeatureTint.time,
                title: 'Open-source licences',
                onTap: () =>
                    showLicensePage(context: context, applicationName: 'Tabi'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OfflineMapsGroup extends ConsumerWidget {
  const _OfflineMapsGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final packs = ref.watch(_offlinePacksProvider).value ?? const [];
    return AppListGroup(
      title: 'Offline maps',
      children: packs.isEmpty
          ? [
              const AppListTile(
                leading: FeatureIcon(
                  icon: Icons.download_for_offline_outlined,
                  feature: FeatureTint.map,
                  size: 40,
                ),
                title: 'No offline maps yet',
                subtitle: "Download one from a city's page",
              ),
            ]
          : [
              for (final pack in packs)
                AppListTile(
                  leading: const FeatureIcon(
                    icon: Icons.offline_pin_outlined,
                    feature: FeatureTint.map,
                    size: 40,
                  ),
                  title: pack.cityName,
                  subtitle:
                      '${(pack.bytes / (1024 * 1024)).ceil()} MB'
                      '${pack.complete ? '' : ' · partly downloaded'}',
                  trailing: AppIconButton(
                    icon: Icons.delete_outline,
                    tooltip: 'Delete ${pack.cityName} offline map',
                    onPressed: () async {
                      final ok = await confirmDestructive(
                        context,
                        title: 'Delete the ${pack.cityName} offline map?',
                        message: 'You can download it again later.',
                        confirmLabel: 'Delete',
                      );
                      if (!ok) return;
                      await OfflinePackStore.instance.delete(pack.cityId);
                      ref.invalidate(_offlinePacksProvider);
                    },
                  ),
                ),
            ],
    );
  }
}
