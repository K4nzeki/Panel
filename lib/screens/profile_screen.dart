// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../services/background.dart';
import '../services/updater.dart';
import '../models/entry.dart';
import '../services/downloads.dart';
import '../services/sheet_file.dart';
import '../state/downloads.dart';
import '../state/extensions.dart';
import '../state/providers.dart';
import '../state/reader.dart';
import '../theme.dart';
import '../utils/import_merge.dart';
import '../utils/import_parser.dart';
import '../utils/sheet_import.dart';
import '../widgets/common.dart';
import '../widgets/entry_sheet.dart';
import '../widgets/update_dialog.dart';
import 'extension_store_screen.dart';
import 'incognito_screen.dart';
import 'legal_screen.dart';

/// Settings tab (iOS Settings style).
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final downloads = ref.watch(downloadsProvider);
    final size = ref.watch(downloadsSizeProvider).value;
    final inset = (MediaQuery.sizeOf(context).width - 840) / 2;
    final horizontalInset = inset > 16 ? inset : 0.0;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          const PanelLargeTitleBar(title: 'Settings', largeTitle: 'Settings'),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(horizontalInset, 16, horizontalInset, 40),
            sliver: SliverList.list(children: [
              // ---- Appearance ----
              PanelSection(
                header: 'Appearance',
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: CupertinoSlidingSegmentedControl<ThemeMode>(
                      groupValue: themeMode,
                      children: const {
                        ThemeMode.system: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Text('System'),
                        ),
                        ThemeMode.light: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Text('Light'),
                        ),
                        ThemeMode.dark: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Text('Dark'),
                        ),
                      },
                      onValueChanged: (v) {
                        if (v != null) {
                          HapticFeedback.selectionClick();
                          ref.read(themeModeProvider.notifier).set(v);
                        }
                      },
                    ),
                  ),
                ],
              ),

              // ---- Reading ----
              PanelSection(
                header: 'Reading',
                children: [
                  PanelRow(
                    title: 'Continuous scrolling',
                    subtitle: 'Scroll directly into the next chapter',
                    trailing: PanelSwitch(
                      value: ref.watch(continuousScrollProvider),
                      onChanged: (v) =>
                          ref.read(continuousScrollProvider.notifier).set(v),
                    ),
                  ),
                  PanelRow(
                    title: 'Progress bar',
                    subtitle: 'Show reading progress along the bottom',
                    trailing: PanelSwitch(
                      value: ref.watch(readerProgressBarProvider),
                      onChanged: (v) =>
                          ref.read(readerProgressBarProvider.notifier).set(v),
                    ),
                  ),
                  PanelRow(
                    title: 'Double-tap zoom',
                    subtitle: 'Zoom into a page with a double tap',
                    trailing: PanelSwitch(
                      value: ref.watch(doubleTapZoomProvider),
                      onChanged: (v) =>
                          ref.read(doubleTapZoomProvider.notifier).set(v),
                    ),
                  ),
                  PanelRow(
                    title: 'Reading language',
                    subtitle: 'Choose in Sources & extensions',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ExtensionStoreScreen(),
                      ),
                    ),
                  ),
                ],
              ),

              if (ExtensionStoreNotifier.supported) ...[
                PanelSection(
                  header: 'Sources & extensions',
                  children: [
                    PanelRow(
                      title: 'Extension store',
                      subtitle: switch (ref.watch(extensionStoreProvider)) {
                        final s when s.repoUrls.isEmpty =>
                          'Add a repo to read from more sites (MangaDex is built in)',
                        final s =>
                          '${s.extensions.where(s.isInstalled).length} installed · '
                              '${s.repoUrls.length} repo${s.repoUrls.length == 1 ? '' : 's'}',
                      },
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const ExtensionStoreScreen())),
                    ),
                  ],
                ),
              ],

              // ---- Incognito ----
              PanelSection(
                header: 'Privacy',
                children: [
                  PanelRow(
                    title: 'Incognito',
                    subtitle: 'Saved series, and which sources read without history',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const IncognitoScreen())),
                  ),
                ],
              ),

              if (Background.supported) ...[
                PanelSection(
                  header: 'Notifications',
                  children: [
                    PanelRow(
                      title: 'New chapter notifications',
                      subtitle: 'Ask Android for notification access',
                      onTap: () async {
                        final ok = await confirm(
                          context,
                          title: 'Enable new chapter notifications?',
                          message: 'Panel checks your reading list in the background '
                              'and notifies you when a new chapter is found.',
                          action: 'Continue',
                        );
                        if (ok == true) await Background.requestPermission();
                      },
                    ),
                  ],
                ),
              ],

              // ---- Downloads ----
              if (DownloadStore.supported) ...[
                PanelSection(
                  header: 'Downloads',
                  children: [
                    PanelRow(
                      title: '${downloads.done.length} chapters downloaded',
                      subtitleWidget: FutureBuilder<String>(
                        future: _folderLabel(),
                        builder: (_, snap) => Text([
                          if (size != null) _bytes(size),
                          snap.data ?? '…',
                        ].join(' · ')),
                      ),
                    ),
                    if (downloads.queue.isNotEmpty) ...[
                      PanelRow(
                        title: '${downloads.queue.length} in the queue',
                        subtitle: downloads.waitingForConnection
                            ? 'Paused until you are back online'
                            : 'Downloading one chapter at a time',
                        trailing: TextButton(
                          onPressed: downloads.waitingForConnection
                              ? ref.read(downloadsProvider.notifier).resume
                              : ref.read(downloadsProvider.notifier).cancelAll,
                          child: Text(downloads.waitingForConnection
                              ? 'Retry'
                              : 'Cancel all'),
                        ),
                      ),
                    ],
                    PanelRow(
                      title: 'Delete all downloads',
                      subtitle: downloads.done.isNotEmpty ? 'Remove all offline chapters' : 'No downloads',
                      onTap: downloads.done.isEmpty
                          ? null
                          : () async {
                              final ok = await confirm(context,
                                  title: 'Delete all downloaded chapters?',
                                  message: 'They are removed from this phone. '
                                      'Your list and progress are kept.',
                                  action: 'Delete',
                                  destructive: true);
                              if (ok == true) {
                                await ref.read(downloadsProvider.notifier).deleteAll();
                              }
                            },
                    ),
                  ],
                ),
              ],

              // ---- Your data ----
              PanelSection(
                header: 'Your data',
                children: [
                  PanelRow(
                    title: 'Import titles',
                    subtitle: 'From an Excel / CSV file or a pasted list',
                    onTap: () => _import(context, ref),
                  ),
                  PanelRow(
                    title: 'Copy list to clipboard',
                    subtitle: 'Title | Chapter | Status | Type | Reread — use it as a backup',
                    onTap: () async {
                      final entries =
                          ref.read(entriesProvider).value ?? const [];
                      await Clipboard.setData(
                          ClipboardData(text: exportPipeLines(entries)));
                      if (context.mounted) {
                        showSnack(context, 'Copied ${entries.length} titles');
                      }
                    },
                  ),
                ],
              ),

              // ---- About ----
              PanelSection(
                header: 'About',
                children: [
                  if (Updater.supported) ...[
                    PanelRow(
                      title: 'Check for updates',
                      subtitle: Text(switch (ref.watch(appVersionProvider).value) {
                        final v? => 'Version $v',
                        null => 'Get the latest version from GitHub',
                      }).data,
                      onTap: () => checkForUpdates(context, ref, manual: true),
                    ),
                  ],
                  PanelRow(
                    title: 'Contact support',
                    subtitle: AppConfig.supportEmail,
                    onTap: () => launchUrl(
                        Uri.parse('mailto:${AppConfig.supportEmail}')),
                  ),
                  PanelRow(
                    title: 'Legal terms & disclaimer',
                    subtitle: 'Third-party sources, your responsibility, no warranty',
                    onTap: () => openLegalTerms(context),
                  ),
                ],
              ),
            ]),
          ),
        ],
      ),
    );
  }

  static Future<String> _folderLabel() async {
    final dir = await DownloadStore.root();
    if (dir == null) return '';
    final p = dir.path;
    final i = p.indexOf('Android/data/');
    return i >= 0 ? p.substring(i) : p;
  }

  static String _bytes(int b) {
    if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
    if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(0)} MB';
    if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} KB';
    return '$b B';
  }

  Future<void> _import(BuildContext context, WidgetRef ref) {
    return showPanelSheet(
      context: context,
      builder: (_) => const _ImportSheet(),
    );
  }
}

class _ImportSheet extends ConsumerStatefulWidget {
  const _ImportSheet();

  @override
  ConsumerState<_ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends ConsumerState<_ImportSheet> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _fileName;
  ParseResult _parsed = const ParseResult([], []);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  ImportPlan get _plan => planImport(
      ref.read(entriesProvider).value ?? const <Entry>[], _parsed.entries);

  Future<void> _pickFile() async {
    try {
      final sheet = await pickSheetFile();
      if (sheet == null || !mounted) return;
      setState(() {
        _fileName = sheet.name;
        _text.clear();
        _parsed = parseSheetRows(sheet.rows);
      });
      if (_parsed.entries.isEmpty && mounted) {
        showSnack(context, 'No titles found in ${sheet.name}', error: true);
      }
    } catch (e) {
      if (mounted) {
        showSnack(context,
            e is FormatException ? e.message : friendlyError(e), error: true);
      }
    }
  }

  Future<void> _run() async {
    final plan = _plan;
    if (plan.isEmpty) return;
    setState(() => _busy = true);
    try {
      final r = await ref.read(entriesProvider.notifier).applyImport(plan);
      if (!mounted) return;
      Navigator.of(context).pop();
      final parts = [
        if (r.added > 0) 'added ${r.added}',
        if (r.updated > 0) 'updated ${r.updated}',
        if (plan.skipped > 0) 'skipped ${plan.skipped} already in your list',
      ];
      final msg = parts.join(', ');
      showSnack(context, '${msg[0].toUpperCase()}${msg.substring(1)}');
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, friendlyError(e), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    ref.watch(entriesProvider);
    final plan = _plan;
    final hasInput = _parsed.entries.isNotEmpty || _parsed.errors.isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Text('Import titles', style: context.text.headlineSmall),
            const SizedBox(height: 14),

            // ---- From a file ----
            FilledButton.tonal(
              onPressed: _busy ? null : _pickFile,
              child: Text(_fileName ?? 'Choose Excel or CSV file'),
            ),
            const SizedBox(height: 6),
            Text(
              'Columns: Title, Chapter, Status, Type, Reread. '
              'A header row is optional; only Title is required.',
              style: context.text.bodySmall
                  ?.copyWith(color: c.onSurfaceVariant),
            ),

            const SizedBox(height: 14),
            Row(children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text('or paste',
                    style: context.text.labelMedium
                        ?.copyWith(color: c.onSurfaceVariant)),
              ),
              const Expanded(child: Divider()),
            ]),
            const SizedBox(height: 10),

            // ---- Pasted text ----
            Text(
              'Solo Leveling | 120 | Reading | Manhwa | 0\n'
              'Solo Leveling 120 Reading Manhwa 0',
              style: context.text.bodySmall?.copyWith(
                  color: c.onSurfaceVariant,
                  fontFamily: 'monospace',
                  height: 1.5),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _text,
              minLines: 4,
              maxLines: 8,
              enabled: !_busy,
              onChanged: (v) => setState(() {
                _fileName = null;
                _parsed = parseImportText(v);
              }),
              decoration:
                  const InputDecoration(hintText: 'Paste your list here'),
            ),

            // ---- Preview ----
            if (hasInput) ...[
              const SizedBox(height: 12),
              _PlanSummary(
                  plan: plan, errors: _parsed.errors.length),
              for (final err in _parsed.errors.take(3))
                Text(err,
                    style: context.text.bodySmall?.copyWith(color: c.error)),
            ],
            const SizedBox(height: 8),
            Text(
              'Covers are found automatically after importing.',
              style: context.text.bodySmall
                  ?.copyWith(color: c.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (_busy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 10),
            ],
            FilledButton(
              onPressed: _busy || plan.isEmpty ? null : _run,
              child: Text(plan.isEmpty
                  ? 'Import'
                  : 'Import ${plan.toAdd.length + plan.toUpdate.length} titles'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanSummary extends StatelessWidget {
  const _PlanSummary({required this.plan, required this.errors});
  final ImportPlan plan;
  final int errors;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget line(IconData icon, Color color, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: context.text.bodyMedium)),
          ]),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        line(CupertinoIcons.add_circled, c.primary,
            '${plan.toAdd.length} new'),
        if (plan.toUpdate.isNotEmpty)
          line(CupertinoIcons.graph_square, c.tertiary,
              '${plan.toUpdate.length} already in your list, will move to the higher chapter'),
        if (plan.skipped > 0)
          line(CupertinoIcons.checkmark_circle, c.onSurfaceVariant,
              '${plan.skipped} already in your list, skipped'),
        if (plan.mergedInFile > 0)
          line(CupertinoIcons.arrow_merge, c.onSurfaceVariant,
              '${plan.mergedInFile} repeated rows merged (kept the higher chapter)'),
        if (errors > 0)
          line(CupertinoIcons.exclamationmark_triangle, c.error, '$errors rows skipped'),
      ],
    );
  }
}
