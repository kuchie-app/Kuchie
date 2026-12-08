# Handoff: smoother open and swipe-back (2026-12-08)

Branch `perf/smooth-transitions`, cut from `v2.4.1` (= `kuchie/main`). Paused by the owner to work on
other things; continue from here.

## Goal

The owner wants Kuchie to feel as smooth as the reference recording, **without changing any flow or
look**. Complaint: stutter while browsing the library and on swipe-back.

## What was measured (iPhone 15, 60 Hz, profile build of 2.4.1)

- 120 Hz is already enabled (`CADisableMinimumFrameDurationOnPhone`); the iPhone 15 tops out at 60.
- Scrolling and category swipes: fine (0.1-0.3 % frames over 16.7 ms, 55-59 fps).
- The stutter is single frozen frames of **60-93 ms** when opening a series and ~0.6-0.8 s after
  swiping back: rebuilds landing mid-animation.
- Liquid Glass on vs off, transitions only: 3.6 % vs 1.2 % janky frames, main-thread delay p99
  13 ms vs 7 ms. The rebuild spikes happen with Glass on or off.

## Done (commit 7a20cdb)

- `lib/src/utils/motion/after_transition.dart`: `runAfterAnimations` runs work once no ticker runs,
  with a 1.2 s bound for endless animations (chapter skeleton pulse).
- Series details: the open-time refetch and the swipe-back library reload wait for the transition.
- `CategoryMangaList`: the mount regroup waits for the page swipe. Pages are **not** kept alive
  (memory on 2 GB devices).
- `MangaCoverGridTile`: keeps its card while series and display inputs are equal, so a library
  reload rebuilds only changed tiles. Cleared on dependency changes (theme).
- Tests: `test/src/utils/motion/after_transition_test.dart`,
  `test/src/widgets/manga_cover/cover_tile_card_reuse_test.dart`; related library and details tests
  pass.

## Not done

1. **Measure after the fixes on the iPhone** (battery ran out). Compare with the numbers above,
   Liquid Glass on. Success: no 60-93 ms build frames within ~1.5 s after open/back.
2. Liquid Glass: native views already update only on change. The remaining cost is
   `RouteGlassView` drawing a page-sized mark over every native view while a page slides (extra
   full-page overlay layers). Reducing it risks the "black block" bug it prevents; only try with a
   visual check of every screen, and propose it to the owner first.
3. Open a PR when the measurement confirms the gain. Never release unless asked.

## How to measure

Tools in `docs/handoff/2026-12-08-perf-tools/` (delete this folder before merging):

1. `git apply docs/handoff/2026-12-08-perf-tools/route-events.patch` (labels frames with the route;
   **never commit it**).
2. `flutter run --profile -d <iPhone> --dart-define=KUCHIE_PERF=true`, note the VM service URL.
3. `dart compile exe recorder.dart -o recorder`, then
   `./recorder ws://127.0.0.1:<port>/<token>=/ws run.jsonl`; stop with `touch run.jsonl.stop`.
   Do not set `KUCHIE_CPU=1`: CPU sampling sent ~30 MB per slow frame and froze the app.
4. `python3 -I analyze.py run.jsonl` and `python3 -I gaps.py run.jsonl`.

Opening a series pushes on top of `/library/0`, so the route name does not change; every push/pop
still logs a route event with a timestamp.

## Owner rules

No visual or flow changes; propose anything that could change the look. Commit as RezaConz with no
Claude trailers. Targeted tests only. Fixes apply to Local and Server mode alike.
