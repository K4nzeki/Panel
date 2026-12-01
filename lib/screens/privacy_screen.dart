import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../services/sources/apk_source.dart';
import '../state/extensions.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../widgets/adult_extensions_tip.dart';
import '../widgets/common.dart';

/// Settings → Incognito → Privacy settings: which sources are Incognito.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
        children: [
          const SectionLabel('Incognito sources'),
          const AdultExtensionsTip(),
          const _IncognitoSources(),
          const SizedBox(height: 20),
          const SectionLabel('Data Privacy & Protection'),
          const _PrivacyPolicyCard(),
        ],
      ),
    );
  }
}

/// Information card detailing local-only storage, zero telemetry, and privacy policies.
class _PrivacyPolicyCard extends StatelessWidget {
  const _PrivacyPolicyCard();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Privacy Policy Overview', style: context.text.titleMedium),
            const SizedBox(height: 2),
            Text(
              'Last updated: November 2026',
              style: context.text.bodySmall?.copyWith(color: c.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Text(
              '• On-device storage: Your library, reading history, and app preferences are stored exclusively on this device.\n'
              '• Zero tracking: Panel has no user accounts, tracking analytics, telemetries, or external advertisement services.\n'
              '• Incognito mode: Browsing sessions and series saved in Incognito are isolated, kept out of standard Discover history, and cleared from memory upon locking.\n'
              '• Support & privacy inquiries: kanzeki69@gmail.com',
              style: context.text.bodyMedium?.copyWith(height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// Every reading source, with a switch to make it Incognito.
class _IncognitoSources extends ConsumerWidget {
  const _IncognitoSources();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final allSources = ref.watch(readerSourcesProvider).primary;
    // Group APK extensions by package so toggling Incognito applies across
    // all languages of that extension.
    final seenPkgs = <String>{};
    final sources = [
      for (final s in allSources)
        if (s is! ApkSource || seenPkgs.add(s.pkg)) s,
    ];
    final marked = ref.watch(incognitoExtensionsProvider);
    final incognito = ref.watch(incognitoSourceIdsProvider);
    final notifier = ref.read(incognitoExtensionsProvider.notifier);

    return Card(
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Text(
            'Incognito extensions apply across all languages, stay hidden from '
            'Discover, and save only inside the Incognito tab.',
            style: context.text.bodySmall?.copyWith(color: c.onSurfaceVariant),
          ),
        ),
        if (sources.isEmpty)
          const ListTile(title: Text('No sources yet'))
        else
          for (final s in sources)
            SwitchListTile(
              title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                  s is ApkSource ? 'All languages' : s.lang.toUpperCase()),
              secondary: Icon(incognito.contains(s.id)
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined),
              value: incognito.contains(s.id),
              onChanged: (on) async {
                if (s is ApkSource) {
                  await notifier.set(s.pkg, on);
                  if (!on) {
                    for (final other in allSources) {
                      if (other is ApkSource &&
                          other.pkg == s.pkg &&
                          marked.contains(other.id)) {
                        await notifier.set(other.id, false);
                      }
                    }
                  }
                } else {
                  await notifier.set(s.id, on);
                }
              },
            ),
      ]),
    );
  }
}
