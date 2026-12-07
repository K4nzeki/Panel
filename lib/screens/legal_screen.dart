import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_flavor.dart';
import '../state/providers.dart';
import '../theme.dart';

/// Bump when the terms change in a way people should see again.
const legalTermsVersion = 3;
const _ackKey = 'legal_terms_ack_v';

const _playLegalSections = <(String, String)>[
  (
    'What Panel is',
    'Panel is a personal reading tracker and reader. It does not host, '
        'upload, own, sell or distribute manga, comics, or other content. '
        'Your library, reading progress, and preferences are stored locally.',
  ),
  (
    'Content and services',
    'Panel uses official public APIs and services to retrieve metadata, '
        'covers, and reading content. Panel does not claim ownership of any '
        'content. All titles, artwork, trademarks, and chapters belong to '
        'their respective owners and providers.',
  ),
  (
    'Your responsibility',
    'You are responsible for using Panel lawfully and respecting the rights '
        'and terms of the providers whose services you access. Panel does not '
        'control the availability, accuracy, or legality of third-party content.',
  ),
  (
    'Privacy',
    'Panel has no user account, advertising, analytics, or crash-reporting '
        'service. Requests to content providers may include ordinary network '
        'metadata such as your IP address. App data is stored on this device.',
  ),
  (
    'Downloads',
    'Optional chapter downloads are stored locally for offline reading. '
        'Downloaded content remains subject to the rights and terms of its '
        'provider and is not uploaded by Panel.',
  ),
  (
    'Copyright and contact',
    'All titles, artwork, names, and trademarks belong to their owners. '
        'For support or legal inquiries regarding Panel, contact '
        'kanzeki69@gmail.com.',
  ),
  (
    'No warranty',
    'Panel is provided as is and as available, without warranties of any kind. '
        'Providers can change, restrict, or remove their services at any time.',
  ),
];

const _sideloadLegalSections = <(String, String)>[
  (
    'What Panel is',
    'Panel is a personal reading tracker and reader. It does not host, '
        'upload, own, sell or distribute any manga, manhwa, manhua, comics '
        'or other content.',
  ),
  (
    'Third-party extensions and sources',
    'Chapters, covers and titles come from sources you choose, including the '
        'MangaDex API, AniList API, websites listed by extension repositories, '
        'and Mihon / Tachiyomi-compatible extension APKs. Panel does not make, '
        'run, check, or endorse those sources.',
  ),
  (
    'Attribution',
    'Panel includes bridge code derived from the Mihon Open Source Project, '
        'Copyright the Mihon Open Source Project, under the Apache License 2.0.',
  ),
  (
    'Local and Incognito data',
    'Your library, reading progress, preferences, and Incognito data are '
        'stored on this device. Incognito isolates private reading sessions.',
  ),
  (
    'Your responsibility',
    'You decide which repositories, extensions, sources, and content to use. '
        'You are responsible for lawful use and respecting creators’ rights.',
  ),
  (
    'Copyright and contact',
    'All titles, artwork, and trademarks belong to their owners. For support '
        'or legal inquiries regarding Panel, contact kanzeki69@gmail.com.',
  ),
  (
    'No warranty',
    'Panel is provided as is and as available. Third-party sources can change '
        'or stop working at any time.',
  ),
];

List<(String, String)> get legalSections =>
    AppFlavor.isPlay ? _playLegalSections : _sideloadLegalSections;

class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(title: const Text('Legal terms & disclaimer')),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.sm,
            AppSpace.lg,
            AppSpace.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Text(
              'Last updated: December 2026\n'
              'Please read this so you know what Panel is responsible for.',
              style: context.text.bodyMedium?.copyWith(color: c.onSurfaceVariant),
            ),
            for (final (title, body) in legalSections) ...[
              const SizedBox(height: AppSpace.xl),
              Text(title, style: context.text.titleMedium),
              const SizedBox(height: AppSpace.xs),
              Text(body, style: context.text.bodyMedium?.copyWith(height: 1.5)),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> openLegalTerms(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const LegalScreen()));

Future<void> showLegalNoticeOnce(BuildContext context, WidgetRef ref) async {
  final prefs = ref.read(sharedPrefsProvider);
  if ((prefs.getInt(_ackKey) ?? 0) >= legalTermsVersion) return;
  if (!context.mounted) return;
  const sourceNote = AppFlavor.isPlay
      ? 'Panel does not host content. Metadata, covers, and chapters come '
          'from public third-party providers. All content belongs to its '
          'owners, and you are responsible for lawful use.'
      : 'Panel does not host content. To read chapters, open Discover or add '
          'an extension repository in Settings. You are responsible for '
          'using third-party sources lawfully.';
  const steps = <(IconData, String, String)>[
    (
      Icons.collections_bookmark_outlined,
      'Welcome to Panel',
      'Track your manga, manhwa, manhua, and comics in one place. '
          'Your library, progress, and stats stay offline on this device.',
    ),
    (
      Icons.add_circle_outline_rounded,
      'Add your first title',
      'Tap Add title in your Library to track any series, or import an '
          'existing AniList / MyAnimeList export from Settings.',
    ),
    (
      Icons.explore_outlined,
      'Pick where to read',
      sourceNote,
    ),
  ];

  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => const _WelcomeDialog(steps: steps),
  );
  if (ok == true) await prefs.setInt(_ackKey, legalTermsVersion);
}

class _WelcomeDialog extends StatefulWidget {
  const _WelcomeDialog({required this.steps});
  final List<(IconData, String, String)> steps;

  @override
  State<_WelcomeDialog> createState() => _WelcomeDialogState();
}

class _WelcomeDialogState extends State<_WelcomeDialog> {
  int _step = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (icon, title, body) = widget.steps[_step];
    final isLast = _step == widget.steps.length - 1;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        icon: Container(
          width: 48,
          height: 48,
          decoration: ShapeDecoration(
            color: c.primary.withValues(alpha: 0.12),
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
          child: Icon(icon, color: c.primary),
        ),
        title: Text(title, textAlign: TextAlign.center),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                body,
                style: context.text.bodyMedium?.copyWith(
                  color: c.onSurfaceVariant,
                  height: 1.45,
                ),
                textAlign: TextAlign.center,
              ),
              if (isLast) ...[
                const SizedBox(height: AppSpace.sm),
                Center(
                  child: TextButton(
                    onPressed: () => openLegalTerms(context),
                    child: const Text('Read full terms'),
                  ),
                ),
              ],
              const SizedBox(height: AppSpace.lg),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < widget.steps.length; i++)
                    Container(
                      width: i == _step ? 20 : 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i == _step ? c.primary : c.outlineVariant,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          if (_step > 0)
            TextButton(
              onPressed: () => setState(() => _step--),
              child: const Text('Back'),
            )
          else
            TextButton(
              onPressed: () => setState(() => _step = widget.steps.length - 1),
              child: const Text('Skip'),
            ),
          FilledButton(
            onPressed:
                isLast
                    ? () => Navigator.pop(context, true)
                    : () => setState(() => _step++),
            child: Text(isLast ? 'Get started' : 'Next'),
          ),
        ],
      ),
    );
  }
}
