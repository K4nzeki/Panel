# Task: fix wrong chapter counts and stuck reading progress in Panel (Flutter + Riverpod)

## Symptoms
- Cards show more chapters read than exist: "Ch 1515 / 1493", "Ch 65 / 51".
  The second title showed "65 / 65" a few days earlier, so the total went DOWN.
- Blue Lock shows "Ch 177 / 177", but the reader is at Ch 343 and the same
  sheet says "Chapter 372 is out · 195 new".

## Root cause (verify in the code before changing anything)
1. `Entry.latestChapter` has two writers that disagree.
   - The reading source raises it: `noteLatestFromReader` (lib/state/providers.dart),
     only after a fresh chapter-list fetch, and it only ever increases it.
   - MangaDex overwrites it, even with a LOWER number: `UpdateChecker._run`
     (lib/services/update_checker.dart, `latest != e.latestChapter`), and
     `EntriesNotifier.refreshLatest`. MangaDex's English list can lag well behind
     the reading source (for example, licensed series).
2. `Entry.knownChapters` = max(totalChapters, latestChapter), so it drops too.
3. `setChapter` clamps to `knownChapters`. `markReadUpTo` calls it without
   `maxOverride`, so chapters actually read in the reader are cut off (stuck at 177).
4. The same clamp can move progress BACKWARDS: with chapter 1515 and known 1493,
   finishing 1516 sets chapter to 1493, then `syncToChapter` moves the bookmark
   back and Stats removes chapters. `bumpChapter` (+1 / +5) does this too.

## Fix
### A. Never let an automatic check lower latestChapter
- In `UpdateChecker._run`, write `latest_chapter` only when the stored value is null
  or the new value is higher. Still update `latest_checked_at`.
- Apply the same rule in `refreshLatest` (main and Incognito notifiers).
- Also guard `LocalStore.applyPatch`, so a stale background patch can't lower a value
  the reader raised in the meantime. An explicit null must still clear it.
- Reset it only on deliberate actions: unlink, linking a different series, or
  changing the reading source. When linking, keep the higher of the MangaDex number
  and the newest number in that title's loaded/cached reading-source list.

### B. Never clamp real reading
- `markReadUpTo` must pass `maxOverride: number`.
- In both `setChapter` methods (main and Incognito), a clamp must never produce a
  value below the current chapter when the request is to move forward:
  effective max = max(knownChapters, e.chapter).
- `bumpChapter` with a positive step must never decrease the chapter.
  Decreasing by hand must still work.

### C. Keep the display consistent
- Card label and progress: show a total of at least `entry.chapter`
  (never "1515 / 1493"). Don't write that number into latestChapter.
- Entry sheet: the "N chapters" subtitle should not be lower than the newest number
  in the loaded source list, when one is loaded.
- Also raise latestChapter when a cached chapter list loads, not only after a
  successful fresh fetch.

### D. Repair EVERY affected series automatically
Blue Lock is only an example. Do not hardcode any title or number. After updating,
the user must not have to open or edit series one by one.

Scan the whole library: every status (Reading, To Read, Finished, Dropped,
Cancelled) and Incognito entries (keep their data in the Incognito store).

For each title, in this order:
1. Remember the OLD knownChapters, before restoring anything.
2. Restore the total: latestChapter = max(stored value, newest number in the
   reading source's cached chapter list). If there is a reading link but no
   cached list, fetch it from that source when online, one title at a time with a
   short delay.
3. Restore progress when the reading bookmark is ahead of `entry.chapter` and
   `entry.chapter >= old knownChapters` (or old knownChapters is null). Use the
   bookmark's chapter if finished, otherwise the chapter before it (from the list,
   or `ceil(number) - 1` without one). Never lower a chapter.
   For rereads, first confirm that `syncToChapter(0)` clears the old read-through's
   bookmark; if it doesn't, skip titles with `reread > 0` and report them.
4. Titles already past their total ("1515 / 1493", "65 / 51") keep their chapter;
   step 2 and the display rule in C correct the total.

Repair requirements:
- Do NOT log repairs as reading in Stats (don't go through `recordActivity`), don't
  change `lastReadAt` or status, and don't send new-chapter notifications.
- Mark each title as done only after it succeeds, so offline or failed titles are
  retried on a later start. One failure must not stop the rest.
- Run in the background without blocking startup.
- Titles with no reading link or bookmark can't have lost progress recovered.
  Leave their chapter unchanged.
- Progress already moved backwards by the clamp may not be recoverable. Don't guess.

## Tests (add to test/progress_test.dart and test/updates_test.dart)
- latest 372 + MangaDex returns 177 → stays 372, no notification.
- latest 177 + `markReadUpTo(342)` → chapter 342.
- chapter 1515, known 1493: `markReadUpTo(1516)` → 1516; `bumpChapter(+1)` never lowers.
- Unlink / relink still resets latestChapter.
- A stale background patch can't lower latestChapter.
- Repair fixes several stuck titles in one run, across different statuses and in
  Incognito, not just one.
- Titles over their total no longer show chapter > total.
- A title whose fetch failed is retried; repaired titles aren't repaired again.
- Repair adds nothing to Stats and sends no notifications.

## Rules
- Keep the changes small and follow the existing code style.
- A new chapter coming out must never change `chapter` or Stats.
- Run `flutter analyze` and `flutter test`; all existing tests must pass.
- Bump the version in pubspec.yaml from 3.9.14+52 to 3.9.15+53.
