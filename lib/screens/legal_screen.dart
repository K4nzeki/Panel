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
              20, 8, 20, 40 + MediaQuery.paddingOf(context).bottom),
          children: [
            Text(
              'Last updated: December 2026\n'
              'Please read this so you know what Panel is responsible for.',
              style: context.text.bodyMedium?.copyWith(color: c.onSurfaceVariant),
            ),
            for (final (title, body) in legalSections) ...[
              const SizedBox(height: 20),
              Text(title, style: context.text.titleMedium),
              const SizedBox(height: 6),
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
  const notice = AppFlavor.isPlay
      ? 'Panel does not host content. Metadata, covers, and chapters come '
          'from third-party providers. All content belongs to its owners. '
          'You are responsible for lawful use.'
      : 'Panel does not host content. Titles, covers, and chapters come from '
          'third-party sources and extensions you choose. You are responsible '
          'for using them legally where you live.';
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        icon: const Icon(Icons.gavel_rounded),
        title: const Text('Before you start'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(notice),
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => openLegalTerms(ctx),
                child: const Text('Read the full terms'),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('I understand'),
          ),
        ],
      ),
    ),
  );
  if (ok == true) await prefs.setInt(_ackKey, legalTermsVersion);
}
