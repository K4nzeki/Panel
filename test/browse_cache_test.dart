import 'package:flutter_test/flutter_test.dart';
import 'package:panel/services/browse_cache.dart';
import 'package:panel/services/sources/reader_source.dart';

void main() {
  const page = BrowsePage([]);

  test('a saved page is found, case and spacing of the query ignored', () {
    final c = BrowseCache();
    final k = BrowseCache.key('md', 'latest', ' Naruto ', null, 1);
    c.put(k, page);
    expect(c.peek(BrowseCache.key('md', 'latest', 'naruto', null, 1)), page);
    expect(c.peek(BrowseCache.key('md', 'latest', 'naruto', null, 2)), isNull);
    expect(c.peek(BrowseCache.key('md', 'latest', 'naruto', null, 1, 'F')), isNull);
  });

  test('old pages expire', () {
    final c = BrowseCache(ttl: const Duration(minutes: 1));
    final t = DateTime(2026, 1, 1);
    c.put('k', page, now: t);
    expect(c.peek('k', now: t.add(const Duration(seconds: 30))), page);
    expect(c.peek('k', now: t.add(const Duration(minutes: 2))), isNull);
  });

  test('the least recently used page goes first', () {
    final c = BrowseCache(capacity: 2);
    c.put('a', page);
    c.put('b', page);
    c.peek('a');
    c.put('c', page);
    expect(c.peek('b'), isNull);
    expect(c.peek('a'), page);
    expect(c.length, 2);
  });

  test('a repeat request while one runs shares it', () async {
    final c = BrowseCache();
    var calls = 0;
    Future<BrowsePage> load() async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return page;
    }

    final r = await Future.wait([c.dedupe('k', load), c.dedupe('k', load)]);
    expect(calls, 1);
    expect(r.first, same(r.last));
    await c.dedupe('k', load);
    expect(calls, 2); // finished ones are not remembered here
  });

  test('Incognito has its own cache and clears it', () {
    BrowseCache.standard.put('x', page);
    BrowseCache.incognito.put('y', page);
    expect(BrowseCache.standard.peek('y'), isNull);
    expect(BrowseCache.incognito.peek('x'), isNull);
    BrowseCache.incognito.clear();
    expect(BrowseCache.incognito.peek('y'), isNull);
    expect(BrowseCache.standard.peek('x'), page);
    BrowseCache.standard.clear();
  });
}
