// ignore_for_file: deprecated_member_use, unnecessary_underscores

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/entry.dart';
import '../services/sources/reader_source.dart' show BrowseSort;
import '../theme.dart';
import '../utils/motion.dart';
import '../utils/genre_index.dart';
import '../utils/metadata_filter.dart';

/// What the filter sheet hands back when Filter is pressed.
class FilterSheetResult {
  const FilterSheetResult(this.filter, this.sort);
  final MetadataFilter filter;
  final BrowseSort sort;
}

/// The Discover filter sheet (normal Discover and Incognito use this same
/// one): Reset on the left, a Filter pill on the right, Sort by / Types
/// dropdowns, then the genre / tag and metadata fields (Discover has no
/// separate Genre control). Nothing typed here is
/// saved: it lives in the sheet and in the browser that opened it.
Future<FilterSheetResult?> showMetadataFilterSheet(
  BuildContext context, {
  required MetadataFilter filter,
  required BrowseSort sort,
  Future<List<String>>? tags,
}) =>
    showModalBottomSheet<FilterSheetResult>(
      context: context,
      sheetAnimationStyle: AppMotion.sheet(context),
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _FilterSheet(filter: filter, sort: sort, tags: tags),
    );

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.filter, required this.sort, this.tags});
  final MetadataFilter filter;
  final BrowseSort sort;

  /// Tags the sources offer, on top of the built-in ones (may arrive late).
  final Future<List<String>>? tags;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final _tags = TextEditingController(text: widget.filter.tagsText);
  late final _artists =
      TextEditingController(text: widget.filter.artists.join(', '));
  late final _circles =
      TextEditingController(text: widget.filter.circles.join(', '));
  late final _characters =
      TextEditingController(text: widget.filter.characters.join(', '));
  late final _collections =
      TextEditingController(text: widget.filter.collections.join(', '));
  late final _scanlators =
      TextEditingController(text: widget.filter.scanlators.join(', '));
  late final _conventions =
      TextEditingController(text: widget.filter.conventions.join(', '));
  late final _uploaded =
      TextEditingController(text: widget.filter.uploaded?.text ?? '');
  late final _pages =
      TextEditingController(text: widget.filter.pages?.text ?? '');
  late BrowseSort _sort = widget.sort;
  late final Set<String> _types = {...widget.filter.types};

  GenreIndex _index = GenreIndex();
  final _suggest = ValueNotifier<List<String>>(const []);
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    widget.tags?.then((t) {
      if (!mounted) return;
      _index = GenreIndex(t);
      _suggestNow();
    }, onError: (Object _) {});
  }

  // Suggestions follow the tag being typed, 120 ms after the last key, and
  // only that strip rebuilds.
  void _suggestNow() {
    final t = activeTagToken(_tags.text);
    _suggest.value = t.isEmpty ? const [] : _index.search(t).take(12).toList();
  }

  void _onTagsChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), _suggestNow);
  }

  List<TextEditingController> get _all => [
        _tags,
        _artists,
        _circles,
        _characters,
        _collections,
        _scanlators,
        _conventions,
        _uploaded,
        _pages,
      ];

  @override
  void dispose() {
    _debounce?.cancel();
    _suggest.dispose();
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  void _reset() => setState(() {
        for (final c in _all) {
          c.clear();
        }
        _types.clear();
        _sort = BrowseSort.latest;
        _suggest.value = const [];
      });

  String? _numberError(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty || NumberFilter.parse(t) != null
        ? null
        : 'Use a number, or > < >= <= = with one';
  }

  bool get _valid =>
      _numberError(_uploaded) == null && _numberError(_pages) == null;

  void _apply() {
    if (!_valid) return; // the number fields already show their error
    Navigator.of(context).pop(FilterSheetResult(
      MetadataFilter.parse(
        tags: _tags.text,
        artists: _artists.text,
        circles: _circles.text,
        characters: _characters.text,
        collections: _collections.text,
        scanlators: _scanlators.text,
        conventions: _conventions.text,
        uploaded: _uploaded.text,
        pages: _pages.text,
        types: [for (final t in EntryType.values) if (_types.contains(t.label)) t.label],
      ),
      _sort,
    ));
  }

  /// [number]: checked live as a number filter. Only that field rebuilds
  /// while typing, never the whole sheet.
  Widget _field(String label, TextEditingController c,
      {String? hint,
      String? error,
      TextInputType? keyboard,
      ValueChanged<String>? onChanged}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        keyboardType: keyboard,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.next,
        onChanged: (v) {
          onChanged?.call(v);
          setState(() {});
        },
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          errorText: error,
        ),
      ),
    );
  }

  Widget _suggestions() => ValueListenableBuilder<List<String>>(
        valueListenable: _suggest,
        builder: (_, tags, __) => tags.isEmpty
            ? const SizedBox.shrink()
            : SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: tags.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => ActionChip(
                    label: Text(tags[i]),
                    onPressed: () {
                      final t = completeTagToken(_tags.text, tags[i]);
                      _tags.value = TextEditingValue(
                          text: t,
                          selection: TextSelection.collapsed(offset: t.length));
                      _suggest.value = const [];
                    },
                  ),
                ),
              ),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hint =
        context.text.bodySmall?.copyWith(color: c.onSurfaceVariant);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.sm,
              0,
              AppSpace.lg,
              AppSpace.xs,
            ),
            child: Row(
              children: [
                TextButton(onPressed: _reset, child: const Text('Reset')),
                Expanded(
                  child: Text(
                    'Filters',
                    textAlign: TextAlign.center,
                    style: context.text.titleMedium,
                  ),
                ),
                FilledButton(
                  onPressed: _apply,
                  style: FilledButton.styleFrom(shape: const StadiumBorder()),
                  child: const Text('Filter'),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                AppSpace.lg,
                0,
                AppSpace.lg,
                AppSpace.xl + MediaQuery.paddingOf(context).bottom,
              ),
              shrinkWrap: true,
              children: [
                _Dropdown(
                  title: 'Sort by',
                  summary: _sort.label,
                  children: [
                    for (final s in BrowseSort.values)
                      RadioListTile<BrowseSort>(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.label),
                        value: s,
                        groupValue: _sort,
                        onChanged: (v) => setState(() => _sort = v ?? _sort),
                      ),
                  ],
                ),
                _Dropdown(
                  title: 'Types',
                  summary: _types.isEmpty ? 'Any' : _types.join(', '),
                  children: [
                    for (final t in EntryType.values)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(t.label),
                        value: _types.contains(t.label),
                        onChanged: (v) => setState(() =>
                            v == true ? _types.add(t.label) : _types.remove(t.label)),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                Text('Separate tags with commas (,)', style: hint),
                Text(
                  "Prepend with dash (-) to exclude [ Only for 'Genres & tags' ]",
                  style: hint,
                ),
                const SizedBox(height: AppSpace.md),
                _field('Genres & tags', _tags,
                    hint: 'action, -ecchi', onChanged: _onTagsChanged),
                _suggestions(),
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.md),
                  child: Material(
                    color: c.surfaceContainerLow,
                    shape: AppMotion.squircle(
                      AppRadius.md,
                      side: BorderSide(color: c.outlineVariant),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Theme(
                      data: Theme.of(context)
                          .copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        initiallyExpanded:
                            _artists.text.isNotEmpty ||
                            _circles.text.isNotEmpty ||
                            _characters.text.isNotEmpty ||
                            _collections.text.isNotEmpty ||
                            _scanlators.text.isNotEmpty ||
                            _conventions.text.isNotEmpty,
                        title: const Text('More metadata filters'),
                        subtitle: const Text(
                          'Artists, circles, characters, collections, scanlators',
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          AppSpace.lg,
                          0,
                          AppSpace.lg,
                          AppSpace.xs,
                        ),
                        children: [
                          _field('Artists', _artists),
                          _field('Circles', _circles),
                          _field('Characters', _characters),
                          _field('Collections', _collections),
                          _field('Scanlators', _scanlators),
                          _field('Conventions', _conventions),
                        ],
                      ),
                    ),
                  ),
                ),
                Text('Filter by year uploaded, for example: (>2024)',
                    style: hint),
                const SizedBox(height: AppSpace.sm),
                _field('Uploaded', _uploaded,
                    error: _numberError(_uploaded),
                    keyboard: TextInputType.text),
                Text('Filter by pages, for example: (>20)', style: hint),
                const SizedBox(height: AppSpace.sm),
                _field('Pages', _pages,
                    error: _numberError(_pages),
                    keyboard: TextInputType.text),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A flat dropdown row (1px outline, no shadow) that opens to its options.
class _Dropdown extends StatelessWidget {
  const _Dropdown(
      {required this.title, required this.summary, required this.children});
  final String title;
  final String summary;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: c.surfaceContainerLow,
        shape: AppMotion.squircle(
          14,
          side: BorderSide(color: c.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            title: Text(title),
            subtitle: Text(summary),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            children: children,
          ),
        ),
      ),
    );
  }
}
