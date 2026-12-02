import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// The language you read in, picked in the Extension store. Also limits the
/// extension sources shown on Discover and in the source picker, so you only
/// see series in that language. Null = every language. Saved on the phone.
class ContentLanguageNotifier extends Notifier<String?> {
  static const _key = 'content_lang_v1';

  @override
  String? build() {
    final v = ref.read(sharedPrefsProvider).getString(_key);
    return (v == null || v.isEmpty || v == '*') ? null : v;
  }

  /// [lang] = null (or '*') for every language.
  void set(String? lang) {
    final v = (lang == null || lang == '*') ? null : lang;
    if (v == state) return;
    state = v;
    ref.read(sharedPrefsProvider).setString(_key, v ?? '*');
  }
}

final contentLanguageProvider =
    NotifierProvider<ContentLanguageNotifier, String?>(
        ContentLanguageNotifier.new);

/// Lower-cased language code with `_` as `-` (`en_GB` -> `en-gb`).
String _code(String c) => c.trim().toLowerCase().replaceAll('_', '-');

/// Whether something in [lang] should show with the [filter] language.
/// No filter shows everything; multi-language ("all") always shows. With a
/// filter, an untagged ([lang] empty) item does not: it can't be told apart
/// from another language. `en` takes `en`, `en-gb`, `en-US`…; a regional
/// filter (`en-gb`) takes only that region.
bool matchesLanguage(String? filter, String lang) {
  if (filter == null) return true;
  final l = _code(lang), f = _code(filter);
  if (l == 'all') return true;
  if (l.isEmpty || f.isEmpty) return false;
  return f.contains('-') ? l == f : l.split('-').first == f;
}

/// [items] split by the [filter] language: what shows, and what the filter
/// hides. [langOf] gives an item's language. Main and Incognito Discover
/// both use this, so they follow the same language.
({List<T> shown, List<T> hidden}) splitByLanguage<T>(
    Iterable<T> items, String? filter, String Function(T) langOf) {
  final shown = <T>[], hidden = <T>[];
  for (final x in items) {
    (matchesLanguage(filter, langOf(x)) ? shown : hidden).add(x);
  }
  return (shown: shown, hidden: hidden);
}
