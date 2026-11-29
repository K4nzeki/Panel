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
        ],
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
