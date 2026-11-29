import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../services/extension_repo.dart';
import '../state/extensions.dart';
import '../state/privacy.dart';
import '../theme.dart';
import 'common.dart';

/// Installed extensions flagged 18+ that aren't Incognito yet.
List<Extension> adultExtensionsToHide(
        ExtensionStoreState store, Set<String> incognitoMarked) =>
    [
      for (final e in store.extensions)
        if (e.isAdult && store.isInstalled(e) && !incognitoMarked.contains(e.pkg))
          e,
    ];

/// A quiet suggestion: move installed 18+ extensions to Incognito (out of
/// Discover and your history). Shows nothing when there are none left or
/// after "Dismiss".
class AdultExtensionsTip extends ConsumerWidget {
  const AdultExtensionsTip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(nsfwTipDismissedProvider)) return const SizedBox.shrink();
    final todo = adultExtensionsToHide(
        ref.watch(extensionStoreProvider), ref.watch(incognitoExtensionsProvider));
    if (todo.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    final n = todo.length;

    Future<void> apply() async {
      final marks = ref.read(incognitoExtensionsProvider.notifier);
      for (final e in todo) {
        await marks.set(e.pkg, true);
      }
      if (context.mounted) {
        showSnack(context,
            '$n 18+ extension${n == 1 ? '' : 's'} moved to Incognito');
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: c.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.visibility_off_outlined, color: c.primary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    n == 1
                        ? '${todo.first.name} is marked 18+'
                        : '$n installed extensions are marked 18+',
                    style: context.text.titleSmall,
                  ),
                ),
              ]),
              const SizedBox(height: 4),
              Text(
                'Use ${n == 1 ? 'it' : 'them'} in Incognito to keep '
                '${n == 1 ? 'it' : 'them'} out of Discover and your history.',
                style: context.text.bodySmall
                    ?.copyWith(color: c.onSurfaceVariant),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(spacing: 4, children: [
                  TextButton(
                    onPressed: () =>
                        ref.read(nsfwTipDismissedProvider.notifier).dismiss(),
                    child: const Text('Dismiss'),
                  ),
                  FilledButton.tonal(
                    onPressed: apply,
                    child: const Text('Move to Incognito'),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
