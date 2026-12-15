# Handoff: clean page translation (2026-12-08)

Branch `release/2.5.0` (from v2.4.1): everything for v2.5.0 lands here, not released yet. It started as `feature/clean-translation` (draft PR #22). Clean translation erases the original lettering and letters the translation in its place.

## Done
- Settings › Translation › Lettering: "Clean translation" switch (`PageCleanTile`). Only works with Google Cloud or AI Translate (QA builds also allow the stand-in translation).
- Native cleaner `ios/Runner/PageCleanBridge.swift` (channel `kuchie/page_clean`):
  - Bubbles are painted with their paper colour. Text over art is redrawn with MI-GAN (Core ML).
  - Each bubble also returns an `inside` box (paper flooded to the bubble outline).
- MI-GAN is downloaded when the switch is turned on. It is checked by SHA-256 and compiled into Application Support. The URL is in `CleanModel` in `page_clean.dart`.
- Lettering (`page_translation_clean_text.dart`):
  - Bundled Comic Neue font.
  - Original ink colour, with an outline over art.
  - One dialogue size per page; roomy bubbles are capped at about 1.3× the page's usual size.
- Results are cached in `Caches/page_clean_v2/`. Licences are in NOTICE.md and the LicenseRegistry.
- Tests: `test/.../translation/page_clean_test.dart` plus the translation and settings tests (all in the translation folder pass).
- Simulator QA used the "Kuchie QA Translation" iOS 26.5 device with the QA stand-in translation.
- A cleaned page remembers the bubbles it was cleaned for (`basis` in clean.json, `CleanedPage.fits`).
  - After a language switch, a page cleaned for other bubbles is never used. Before this, Indonesian bubbles were lettered with the English page's styles.
  - While the new translation is still coming, the page is not cleaned.
- Live test (2026-12-08) with a real Google Cloud key on Shinigami (Eleceed, Demonic Emperor) and Doujindesu, for English and Indonesian:
  - Before/after pairs were made in `build/qa-screens/` (not committed).
  - Switching English ↔ Indonesian shows the original page with the spinner until the new clean is ready, never the wrong lettering.
- Lettering stays at the original's place (`_placeIn` in page_translation_clean_text.dart):
  - It starts at the original's box and grows only as far as the translation needs, staying inside the bubble or box (its measured inside, or how far its colour reaches).
  - Japanese and Chinese may break between any two characters; other languages break between words.
- Lists keep their rows (credits, a title over its byline):
  - `_mergeSameArea` (page_translation_bubbles.dart) no longer joins bubbles that are separate items. Separate means letters of quite another size, more than 1.5 lines between them, or far apart side by side.
  - `_listItems` (google_cloud_translate.dart) splits a Vision paragraph that holds a whole list.
  - Checked live on the Eleceed credits page in Indonesian. Pairs are in `build/qa-screens/credits-layout-id.png` and `banner-layout-en.png`.
- With clean translation on, the page waits for the cleaned page instead of showing plain boxes first (`page_translation_overlay.dart`):
  - Until the clean is ready, the original page shows with the small spinner badge.
  - Plain boxes appear only if cleaning fails.
  - The test is 'clean translation waits for the cleaned page, no boxes' in page_translation_service_test.dart. Checked live on Eleceed page 5.
- Lettering stays inside round and joined bubbles (Eleceed 426 page 6, `build/qa-screens/page6-fit-en.png`):
  - PageCleanBridge.swift `insideOf`: floods from the words, not the text's whole box. Where bubbles join into one shape, it grows from the text's own middle. The box's corners must be paper, so it stays inside the curve.
  - page_translation_clean_text.dart: an inside away from the text is not used. The room is no longer stretched to the original's box, so a long translation is lettered smaller instead of past the outline.
- No line lost on a slice seam (long strips): `visionParagraphs` keeps whole paragraphs from the overlap as spares, and `addSpareParagraphs` adds those no block covers. Before, "KONDISINYA" was dropped when the two slices grouped "KONDISINYA PARAH." differently.

- Links in a box and long translations over art (Asura, Overgeared ch. 0 credits, English → Indonesian, `build/qa-screens/asura-credits-compare.png`):
  - `_mergeSameArea` no longer joins two rows when the joined box covers another text (a link beside the next one). It repeats until nothing joins, so lines of one bubble join in any order (before, "WHAT / HERE? / ARE YOU DOING" became "WHAT HERE? ARE YOU DOING").
  - Over art, a translation far longer than its original (Korean credits by a title) takes some art around it, clear of other text, instead of spilling over the next text. A tiny original may be lettered at its own size, under 6 pt.
- A shout keeps its size (MangaDex, Knight Commander ch. 1, `build/qa-screens/mangadex-shout-id.png`): the 1.3× page cap no longer shrinks a bubble whose letters were measured over 1.5× the page's dialogue ("TO" over "DAWNBARTH!" came out at dialogue size).
- Lines stacked tight join even without a measured area (MangaDex, Knight Commander ch. 1, `build/qa-screens/knight-dawnbarth-id-fixed.png`): a see-through bubble has no area, so "TO" and "DAWNBARTH!" were translated apart, and "DAWNBARTH!" stayed in the original font. `_stacked` joins horizontal lines with about one letter size (≤1.5×), less than 0.8 line between them, lined up on the centre or the left. Now "KE DAWNBARTH!" is one text in one font.
- Lettering follows the original font (`build/qa-screens/knight-face-p3.png`, `knight-face-p5-6.png`). Before this, every translation was plain Comic Neue Bold: lighter and wider than scanlation lettering. How it works:
  - The native cleaner measures `weight`: the median ink run across rows ÷ letter height, before erasing.
  - `TextBubble.translated` keeps `letterWidth` (`l`): word boxes ÷ letters of the original.
  - `_faceOf` narrows capitals to original/Comic width (0.7–1, never for CJK) and adds an ink stroke up to the measured weight. Comic Neue Bold measures stem 0.156 and advance 0.856 of cap height.
  - Old caches have neither field and letter as before.
- The erase no longer wipes the outline (`build/qa-screens/outline-safe-p11.png`, `outline-safe-p13.png`). In `PageCleanBridge.swift`, `classify` → `outlines`:
  - Off-paper shapes in the crop that run out of it (an outline, the art past it), or lie mostly outside the letter boxes, are kept, even after the erase is widened.
  - Inside a letter's own box nothing is kept, so a letter touching the outline still goes ("OFFER").
  - Letters over a thick tone that is not the paper ("JUST" over grey beside black hair) go to the model instead of being painted. The test is a 9 px erosion of those shapes inside the letter boxes, more than 0.4 × letter size²; outlines and fused letters are lines, so they wash out.
  - Vision's letter boxes are per word here, not per letter: keep that in mind when changing the rule.
- Title logos keep their look (Demonic Emperor ch.938 p.2, black brush "KAISAR DEMONIC" over a red splash on white). Before, the splash was painted white and "DEMONIC EMPEROR" was lettered in dark red Comic Neue. In `classify`:
  - The thick-tone test above counted only shapes that run out of the crop, and the splash does not. Now, when that test fails, the same erosion runs on everything off the paper. If a thick patch lies under the letters, the patch's colour is its median.
  - `lettersOver` takes as letters what is neither paper nor patch, nor a blend of the two. Their soft edges into either count too (`offBlend`: distance to the segment between two Lab colours). MI-GAN redraws only those pixels, so the splash stays. The glyph mask had marked the whole splash, and the model made up a red rectangle.
  - With no third colour (a black shape among black letters), the block stays flat as before.
  - Such blocks are sent as `onTone`: lettered in their ink (black here, from the strokes) with no outline, as the original had none.
  - `rough`: dry streaks split brush strokes into thin runs. When closing the stroke mask over them makes the middle run more than 1.5× wider, the letters are brushed (the ch.938 title: 10 → 38 px). Only on `onTone` blocks: on other masks the closing joins letters, and the ratio says nothing (1–45 over the corpus).
  - Brushed titles are lettered in Permanent Marker (Apache 2.0, bundled; cap 0.754 of the size, stem 0.24 of the cap), condensed and as heavy as the original. Text the brush has no letters for (Vietnamese, Cyrillic, CJK) keeps Comic Neue.
  - Checked with a macOS harness on the real cleaner. All of ch.938 with both cached translations (147 blocks) and 6 black-and-white MangaDex-style pages read with Apple Vision came out byte-identical, except the two title blocks. Synthetic pages behaved as expected: black text on a grey patch → `onTone` and not `rough`; a black disc among black letters → flat.
  - Not tried on a real page: a splash much larger than the text's box. If it fills the box, its colour becomes the paper (a flat red bubble, Comic Neue). If it runs out of the crop, the old thick-tone path (glyph mask) takes it.
- Faster pages (measured in the simulator with optimized Swift; the debug build's Swift is ~40× slower and misleads):
  - Google Cloud pages are read 3 at a time (2 on a 2–3 GB device). Before, one at a time: 6 pages took ~12 s, now ~5.5 s. AI Translate and Apple stay one at a time (page-before context, one native session).
  - A page asked twice is read once (`_Job`, all its askers must scroll away to cancel it).
  - Translation and cleaning take the waiting page nearest the screen first (`PageTranslationRequest.distance`, measured from the page's render box when a slot frees; `nearestPage`). Picking waits a microtask, so every page asked in a frame is laid out first.
  - Kept pixels hold one page per slot, so cleaning does not decode the page again.
  - `insideOf`'s flood fill no longer makes an array per pixel.
  - Pages ahead follow a new setting, Settings › Reader › Reading › "Load pages ahead" (`readerPagesAhead`, 1–15, default 6). Before this, long strip preloaded a fixed 6 and paged mode none. Translation and cleaning run for those pages before they are shown (`prepareTranslatedPage` in page_translation_overlay.dart):
    - Long strip (`multichapter_continuous_reader_mode.dart`) loads files and translations for the window.
    - Paged (`multichapter_paged_reader_mode.dart`) loads them only while translation is on.
    - Pages that leave the window are cancelled. Prepared pages queue behind the visible ones (distance 1e6 × pages ahead).
  - Where the time goes now: Vision ~1.5–2 s and Translate ~0.5 s per page (network); flat erase 30–60 ms; MI-GAN ~1.3 s a window on the simulator CPU (the device's Neural Engine should be far faster, not measured).
- Short sound effects are left as drawn (`leaveSoundEffects`, page_translation_text.dart): on a page mostly in one script, text of 4 letters or fewer in another script is not translated. Before, "ギョ" came out as "IKAN".
- One bubble's columns become one text (Knight Commander ch. 1 p.21–22, `build/qa-screens/columns-p22-joined.png`, `columns-p21-lobes.png`). A big "I'LL TEACH YOU" beside a small "JUST HOW WORTHLESS THE WEAK REALLY ARE." came out in 5 pieces ("I'LL" became "SAKIT"):
  - `_listItems` (google_cloud_translate.dart) cuts a Vision line at a gap far wider than the line's spaces (> 0.8 letter and > 4× its narrowest space). Vision had read "WORTHLESS THE" + "TEACH" as one line.
  - `_joinColumns` (page_translation_bubbles.dart) joins columns of one bubble (same area, or only paper between) set side by side at sizes ≥1.3× apart. The column that starts higher reads first. It is lettered at the size of the column with the most letters.
  - Only one sentence run on across the columns joins. Lobes of a joined bubble that each end a sentence ("THEN COME AT ME." / "YOU WANNA FIGHT, DON'T YOU?") stay apart, and so do lists where neither ends one.
- Latin noises with no vowel ("TCH...!", "HMM", "PSST") are left as drawn (`_noise` in `leaveSoundEffects`). "TCH" had come out as "LIHAT".
- Context: Google's standard model translates each bubble alone, so whole bubbles (above) are the main fix. The Translation LLM option (Google Cloud setup) and AI Translate read the page's lines together.

## Not done
- Knight Commander p.11: "I'M HERE TO REPORT…" and "APPRAISE THIS FOR ME." are two bubbles but became one text with lines interleaved (Vision or grouping, not lettering). Not looked into.
- p.6 "ANDA AKAN" starts where an SFX ("HAAAH…") overlaps the bubble's top.
- Size, not font: an oval's measured inside can be narrower than its original text (Knight Commander p.4 "ANDA MEMBAHAYAKAN": inside 140 px, text 150 px), so a longer translation is lettered small. Fixed (`build/qa-screens/knight-size-p3-4.png`, `knight-size-p6.png`, `knight-size-p11.png`):
  - The cleaner also returns `wide`: the largest box of the text's own shape grown from its middle, corners checked on the paper.
  - Lettering tries `inside` and `wide` and keeps the larger type. `wide` is accepted at 85% of the text's area, so it is used instead of the fallback that ran past the outline (p.11).
  - Rooms keep half a letter (`inside`) or one letter (`wide`) off the sides.
  - A word too wide even at the floor is narrowed (down to 0.55), then lettered smaller, and is never broken. The widest word keeps 2% spare (`_spare`), because a word that fits exactly broke when drawn.
- (Done 2026-12-08) The model is hosted as pre-release `clean-model-v1` on kuchie-app/Kuchie. The asset's checksum matches `CleanModel.sha256`.
- Not yet tested with a real AI Translate key (Google Cloud was tested).
- A credit row's role and name are translated as one text ("Quality Shinigami" became "Shinigami Berkualitas"). Translating each line on its own would fix it.
- Faint traces of the old letters are sometimes left at the edges of erased text.
- A title over art can come out with a dark outline and light ink (Doujindesu cover). Check the rim/ink choice.
- A fast fling past the pages-ahead window still shows the spinner on the page it lands on.
- Cleaning could start right after Vision reads the page, before Translate answers (~0.5 s saved); not done.
- MI-GAN speed on a real iPhone not measured.
- Indonesian hyphenation is not done.
- Several text blocks in one bubble: side-by-side columns are joined now (above); other splits (a line Vision cut mid-sentence over two areas) still share one inside box.
- iPad 6 (iOS 16.4) speed and memory have not been measured.
- A row that does not fit even at the smallest size still spills a little (Asura links box: "PEMBARUAN SECARA LANGSUNG" runs past the box's bottom edge).
- Names and logos: Google translated the name "HELIX" as "SPIRAL", and a half-read Korean logo (템빨) is erased and lettered as "EDIA".
- Not yet tested with sources in Japanese, Chinese, Spanish or French. MangaDex English → Indonesian works. MangaDex and Doujindesu need the VPN (without it the ISP's DNS answers 202.3.218.137).

## QA notes
- Fixed on this branch (v2.4.1 bug, every extension): after a restart, a series known only from History showed "No pages found", and its reading progress went unsaved, until its source was browsed. `getChapterPages` and `modifyBulkChapters` in `local_manga_book_repository.dart` now fall back to History, as `_series` already did. Checked in the simulator; no automated test yet.

## How to test
Build for the simulator, serving the model locally from `python3 -m http.server 8765`:

    flutter build ios --simulator --debug --dart-define=KUCHIE_CLEAN_MODEL_URL=http://localhost:8765/MIGAN.mlmodel --dart-define=KUCHIE_QA_FAKE_TRANSLATION=true

Then open Library → Kuchie Demo → Resume.

## Owner rules
- Commit as RezaConz with no Claude trailers.
- No release or merge unless asked.
- Every fix goes into Local and Server mode.
- No code specific to one extension.
- Run targeted tests only.
