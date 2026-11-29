import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/entry.dart';
import '../services/sources/apk_source.dart';
import '../state/extensions.dart';
import '../state/privacy.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../widgets/adult_extensions_tip.dart';
import '../widgets/common.dart';
import '../widgets/pin_prompt.dart';

/// Settings → Privacy: Hide Lock (a PIN that hides chosen titles and
/// lists, optionally the whole app) and Incognito sources.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(hideLockProvider);
    final notifier = ref.read(hideLockProvider.notifier);
    final c = context.colors;

    Future<void> turnOn() async {
      final pin = await promptNewPin(context);
      if (pin == null) return;
      await notifier.setPin(pin);
      if (context.mounted) {
        showSnack(context,
            'Hide Lock is on. Pick lists below, or hide single titles from their page.');
      }
    }

    Future<void> turnOff() async {
      if (!await askPin(context, ref,
          title: 'Enter PIN to remove the lock', unlock: false)) {
        return;
      }
      await notifier.clearPin();
      if (context.mounted) showSnack(context, 'Hide Lock removed');
    }

    Future<void> changePin() async {
      if (!await askPin(context, ref, title: 'Current PIN', unlock: false)) {
        return;
      }
      if (!context.mounted) return;
      final pin = await promptNewPin(context);
      if (pin != null) await notifier.setPin(pin);
    }

    /// Changing what's hidden needs the PIN when locked.
    Future<bool> unlocked() async =>
        !lock.isLocked || await askPin(context, ref);

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
        children: [
          // ---- Hide Lock ----
          const SectionLabel('Hide Lock'),
          Card(
            child: Column(children: [
              SwitchListTile(
                secondary: Icon(Icons.lock_outline_rounded, color: c.primary),
                title: const Text('Hide Lock'),
                subtitle: const Text(
                    'A PIN keeps chosen titles and lists out of sight until you unlock'),
                value: lock.enabled,
                onChanged: (on) {
                  if (on) {
                    turnOn();
                  } else {
                    turnOff();
                  }
                },
              ),
              if (lock.enabled) ...[
                const Divider(indent: 16, endIndent: 16),
                ListTile(
                  leading: Icon(lock.isLocked
                      ? Icons.lock_rounded
                      : Icons.lock_open_rounded),
                  title: Text(lock.isLocked ? 'Locked' : 'Unlocked for now'),
                  subtitle: const Text(
                      'Locks again when Panel goes to the background'),
                  trailing: lock.isLocked
                      ? FilledButton.tonal(
                          onPressed: () => askPin(context, ref),
                          child: const Text('Unlock'))
                      : OutlinedButton(
                          onPressed: notifier.lock,
                          child: const Text('Lock now')),
                ),
                const Divider(indent: 16, endIndent: 16),
                SwitchListTile(
                  secondary: const Icon(Icons.phonelink_lock_rounded),
                  title: const Text('Lock the whole app'),
                  subtitle: const Text('Ask for the PIN whenever Panel opens'),
                  value: lock.lockApp,
                  onChanged: (on) async {
                    if (await unlocked()) await notifier.setLockApp(on);
                  },
                ),
                const Divider(indent: 16, endIndent: 16),
                ListTile(
                  leading: const Icon(Icons.password_rounded),
                  title: const Text('Change PIN'),
                  onTap: changePin,
                ),
              ],
            ]),
          ),
          if (lock.enabled) ...[
            const SectionLabel('Hide whole lists'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Titles with these statuses are hidden while locked. '
                      'To hide one title, open it and turn on “Hide with Hide Lock”.',
                      style: context.text.bodySmall
                          ?.copyWith(color: c.onSurfaceVariant),
                    ),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final s in EntryStatus.values)
                        FilterChip(
                          label: Text(s.label),
                          selected: lock.hiddenStatuses.contains(s),
                          onSelected: (_) async {
                            if (await unlocked()) {
                              await notifier.toggleStatusHidden(s);
                            }
                          },
                        ),
                    ]),
                    if (lock.hiddenEntryIds.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        '${lock.hiddenEntryIds.length} single '
                        'title${lock.hiddenEntryIds.length == 1 ? '' : 's'} hidden',
                        style: context.text.labelMedium,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],

          // ---- Incognito ----
          const SectionLabel('Incognito tab'),
          Card(
            child: SwitchListTile(
              secondary: Icon(Icons.visibility_off_outlined, color: c.primary),
              title: const Text('Show Incognito tab'),
              subtitle: const Text(
                  'Turn off to remove it from the bottom bar. Your saved '
                  'series are kept.'),
              value: ref.watch(showIncognitoTabProvider),
              onChanged: (on) {
                ref.read(showIncognitoTabProvider.notifier).set(on);
                if (!on) ref.read(incognitoUnlockedProvider.notifier).lock();
              },
            ),
          ),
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
