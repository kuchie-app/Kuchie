# Changelog

All notable changes to Kuchie are listed here. Versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

### Page bookmarks
- The reader's bookmark button bookmarks the page on screen, as many per chapter as you like. It used to bookmark the whole chapter; those bookmarks stay as they are.
- A chapter can still be bookmarked itself, beside its pages: from the chapter list as before, with a switch on top of the reader's Bookmarks panel, or with a toolbar button of its own (off at first).
- Bookmarked pages show as small marks on the page slider. Tap one to go there; a button then brings you back to where you were reading.
- Hold the bookmark button for all bookmarks of the series by chapter, with a small picture of each page. Edit takes them off.
- In the chapter list a ribbon before the name means the chapter is bookmarked; bookmarked pages are on the line below. Taking one off leaves the other. In the grid and Updates an outlined ribbon means only pages are.
- Works in Local and Server mode, without a connection too. Sync, backups and moving a series to another source keep the pages.

### Fixes
- On iPhone and iPad, Search my network looks again as soon as Local Network access is allowed. Before, it could end with "wasn't found" while iOS was still asking.
- Search my network waits long enough for a server on the default port when its first answer gets lost on the Wi-Fi.
- Find, beside the LAN address in the server settings, uses the same search. It gave each device only 50 ms before.
- Badges in the settings offers every choice of the Library's own panel: the unread badge as a count or plain, read progress bar, Continue reading button, source icon, language, and the badge layout. Its sample cover shows them too.
- On an iPhone on its side, the reader's bottom left button, such as the bookmark, takes its taps again. The edge for swiping back covered it.
- In Local mode's History, the menu of a chapter read online knows that it is bookmarked. It always offered Bookmark before.
- Changing the reading mode while reading stays on the page, also in a chapter read on into. Going between webtoon and single pages went back to where the chapter was opened, and saved that as your progress.
- Advanced in the reader's settings works after changing the reading mode there, and the bars come back when the panel closes.
- In webtoon mode, a jump to a page that is already on screen lands on it, also when a page above finishes loading at that very moment. Before, it could stop partway into the page.

## [2.7.0] - 2027-01-02

Kuchie for Android, your own comics, PDFs and books, a layout of its own on iPhone Duo, new Keiyoushi extensions that work again, and lighter reading on small iPhones.

### Android
- Kuchie runs on Android 7 and later, from the same code as the iPhone app: Local and Server mode, extensions, downloads, tracking, backups and the Continue reading widget, with Material 3 controls. Material You in Settings › Appearance takes the colours from the wallpaper.
- Extension APKs run inside Kuchie and are not installed as apps. Downloads go on after leaving the app, with one progress notification.
- Settings › Appearance › Highest refresh rate keeps the screen at its fastest, such as 90 or 120 Hz, on phones that hold apps at 60. It is off at first and only there when the screen can do more than 60.
- Page translation on the device reads Latin, Japanese, Korean and Chinese; Google Cloud and AI Translate work too. Clean translation redraws art behind text with the same models as on iPhone.

### Your own files
- Import files reads far more than CBZ and ZIP: CBR, CB7, CBT, PDF (also with a password), EPUB, MOBI, AZW3, FB2, DOCX, ODT, RTF, HTML, Markdown and TXT, in Local and Server mode. Pick several at once; one that fails says why and leaves the others alone.
- Share a file to Kuchie, or open it with Kuchie, and it opens at once.
- A large import shows that it is under way until it is done, and leaves no second copy of the file behind. Settings › Storage counts pages drawn from PDFs, and Clear cache removes them.
- Imported files have their own Files tab in the Library. Comics whose ComicInfo names the same series become one series.
- Books and documents open in a new text reader with text size, letters, spacing, four papers, pages or scrolling, contents, search and bookmarks. It goes on where you left off.
- Books can't run scripts or reach the internet. Files protected by their store (DRM) can't be opened. Formats are listed in docs/files.md.

### iPhone Duo and folding screens
- On iPhone Duo, buttons and tabs stand beside the page, in line with the camera, when it is closed or open in landscape. Other iPhones and iPads look the same as before.
- Settings › Reader › Bottom toolbar shows the buttons there as the reader does: in one column to drag up and down, with a line above those that go in the “…” menu.
- Lists, series pages and the reader keep their place when a screen folds, unfolds or turns.

### Extensions
- New Keiyoushi builds work again on iPhone and iPad. They installed, but every request ended with "The extension could not complete the request". Extensions convert once more on first use after this update.
- Kuchie no longer closes when an extension starts on devices with 3 GB of memory, such as iPhone XR. Extensions also use less memory there.
- Before extensions start, Kuchie checks that there is room for them. With too little left they get less, or say that they can't start, instead of closing Kuchie.
- An extension opens about twice as fast or better the first time after it is installed or updated.
- Genres and other filters that an extension reads from its site appear on iPhone and iPad. Reset in the filters asks the source again and shows new filters at once.
- Filters picked on the Filter page count from the first page of results. Before, they did nothing until the second.
- Extensions that run JavaScript or read their settings through the source work on iPhone and iPad.
- Install an extension from an APK file: Browse › Extensions › + › Install extension.
- Back from a source's settings returns to the source instead of leaving it. If something was changed there, the source loads again.
- Popular, Latest and Filter are no longer cut off on small iPhones in languages with long words: the row scrolls.
- On iPhone and iPad, Kuchie no longer keeps the processor busy after coming back from the background with extensions running. It warmed the device and used battery until the next request.
- With the same extension in two stores, updates come only from the store it was installed from. Update all goes on after one fails.

### Reader
- Paged reading uses far less memory on iPhones and iPads with 2 or 3 GB, such as iPhone 8, X and XR: very large scans are decoded at about twice the screen's sharpness instead of their full size. Usual pages and Original size are unchanged.
- Those devices also keep fewer decoded pictures at once, so iOS closes Kuchie less often.
- A series page scrolls lighter on iPhones without Liquid Glass and on Android: the blurred cover behind the title is drawn once instead of in every frame. It looks the same.
- Covers in the download queue, Recently downloaded and Storage are decoded at the size they are shown.
- Crop borders shows pages about ten times sooner and uses less memory.
- Very long strip pages open much sooner on iPhone and iPad, and long webtoon pages use less memory while scrolling.
- Translating a page no longer closes Kuchie when iOS 16 or 17 can't read it, or when a word lies outside its speech bubble. Very long pages are read with less memory on devices with 2 or 3 GB.
- A page that is still loading always shows its loading sign, and pages are loaded ahead.
- A chapter opened again shows its page at once until Kuchie is closed, also with a slow server. Before, it waited until the server had answered. If another device has read on meanwhile, the reader goes to that page.
- Closing the reader, the series page shows at once where you left off. Before, it waited until the server had saved it.
- In right-to-left languages the reader slides in and out from the side iOS uses there.
- In Local mode, the chapters read online last stay until Kuchie is closed, so opening one again downloads nothing. Before, only six did.
- The reader's bars come and go lighter. Every tap made all their glass buttons anew; now they stay, and the chapter list opens sooner, also with a thousand chapters. They are made once the reader has slid in.
- Keep screen on, rotation and brightness stay as set in the next chapter.
- The chapter button at the top of the reader stays in the middle for chapters without a web page, such as imported files. It slid to the right.
- Sharpen pages in the reader starts with how the page on screen came out, such as “This page: High”, on the toolbar and in the settings sheet. Nothing about it lies over the page. With the iPhone on its side, all levels are in sight without scrolling.
- Settings › Reader › Sharpen pages shows each level beside Off on one manga face, sharpened the way the reader does it, and says what the setting does.
- Every page under More lets its rows fade out behind the title, as Settings does: Extension stores, categories, tab order, server pages and others stopped at a hard edge. Lists under fixed buttons, such as Downloads, fade out below them.
- Going back from Google Cloud, AI Translate or Clean translation returns to Translation. Opened from More › Reader, one swipe closed Translation as well; so did a second quick back.

### Sync
- While a sync runs, pages show that they are loading instead of an error. A sync that breaks off keeps what came in and goes on from there.
- After disconnecting from a server, History shows covers as they arrive, without a pull to refresh.
- When the server stops answering, Kuchie goes on with this device's copy and returns to the server once it answers.
- When the server's sign-in runs out, Kuchie goes on with this device's copy as well, without a locked page. A new sheet asks for the password, with the name filled in; close it to sign in later.
- On the Connection page, the sign-in stands in one card with the other account rows: name, password and Test connection, with one Sign in button. Signed in and Sign out stand in cards too.
- Going from a server with a sign-in to one without no longer locks extensions, downloads and source settings as “no permission”. Covers from that server are also kept between launches again; they loaded anew each time. Phones already in this state mend themselves once the server answers.
- Counts on the Sync pages are never broken or cut off, up to millions of series, on the smallest iPhone and with large text. Inside the small devices in the drawings, a count that would get too small to read is shortened, such as 12K.
- The question mark on the Sync page explains how it works in a sheet, and the page under it stays as it is. Without a sync running, its drawing rests on devices with little memory.

### Appearance
- Filters, sorting, settings while reading and other panels have a new look: one solid dark grey (light grey with white cards in the light theme) instead of glass that took on the page's colours, with their rows on cards. Tabs, buttons and menus stay glass.
- In the Library's filters, every filter shows Any, Yes and No side by side, Reset stands there only while a filter is on, and Display shows each layout as a small drawing. The panel keeps its height between tabs and covers about half the screen, so the covers behind show what a filter changes.
- While the reader's settings are open, the page stays as bright as it is and the bars make way, so a change shows at once.
- The Custom theme uses exactly the colour you pick. Before, it was only a hint: white came out blue, and red pink. Where a colour can't be read on the page, such as white on white, only texts and icons take the nearest shade that can.
- A new colour picker: drag through the shades, tap a ready colour or type a code such as FFF or FFFFFF, and see it in light and dark before saving.
- The system's own menus and keyboard are dark or light as Kuchie is, also when the iPhone is set the other way. The theme row opens at the theme in use.
- On iPhones with Liquid Glass, the floating tab bar gets a little smaller while a list scrolls down and grows back when it scrolls up. It stays large with Animations off.
- Glass buttons, tabs and menus open without a hitch the first time: the system's icons for them are loaded in the background at the start, not while a page slides in.
- With very large text, tabs, counts on covers, the search field, filter choices and the chapter button in the reader are no longer cut off. Downloads scrolls its top part when there is no room for both it and the queue, such as with the keyboard open.
- Covers give way under the finger. The heart of a series and the reader's bookmark spring up with a light tick, and glass buttons that stand together react to the finger like single ones.

### Lists
- On iPhone and iPad, lists, pages and the back swipe follow the finger as soon as in iOS's own apps. Before, it had to move more than twice as far first. Taps, sliders and pinch to zoom work as before.
- Marking chapters read or unread, bookmarking and downloading show at once, in Local and Server mode, also for hundreds of chapters. Saving follows in one go; what could not be saved goes back with a notice. Undo and the reader's bookmark button answer at once too.
- Add to library, its categories and removing a series answer at once, in Local and Server mode. What could not be saved goes back with a notice.
- Continue reading follows a chapter you read again: with 23 as the furthest, going back to chapter 3 offers chapter 3, and 4 once it is finished.
- After many chapters are marked as read at once, Continue reading goes on after the furthest of them. A series read whole offered its first chapter.
- Marking whole series in the Library no longer asks every series' site for its chapters first.
- Scrolling a source or a series, and reading, take less work: bars and glass buttons are no longer drawn again at every step, covers are lighter, and the diagnostics log is written in the background. Everything looks the same.
- While many chapters download to the device, the Library is no longer read again after each one, so scrolling stays smooth.
- Libraries with thousands of series open and search much lighter: typing in the Library's search no longer stops the page at each letter, and covers already on the device are not looked up again at every reload. Long Updates, History and chapter lists are lighter too.
- In Local mode, checking a large library for updates no longer redraws the list at every chapter it finds, and Updates opens with the last list much sooner.
- In Local mode, downloading several chapters, adding extensions and their settings no longer ask for a server account while the server can't be reached.
- The first list you scroll no longer stops for a moment while the blur under the title is made ready.
- Touching the page right after tapping a category, or a tab in Browse, no longer goes back to the one before.
- The bar for selected series and chapters comes up from below instead of standing there at once, and so does the tab bar after it.
- That bar is calmer: smaller, thinner and softer symbols with more room between them, and a line after the count. Select all stands on it everywhere. Mark previous as read, and Mark as unread in the Library, are in its “…” menu.
- Selecting several series uses one bar on every list. The heart follows Default category, asks once for all, and leaves out series already in the library.
- Enter in Browse › Sources searches every enabled source.
- On iPad, Edit info, notes, Combine with and Recently downloaded have one bar instead of two.
- Texts that were still English are translated in all languages.
- Browse › Sources: the arrows beside Pinned let you drag your pinned sources into the order you want, right in the list, until you tap Done. Search asks them in that order too. Last used stands above them, and sources and extensions in several languages are called Multi instead of All. Pins are grey now, and Latest has its own icon instead of the one of Updates.
- Sources, Extensions and Migrate have the handle the Library has: hold it at the right edge to jump through a long list, also with more than a thousand extensions.
- Customize tabs: switching Labels no longer moves the page up and down, and the preview has the icons of the tab bar itself. Downloads has a new icon there on Liquid Glass.
- Adding a series to the library makes its heart bounce, with small hearts flying up from it. Lighter with light animations, and still when they are off.
- The reader opens and closes like every other page: the page under it stays in sight and moves along, where the screen used to go black at once. A new chapter slides over the one before it, without the black either.
- “No search results” stands at the same height in Sources, Extensions and Migrate. With the keyboard open, messages like it are in the middle of the room above it instead of under the title.
- In Server mode, hiding, renaming and deleting categories, pinning and hiding sources, a source's settings, and removing or moving many downloads at once show right away. What the server refuses goes back with a notice.
- The Default category can be left out of updates and automatic downloads. Kuchie showed the choice but never saved it.
- A server's download queue and other long lists build only the rows in sight, so thousands of them open at once.
- Notes show that they are being saved, and their page has the same back button as the others. Recommendations also load when a tracker can't be read.
- An imported file has no WebView button, and deleting a chapter in Local mode no longer mentions a server.

## [2.6.0] - 2026-12-19

Sharper pages, a Continue reading widget, and trackers that work in Local and Server mode.

### Reader
- Sharpen pages: Off, Auto, Low, Medium or High, in Settings › Reader, the reader's settings sheet and a new toolbar button. Auto is the default and sharpens only pages shown larger than their own pixels, so pages at their own size cost nothing extra.
- Each page is sharpened once on the GPU and kept. JPEG blocks and noise are not boosted, and lines get no halo. Translation still reads the original page.

### Widget
- Continue reading widget for the Home Screen (small, medium, large) and the Lock Screen (rectangular, round, one line). It shows the latest series from History with cover, chapter, progress and new chapters; a tap opens the reader where you left off, or the next chapter when one is waiting.
- Medium and large show a shelf of covers or a list, chosen in Appearance › Continue reading widget, with a live preview.
- With App lock or Secure screen the widget only says Kuchie is locked. It costs nothing while no widget is placed. iOS 16.2 and later.

### Tracking
- Trackers live in the app and work in Local and Server mode: MyAnimeList, AniList, Kitsu, MangaUpdates, Shikimori, Bangumi, MangaBaka and Comick. In Server mode Kuchie sends progress itself; bindings already on the server are left untouched.
- Opening a tracked series checks the tracker once per launch. When the tracker read further, Kuchie asks before marking those chapters read.
- New Tracking sheet: one card per tracker with chapters read, status, score and dates, and a menu to open, refresh, change, make private or remove.
- Marking chapters read in Local mode updates trackers too; bulk mark-read sends them one series at a time.
- Binding or removing a tracker no longer freezes the series page. One tracker failing no longer stops the others, and a used sign-in token is never sent again.

### Extensions
- Extensions built on extensions-lib 1.6 (new Keiyoushi builds) load again; before, every new build failed.
- Pages the runtime sends without an image type load instead of showing "Page didn't load".
- Extensions load in turns again, as in 2.5.1. An app update keeps converted extensions, so the first launch after an update no longer converts each one again.

### Fixes
- Swiping back from a Translation page (Google Cloud, AI Translate, clean model) returns to Translation, not More.
- A running Local Updates check shows its progress instead of an empty page.
- Local History keeps the page count of chapters read online, so a finished chapter goes on to the next one.

## [2.5.1] - 2026-12-17

Taps and scrolls answer sooner, sync no longer hangs on "Syncing…", and More opens Appearance and Reader again.

### Feel
- Moved to Flutter 3.50.3: every tap, drag and scroll answers a frame sooner. A page let go past its end springs back as in iOS.

### Sync
- A series the server cannot take, such as one whose extension it lacks, no longer keeps sync on "Syncing…". Its changes wait on this device until the server can take them; the rest is sent and cleared.
- More's Sync row shows only "Off" or the method in use, such as "Suwayomi". The time and progress stay on the Sync page.
- While a server is connected, the cloud after the Library, Updates, Browse and History titles opens the Sync page. Without Liquid Glass the cloud shows too.

### Fixes
- More → Appearance and Reader opened the Library tab while a server was connected. They open their own pages again.
- Browse → Extensions and Migrate show their list at once instead of an empty page first, also with thousands of extensions.
- The empty-page face sits at the same height on every page.
- Library → Display mode's grid previews show two whole rows of covers again instead of covers cut off at the bottom.
- Reading mode and Tap zones start on "Default". Default still reads as Webtoon with no tap zones, as before.

## [2.5.0] - 2026-12-15

Clean page translation, combined sources, Mihon backups, the whole app in 41 languages, and settings in the iOS style.

### Reader
- **Clean translation**: the original text is erased and the translation is lettered in its place, inside the bubble and at one size. Text over art is redrawn with a drawing model, LaMa or MI-GAN, picked on its own page with samples. The model is downloaded only after you agree.
- Translation is marked Beta. The page a chapter opens at is translated first. Translations of Local chapters are kept between visits.
- Title logos keep their look: brushed letters stay brushed.
- While a chapter loads, only a glass back button, the chapter's name and the page count show. The name sits in line with the chapter button and stays there once pages appear. The first page starts under the chapter's link, so the link never covers the art.
- Pull up at the top of a chapter for the one before. It loads above you without moving the page you are on.
- The chapter list is the chapter button's own iOS menu. The ... menu holds Share and Open in WebView, opening the chapter's own page.
- A page that still fails after its retries shows Retry, and failed pages try again when the connection returns.
- The webtoon strip draws pages two screens ahead, so a fast fling shows no blank page. Local chapters of up to 20,000 pages open.
- A suggestion at the end of a series opens on top of the reader, and back returns to the suggestions.

### Library and series
- **Combine sources**: put several sources of a series into one library entry and read on across them. Updates and History list it once. Scan for duplicates can combine all at once, and it works in both modes.
- **Series edit page**: title, alternative titles, author, artist, status, description, tags and cover. Notes show as a card and work in Local mode too.
- A series' page opens with its saved details at once, with placeholders while new ones load.
- Migrate from the series page through Global Search, also in Local mode.
- Libraries of 10,000 titles stay quick: chapter lists are saved, and cover and update work is paced.
- A chapter list is kept when a source suddenly lists nothing or an extension updates.
- Items per row drives every cover grid: 2 upright and 5 sideways by default. Covers are drawn as iOS library apps draw them.
- While selecting series or chapters the tab bar steps aside and comes back when the selection closes. The selection bar stays readable over bright covers.

### Local mode
- Tracking with MyAnimeList: sign in, search, bind, edit and upload progress, on the same screens as Server mode.
- Auto-download new chapters after an update check, with the same options as the server.
- Upcoming is predicted from the saved chapter lists.
- Big replies from extensions are read off the UI thread, so scrolling keeps its frames.

### Backup
- **Mihon backups**: create and import .tachibk files in both modes, beside the built-in backup. Category order and chapter links are kept, also for series waiting for their extension.
- The built-in backup keeps what was read and marked online.

### Browse, Updates and History
- Server Updates opens with the last list instead of loading from empty.
- History has larger covers and its own search bar. Browse shows a red update badge and opens on Sources.
- One More screen in both modes. A missing extension opens Extensions.

### Settings and look
- Settings in the iOS Settings style: plain rows, iOS switches, and pages with their own previews for Reading mode, Tap zones, Badges, Display mode, Storage and the Download Live Activity.
- Appearance → Animations: Automatic, Full, Light or Off.
- Content scrolls on under titles and tabs, blurring out.
- On iPad and a sideways iPhone, More shows the list and the page side by side.
- The whole app is translated into 41 languages.

### Web
- Links open in iOS's own Safari view. The in-app WebView gets Safari's page menu, with Translate Website, and says why a page failed.

### Fixes
- Back from a translation setup page returns to Translation.
- Turning Liquid Glass off no longer turns Pure black off.
- Opening and swiping back are smoother: list refreshes wait for the page to settle.
- Local mode: turning NSFW off in More → Extensions now hides NSFW extensions and sources.
- Local mode: "Remove from categories when removed" now applies when a series leaves the library.
- Local mode: Download ahead is in Download settings and saves the next unread chapters while reading.

## [2.4.1] - 2026-12-05

Google Cloud can translate with Translation LLM or with your AI service, and the iPad no longer freezes on the translation setup screens.

### Reader
- **Google Cloud → Translate with**: pick Standard (Cloud Translation, line by line), **Translation LLM** or **AI Translate**. Translation LLM gets a page's lines as one text, so each line is translated knowing the others and reads more naturally; it uses the same API key through Cloud Translation Basic and needs the Google Cloud project's ID. When the project cannot run it, pages keep being translated with Standard and **Test** says why. Translation LLM costs about $10 per million characters sent and $10 per million returned.
- **AI Translate** under Google Cloud: Cloud Vision reads the page and the AI service set up under AI Translate translates it, with the page before as context. Also on devices that cannot read pages themselves.
- On iOS 16 and 17, More → Translation now says pages can be translated with Google Cloud or AI Translate, not only AI Translate.

### Fixes
- iPad: opening Google Cloud, AI Translate or General from More froze the app. They open now, with their own back button.

## [2.4.0] - 2026-12-05

Translate pages: the text of manga, manhwa, manhua and comics is written over the page in your language, on the device with Apple Translation, or with your own key for Google Cloud or an AI service.

### Reader
- **Translate pages**: Settings → Reader → Translation reads the text on each page and writes it over the page in your language, for manga, manhwa, manhua, webtoons and comics in any language. It runs on the device with Apple's Vision and Translation; nothing leaves the iPhone. Pages already in your language stay as they are. Long press a page → Show original shows that page's original text (both pages of a spread), and the Translation button's Show original does it for every page.
- Apple Translation needs iOS 18 or later. On iOS 16 and 17 pages can still be translated with Google Cloud or AI Translate; without it the option is shown but switched off, with the iOS version it needs.
- **More → Translation**, right under Reader, and a **Translation** button on the reader's bottom toolbar: switch it on or off, pick the languages, or show the original for a moment.
- **Translate from** detects each page's language, or can be set to one language when detection gets a series wrong. **Translate to** follows the app language or any language you pick.
- **AI Translate**: Settings → Reader → Translation → Translator can use an AI service with your own API key instead of Apple Translation. It works with any service that speaks the OpenAI chat format: Google Gemini, OpenAI (ChatGPT), Anthropic (Claude), DeepSeek, OpenRouter, Groq, Mistral and xAI are ready to pick, and **Other** takes any address (Ollama, LM Studio and more). Paste the key, pick a model from the service's own list, add your wishes (keep honorifics, a casual tone) and press **Test** to see a sample before saving. Each page goes out as one request with the page before it as context, so names and sentences that run across pages stay consistent. Only the text read from the page is sent, straight from the device to the service you chose; never the images. The key stays in the device's keychain. A free plan's "too many requests" is waited out; when a page still fails, its retry button says why (key refused, quota used up, model not found).
- **Google Cloud**: Settings → Reader → Translation → Translator can also use Google Cloud Vision to read each page and Cloud Translation (Basic, v2) to translate it, with your own API key. The key may be limited to just those two APIs. Long strips are read in slices, the key goes in a request header (never in the address) and stays in the device's keychain. It works on any iOS version, also without on-device text recognition. Google's free monthly quota covers 1,000 images and 500,000 characters; a long strip counts as several images, and a translated page is never sent again. **Test** checks both services and names the one that refuses the key.
- A Google Cloud key for Vision and Translation entered under AI Translate → Google Gemini is refused by Gemini; the error now says such a key belongs under Translator → Google Cloud.
- Translations fill the whole speech bubble or caption box in its own colour, so no original text shows through. Lines of one bubble are translated together, words are never split, and translations never cover each other.
- Text written straight over the art, such as vertical Japanese captions, gets a small label just around its words. The original letters underneath are frosted so they cannot be read, while the drawing still shows. Columns of one caption are translated as one sentence, and labels of columns standing close together step aside instead of covering each other.
- A page's bubbles are translated together, in reading order, so each line is translated with the lines around it (who is speaking, what came before). If the result can't be matched back to the bubbles, each bubble is translated on its own.
- A page whose translation fails tries again by itself, then shows a retry button instead of a spinner that disappears with nothing on the page. A failed language no longer stays blocked until translation is switched off and on.
- Fewer missed lines: the last lines of a bubble are no longer skipped.
- Translations no longer cover each other where speech bubbles or caption boxes are drawn over one another, or where a long translation finds no free room: the space between them is split and the type gets smaller only there.
- One type size for a page's dialogue, as a letterer would, instead of a different size in every bubble. A title or sound effect with plenty of room is only a little larger.
- Google Cloud translates with the page's language instead of guessing it per line, so short lines such as "Ha..." or "Oke" are no longer taken for another language. A sound effect in another script is still detected on its own.
- A page mostly in one script, such as an English page with one sound effect in kana, is no longer taken for the other language.
- Lighter on 2 and 3 GB devices: a very large page or long strip is scaled down before it is read, instead of using hundreds of megabytes or being skipped. Google Cloud pages are decoded by the system, faster than before, and downloaded pages now get their speech bubbles filled in their own colour too.

## [2.3.1] - 2026-12-05

Fixes for 2.3.0: going back from More, the incognito banner on iPhones with a Dynamic Island, and the progress of Update all.

### Fixed
- More → Downloads opens a page with a back button to More, instead of the Downloads tab with no way back.
- General → Customize tabs goes back to General again, not straight to More.
- The incognito banner on an iPhone with a Dynamic Island sits below the island instead of under it.
- **Update all** shows its progress until the end: each extension says Queued, Updating or Updated, the button counts "Updating 2/5", and it stays shown after switching tabs. If one fails, the others still update.
- The refresh button in Extension stores and pulling down in Extensions ask every store again, so a new version shows without restarting Kuchie.

## [2.3.0] - 2026-12-05

A new reader toolbar and reader settings, an iPhone layout for reading on its side, tabs on top for iPad, suggestions after the last chapter, and a safer first sync. The extension runtime uses less memory, for 2 GB devices.

### Reader
- Settings → Reader is a short page with sub-pages: tap zones (with pictures), toolbar, side padding per orientation, paged, webtoon and advanced. New: page curl, hold to scroll, a scroll indicator, a choice of swipe back, skip duplicate chapters and a floating start button (off by default).
- **Bottom toolbar**: Classic, Compact or Custom. Custom is a board of two rows of six slots: add, remove and move every button, and move, resize or remove the page slider.
- The reader's controls are Liquid Glass, on iPad too, all in one colour that stays readable over white and dark pages. The seek bar can sit at the side as a vertical glass slider, left- or right-handed.
- Double tap zooms the strip to twice the size, as in paged mode.
- The chapter list shows more of each title and no longer says "Unknown" without a scanlator. Between two chapters of the same name from different groups, the transition names each group.
- During auto scroll a tap opens the controls again. The page number hides while the controls are open.
- Resume stays on the last chapter read when no chapter follows it, also from the Library's continue button right after the app starts.

### Suggestions after the last chapter
- After the last available chapter, the reader suggests more from the same source (its genres, title words, then what is popular there) and "More like this" from AniList, MangaUpdates and others. Also in Local mode, and on the series page. Each source can be switched off in Library settings → Series page; Reader → "Suggestions after the last chapter" turns the list off.

### iPhone on its side and iPad
- An iPhone on its side gets its own layout: tabs in the top bar, a two-column series page, and a one-line reader toolbar clear of the camera. The Library's sync cloud is a glass button top left.
- iPad has its tabs at the top instead of a sidebar, and an iPadOS round back button.

### Sync
- **First sync**: choose whose reading progress to keep (Merge both, From the server, From this iPhone) apart from which library to keep. A chapter read on either side stays read, and bookmarks, ratings, tags and notes merge instead of being overwritten. Kuchie says when a first sync would replace progress or remove nothing.
- An empty server is filled only after asking, and only with what it can read.
- Categories a sync creates show in Server mode at once; the Library reloads itself after a sync changed the server, and an empty category's Refresh asks the server again.
- More → Sync opens Kuchie's Sync page on every iPhone and iPad, so sync can be paused or disconnected everywhere.
- Away from the server, a series only the server reads says it needs the server instead of asking for an extension no iPhone can have.

### Library and Browse
- The extension's name on a series page opens that extension's list (Extensions when it isn't installed); WebView still opens the site.
- Notices across the app are a compact glass capsule above the tab bar instead of a bar across the screen; copying a title, author, tag or link confirms it with a check mark.
- Compact grid is the default display; grid titles have a readable scrim, covers keep one size, and a fast-scroll handle comes with long lists.
- Library search starts at its first result. Local categories can be reordered and hidden on the shared Edit category screen.
- The update bar is a pill above the tab bar; toasts and selection actions stay above the tab bar too.
- A new install leads from an empty Library to Browse, from empty Sources to Extensions, and from there to extension stores. Typed URLs are no longer changed by autocorrect.
- Settings: a Storage page, General leads with the common choices, a swipe theme picker and Live Activity previews.
- Downloads tell waiting from running and tick each chapter as it finishes.
- On a phone without Liquid Glass, a source page has search and one menu (display mode, settings, homepage), so the source's name fits on small screens.

### Local mode
- Local mode no longer asks a server for settings, track records, KOReader status or the search scope, and opens series with their last saved chapter list at once. "Delete download after reading" works again; bookmarked and imported chapters are kept.
- History opens titles that were read but never saved here.

### Fixes
- The extension runtime is set up to use less memory on 2 GB devices such as the iPhone 8 and iPad 6.
- The reader saves its page reliably.
- Moving a series between categories while the server is out of reach says so, instead of "Something went wrong".
- A cover the server cannot give in its new version keeps the last one instead of a broken image.
- Fixed a black block over Upcoming during the back swipe, a layout error when turning the phone in the reader, and the iPad status bar on dark themes.
- Shinigami is read through its normal extension.

## [2.2.0] - 2026-12-02

Local and Server now share the same screens, and chapters from the server can be kept on this iPhone.

### One set of screens
- The Local library uses the same screens as Server mode: Library, Updates, History, the series page, the reader, Browse, extensions, extension stores and migration.
- Library search filters in place with a link to global search, and empty categories stay visible with a count of 0 (can be turned off in Library settings).
- Browse: search in the top bar filters Sources, Extensions and Migrate.
- The series page shows each chapter's download progress and no longer shows a title bar when scrolling.
- Settings pages open without the tab bar; it shows on More only.
- The server connection lives in one place, Sync → Suwayomi server: More and Settings no longer list Connection separately. A signed-in account on a multi-user server still shows at the top of More.

### Save to iPhone
- While sync is on, a chapter's menu and the selection bar offer **Save to iPhone**: a copy in the Local library, taken from the server, for reading away from home or with sync off. A phone mark on the chapter shows it; **Remove from iPhone** deletes only that copy.
- **Downloaded chapters**: when connecting, choose where Download keeps chapters: on the server (the default), on this iPhone, or both. Change it later in Sync → Suwayomi server → Downloaded chapters. It replaces 2.1's "Downloaded chapters" checkbox, which now reads as Both.

### First run
- Onboarding no longer asks Local or Server: it opens on Appearance, then the Local library. A Suwayomi server can be connected later in More → Sync.

### Reader
- Reading progress follows the latest page, back as well as forward. A read chapter opened again keeps its read look but tracks the page of the re-read: the chapter list shows "Page X" and opening it continues there. Finished again, it starts from the beginning next time.
- At the end of a chapter with another one after it, a spinner and "Loading next chapter..." show while it loads, in the long strip and in paged modes, instead of a blank space the pages suddenly fill.
- In the long strip, touching the page to stop scrolling, or just after it stops, no longer opens the reader's controls; only a tap on still pages does.

### Look
- Buttons, Resume, the reader's seek bar, the chapter grid, badges and selected items use the theme's main color instead of a two-color gradient or the second accent.

### Fixes
- Connecting to a server on your home network no longer fails when iOS asks for Local Network access: Kuchie waits for the answer (up to 20 seconds) and then connects. Search my network waits the same way.
- Extensions whose search filters failed (minified ones) search again.
- Shinigami moves to its new API.
- Save to iPhone and "Keep on this iPhone" downloads take their pages from the current connection, also after reconnecting or signing in again.

## [2.1.0] - 2026-11-29

Connected to a Suwayomi server, Kuchie works as Kuchie 1.2.1's Server collection did again; without one, as its Local collection.

### Server mode
- While a Suwayomi server is connected and answers, the app shows the server's own screens, as in 1.2.1: its library with every filter, sort, display and group option, Updates read from the server at once, Browse with global search, the server's downloads, history, trackers and settings.
- Away from home, with sync turned off, or after disconnecting, the app switches to the Local library on this iPhone, and back when the server answers again.
- **Keep on this iPhone**: when connecting, choose what stays usable without the server: extension stores, extensions, library & history (on by default), and downloaded chapters (off). Kept on this iPhone continuously while connected.

### Faster
- Connecting shows each step as it goes (server, library, extensions with a count) and opens the server library at once; copying goes on in the background. On a library of 909 series: library and history in about 30 seconds, 17 extensions in about 35 seconds (three at a time), covers eight at a time.
- The Local library waits for a busy database instead of failing a sync.

### Still untested
- Background sync on a device, servers that require a login, tracker sign-in (OAuth) and the server's Live Activity.

## [2.0.1] - 2026-11-28

Connecting to a server now brings in its whole library. See [Sync with Suwayomi](docs/sync.md).

### Fixed
- **Sync said it was done while the Library stayed empty.** Series whose extension wasn't on the iPhone were skipped without a word. Connecting now installs the server's extensions on the iPhone first, so the first sync brings in every series.
- **Sync no longer resets reading positions on the server.** A chapter the server held at a page without a "last read" time was sent back as page 0 by the next full sync. If your server lost pages this way, they come back from a backup of the server.
- A chapter the server can't open says why, instead of "the server can't be reached".

### Every series of the server
- **Needs server**: a series no extension on the iPhone reads still joins the Library, dimmed and labelled. Its page lists the server's chapters and reads them through the server; marks and reading sync. Once its extension is installed, it becomes a regular series with the same progress.
- **Shinigami** syncs both ways with the built-in source: the server's Shinigami series open on the iPhone, and the iPhone's go to the server.
- Extensions the server lost (uninstalled while its library still has their series) are found in the stores on the iPhone and installed on both with one tap. Sources no store lists are reported on the Sync page.
- Covers from the server appear in the Library as they arrive.

### Turn sync off, and lighter
- **Off** on the Sync page turns sync off with the server kept; **Turn sync on** combines what changed on both sides meanwhile. Nothing reaches the server while it's off.
- A full sync asks the server for six chapter lists at once: about 10 seconds for 900 series instead of half a minute.
- **Updates** with a large library shows how many titles it has checked and the new chapters as they are found, and reuses its last check for three hours instead of asking every source again on each visit or after each sync. Refresh still checks at once.
- The Sync page's extension comparison is kept for five minutes, and the stores here are read again for source ids at most once a day.

### Server tools on iPhone
- While sync is on, **Sync → Suwayomi server → Advanced → Server** opens the server's settings, download settings, tracker logins and backups. **Manage trackers** in a series' Tracking sheet signs in.
- Extension rows in Browse show where an extension is installed: iPhone, Server, or iPhone + Server.
- Downloads on the server show in the Live Activity.

### Still untested
- Background sync on a device, a server download finishing from a real source, and servers that require a login.

## [2.0.0] - 2026-11-28

Kuchie 2.0 has one library, on your iPhone, and syncs it with a Suwayomi server when you have one. See [Sync with Suwayomi](docs/sync.md).

### One library
- The Local library is Kuchie's only collection on iPhone. The choice between Local and Server, and the switch in Library and More, are gone.
- The first screen offers **Start here** or **Add a server**, which opens the Sync connect flow once your library is up.

### Sync with Suwayomi
- **More → Sync** connects a Suwayomi server. Kuchie compares both libraries before changing anything and asks how to combine them only when both hold different series: merge, use the server's, or use the iPhone's.
- Two-way sync of library, categories, read and unread, last page, history, bookmarks and reader settings per series. Rating, tags and notes start off, and turn on by themselves when the server already has them from Kuchie's Server mode.
- Conflicts resolve on their own: a change on one side wins, and when both changed, reading wins over removing, read wins over unread when the times are unclear, and the furthest page is kept.
- Series the server doesn't have are added to it. Imports, Kuchie repository sources and the built-in Shinigami source stay on the iPhone and are listed under **Needs attention** with the reason.
- Syncs when Kuchie opens, when the network comes back, shortly after reading, on pull-to-refresh in the Library, and in the background when iOS allows. The cloud next to the Library title shows the state; away from home, changes wait quietly.
- **Sync log** lists the last 200 syncs. **Advanced** turns each kind of data on or off and sets a backup address.
- Extensions that differ between the iPhone and the server are suggested; installing one on the iPhone installs it on the server too.
- **Tracking** for a synced series opens the server's trackers, so progress is never sent twice.
- **Disconnect** keeps everything on the iPhone and can save the server's chapters first.

### Downloads and reading
- While sync is on, **Download** saves chapters on the server. **Save for offline** keeps a copy on the iPhone, taken from the server when it has one. Chapters show whether they're on the iPhone, the server, or both.
- Chapters open from the iPhone's copy, then the server, then the source, so a chapter on the server still opens away from home.
- **Move to server** sends chapters saved on the iPhone to the server, deleting the iPhone's copy only once the server has every page.
- Downloads shows the server's queue with retry for failed chapters.

### Known limits
- Background sync relies on iOS scheduling it; opening Kuchie always syncs.
- Server tools (server extensions, backups and settings) are in Suwayomi's WebUI.

## [1.2.1] - 2026-11-26

### Downloads
- **One Downloads page per collection**: More › Downloads shows the server's queue in the Server collection and this iPhone's queue in the Local collection. The Server and On device tabs are gone.
- **Recently Downloaded** at the top lists titles with saved chapters, newest first and grouped by day. Tap one to open it; in the Local collection, hold it to delete its downloads. Server titles are ordered by when Kuchie saw them finish, or else by when the server fetched the chapter.
- **Pause/Resume** and **Concurrent downloads** buttons sit above the queue.
- **Download settings** (the gear in Downloads, or Settings › Downloads) has Concurrent downloads, Background Download and Delete download after reading, with a help button that explains each one. The server's own options (download location, CBZ, auto-download, download ahead) follow below them.
- Local collection: up to 5 chapters can download at once.
- Local collection: **Background Download** keeps downloading for the short time iOS allows after you leave Kuchie. When that ends, or with it off, the queue pauses and picks up again when you return, instead of chapters failing.
- On-device download settings for Server series are no longer listed in Settings.

### Settings and navigation
- Page titles and tabs no longer hide behind the Liquid Glass back button. This fixes Settings, Downloads, Tracking, About, the category and duplicate pages, account pages, extension info, source pages, recommendations, update errors and migration.
- A series' title shows in the bar again when you scroll its page.

## [1.2.0] - 2026-11-26

### Manga details
- **Always up to date**: opening a series shows the stored chapters right away, then checks the source in the background. A line above the chapters says "Refreshing", then "No new chapters found", how many are new, or that the check failed.
- **Pull to refresh**: pull the page down to check again. The page stays lowered with the arrow spinning until the check finishes, and the cover stays on screen while a new one downloads.
- The whole page scrolls as one, from the cover down to the chapters.
- Long titles stop at two lines; tap to copy the full title, hold to search it.
- **Add to library** asks which categories to use, with nothing ticked, and files the series under every one you pick. In the library, the button reopens the list with the current categories ticked: change them to move the series, untick all to remove it. Adding is faster.

### Reader
- **Settings are app-wide**: tap zones, tap inversion, padding, rotation and reading mode changed while reading apply to every series and to Settings. Tap zones are **off** by default.
- No more page menu from a thumb resting on the screen or a touch that stops a scroll; hold still for a moment to open it.
- No pop-ups while reading. In Server series, chapters run on like one long strip, with a quiet "Finished / Current" marker between them and a short note after the last one. Local series show the same marker and open the next chapter from a button.
- Pages load behind a muted Kuchie brush mark with the page number. If nothing arrives for 20 seconds, **Retry** appears.
- Swipe from the left edge to slide the reader away and land on the series page.
- In Webtoon, jumping to a page already on screen (the slider or page buttons) lands exactly on it, also right after pages above it finish loading. It used to stop part of a page off.

### Browse and Library
- Source pages: the large title folds into the bar, pull down to reload, and the search field spans the page. After a search, its tab stays while you switch to Popular or Latest, until you close the search.
- The tab selection in Library, Browse and Downloads follows your swipe.
- Empty screens show Kuchie as a text face, `( ` ` )>`, instead of the old artwork.

## [1.1.0] - 2026-11-20

### Reader
- **Smooth scrolling in Webtoon and long strip**: a page that finished loading above the screen used to make the reader jump back to it, rebuild every page (a black flash with a spinner) and stop the fling. The strip now only shifts by the page's size change and keeps the fling going. One-finger drags use native iOS scrolling at 1x, and a tap no longer leaves the strip stuck mid-bounce.
- Local chapters read online fetch a few pages ahead, so fast flings land on loaded pages.
- **Swipe right from the left edge** closes the reader and returns to the manga.
- **Settings** are one short sheet, as in Tachimanga: reading mode, rotation, tap zones (shown as pictures, with invert and page animation), background, side padding, crop borders and auto scroll. Everything else is under **Advanced**.
- Server and Local readers share the same top bar, bottom bar, menus and tap zones.

### Manga details
- **Resume** opens the chapter you read most recently, at its page; once that chapter is finished, the next one after it.
- Both collections show the same actions: **Add to library**, **Tracking** and **Web View**. Downloading is on the server only; the save-to-device buttons are gone from server series (copies already on the device can still be removed).
- Under the tags: your **rating**, then **notes**, categories and your own tags.
- Chapters show whether they are read, bookmarked or saved, and how far you got (Page 12 of 40). List, grid and filter buttons share one style.
- Tap the title or author to copy it; press and hold to search it.

### Browse
- Sources show **settings** (when the extension has them), **pin** and **Latest** buttons.
- Installing or updating an extension starts right away. Only an APK signed with a key other than its store's still asks first.
- **Migrate** in the Local collection lists the sources of your library with a count; a source lists its series, each with Show entry and Migrate.
- A source's page keeps its covers visible behind the collapsed title and filters.

### History, Updates and tabs
- **History** opens the manga, shows time read and when, and has a delete button (Local). Covers of Local series are kept on the device.
- **Updates** in the Local collection list each new chapter with a save button, a summary banner and an updates summary.
- **Customize tabs** (Settings › General): choose the tabs, drag them into order and show or hide labels.
- Lists in Library, Updates, Browse and History no longer end under the tab bar.

### App
- Kuchie uses the iOS system font (SF Pro).
- Extension stores download faster, Hitomi, Doujindesu and Danbooru open and load their covers, and Local network permission problems are explained.


### App icon
- **Bookmark Scarf** is now the default icon. The others are named after what they show: **Kiri**, **Frame Peek** and **Paper Seal**. Open Frame was removed.
- The image upload under "Use your own image" is gone: iOS cannot set an app icon from a picture. The sheet now walks through making a Home Screen shortcut in the Shortcuts app.
- Icon, Live Activity and design asset files have English names. Saved Live Activity styles carry over.

### Both collections
- Connecting to a server: when a local address (192.168.x.x, 10.x, .local) cannot be reached on iPhone, Kuchie now says that Local Network permission is the likely cause and offers **Open Settings**; Safari has its own permission, so it can open the address while Kuchie cannot. Search my network shows the same hint when it finds nothing.
- Search my network scans the Wi-Fi subnet. It used to take the first private address, which on an iPhone can be the cellular (`pdp_ip`, often 10.x) or VPN interface.
- **More** lists the same rows in the same order in Local and Server: Incognito mode, General, Appearance, Library, Reader, (Sync, Tracking on Server), Extensions, Backup & Restore, Security and privacy, Reading Insights, Downloads, then Settings (Server), Share, Help and About. History is no longer repeated there (it is a tab).
- **Reading Insights**: total reading time and time per title, counted in both readers while they are open (not in Incognito mode). History rows show each title's reading time.
- **History** works the same in both: tapping a cover opens the manga, tapping the row continues reading, Back from the reader lands on the manga page, and long-press opens the row's actions.
- **Downloads**: the queue has a Pause/Resume button and Clear in the toolbar in both collections.
- **Security and privacy → Disable content sharing** blocks sharing manga links, pages and covers.

### Local collection
- **General** holds the app language, **Storage** (space used by downloads per title, extension cache and saved covers, each clearable) and **Advanced** (Clear cache; Network: Clear cookies, Bypass Cloudflare automatically, Clear Cloudflare pop-up mutes, User agent; Troubleshoot).
- **General** also has **Default tab** (or the last opened tab).
- **Library**: the filter button opens Filter (unread, downloaded), Sort (alphabetical, last read, unread, total chapters; tap again to reverse) and Display (grid or list, items per row, unread and downloaded badges). Covers show how many chapters are saved. The ⋯ menu can open a random title.
- **Library** settings: Edit categories, Show number of items, Display mode, Items per row, Unread and Downloaded badges. **Extensions** settings: extension stores, Source settings and 18+ extensions. **Downloads** settings (gear in Downloads): Delete after reading.
- **Backup & Restore** is a page of its own: create or restore a backup, automatic backups (frequency and how many to keep, run when Kuchie opens) and the backups kept on this iPhone (restore, save to Files, delete).
- History rows show when (time today, Yesterday, days ago) and have a delete button with confirmation; the toolbar has an Incognito button.
- **About** shows the version, update check, release notes and licenses.
- **Security and privacy** (both collections): App lock with Face ID, Touch ID or the passcode, a lock delay, and Secure screen to hide Kuchie in the app switcher.
- **Advanced → Network**: Bypass Cloudflare automatically (on/off), Clear Cloudflare pop-up mutes, User agent and Clear cookies. When a hidden Cloudflare check needs a tap, Kuchie asks you to verify, and you can mute the question per site.
- A source's browse page has a large title that collapses into the navigation bar, with Popular, Latest and Filter pinned under it.
- History shows covers for titles read online, including covers an extension served through the runtime. Reopening a chapter from History shows progress while the source loads.

### Browsing and reading
- **Source filters**: Filter on a source's page opens the extension's own filters (sort, status, type, genres and others) in the same sheet Server sources use, with Reset and Filter. The Filter button shows how many are set. Sources without filters still choose between Popular and Latest.
- Sources with settings have a settings button on their row in Browse.
- Extensions: the Extensions tab shows how many updates are waiting, and the updates section has **Update all**. An update that needs you to trust a new signer is left for a single update.
- Installing an extension confirms with a snack bar and an **Open** button, and shows a spinner while it works.
- Long-press a cover in a source to add it to or remove it from the library (with Undo). Titles already in the library carry an **In library** badge.
- Sources are grouped by language with your own language first, then alphabetically.
- **Save to device** offers the next 1, 5 or 10 chapters, all unread, or all chapters.
- History shows one row per series; a row's menu has **Remove from history**, and the toolbar has **Clear history**.
- In History, tapping a cover opens the manga; tapping the row continues the chapter, and Back from the reader returns to the manga instead of History.
- The manga page's **Resume** button also counts chapters read online, so it continues the chapter History shows.
- Downloads show covers in Queue, and **On device** lists one row per title (tap for its chapters, long-press to delete them all).
- Extension stores: a store's web page (such as yuzono.github.io/extensions) or a `mihon://` link can be added directly. A retired store that only lists "update/migrate" notices (the old Yūzōnō manga-repo) is refused with an explanation and an **Add Keiyoushi** button, and notice entries are hidden from other stores.
- **Updates** counts only chapters a source added since the last check, instead of every chapter of a newly added title, and shows covers.
- When a source or chapter fails, the message says why (the extension's own error, a site block with a WebView button, a slow source), instead of "Could not load manga" or "Something went wrong".
- Search fields no longer autocorrect titles (typing "Honeytoon" became "Honeymoon").
- App lock explains why it stayed off when the device cannot verify you.

### Performance
- Measured on an iPhone 15 (Profile build, 35 s of fast scrolling through the 1,700-entry extension list): median frame build 1.95 ms and raster 0.92 ms, 99th percentile 4.6 ms and 1.8 ms, and 2 of 2,411 frames over the 16.7 ms budget (the first frame of opening the list). Idle CPU about 3%, which is Flutter's profile-mode sampler; memory about 210–225 MB.
- A source's page, Server source lists and Server Updates no longer redraw 60 times a second while idle. The paging package kept its next-page shimmer built far below the screen whenever another page existed; it now shows only while a page is loading. Idle CPU on a source page in the Simulator went from about 24% (180 frames every 3 s) to about 1% (0 frames).
- Library, History, Downloads, Updates and the manga page no longer check the disk for each cover while they build or scroll; kept covers are listed once in the background.
- List covers decode at row size, and library sorting works out each title's keys once instead of on every comparison.

### Extension runtime
- Page images and covers from sources behind Cloudflare load again (Danbooru's image server answered 403; some Doujindesu covers stayed blank). The runtime's image proxy pinned image requests to HTTP/1.1, and Cloudflare refuses a browser user agent over HTTP/1.1; image requests now negotiate HTTP/2 like the extension's other requests. Checked on an iPhone 15 with Danbooru and Hitomi (Cursed Yūzōnō), and on the Mac with Doujindesu, Kiryuu, MangaPill and WestManga.
- The runtime applies Kuchie's user agent before it loads an extension, so the headers an extension builds once on load carry it instead of the runtime's desktop Firefox default. Page downloads also send it when the extension gives no user agent of its own.
- The default user agent is now this iPhone's own (Settings → General → Advanced → User agent). Danbooru shows a Cloudflare check to desktop browsers only, and it matches the browser Kuchie opens to pass a check.
- `prepare.sh` now makes Xcode recompile the runtime bridge. Running it after a first build used to give an app that embedded OpenJDK but reported "Extensions need the extension runtime, which this build does not include".
- **Simulator**: Debug builds start (or refresh) the extension runtime on the Mac during the Xcode build, and the app finds it on its own. Installing and opening extensions works from Xcode, `flutter run` or the Home Screen icon, with no environment variables.
- APKs translated to JVM classes are cached on the device, so reopening an extension after Kuchie restarts skips the slowest step.
- The runtime starts in the background when Browse opens or the Local collection starts, and loads the extensions behind recent History entries.
- After iOS suspends Kuchie, the runtime reopens its listener instead of failing with "runtime unavailable". A start that takes long now gets three minutes, and the message says to try again instead of claiming the build lacks the runtime.
- The JDK image is no longer re-verified on every start; extension classes are still verified.

## [1.0.0] - 2026-11-16

First public release.

### Collections
- Choose **Local** or **Server** at first launch and switch any time; each collection keeps its own library, history and downloads.
- **Server**: Suwayomi libraries, updates, history, download queue, trackers, migration and backups, with network discovery and no-auth, basic or UI-login servers.
- **Local**: import CBZ/ZIP archives and image folders, Kuchie extension repositories, and offline chapters saved on the iPhone.

### Mihon extension stores
- Add any store Mihon accepts: v2 indexes (`index.pb` protobuf or JSON, gzipped or not, with `extensionListUrl`), `repo.json` with `index_v2`, legacy `index.min.json`, and `mihon://` / `tachiyomi://add-repo` links. Tested with Keiyoushi, Suwayomi and Yūzōnō stores.
- Every APK's Signature Scheme v2/v3 signature is verified. APKs signed by their store's key install directly; others install only after you trust their signer, as in Mihon. Tampered APKs, plain-HTTP stores and stores that change their key are refused with a clear message.

### Reader and app
- Paged and continuous reading modes, chapter-to-chapter reading and page actions. Webtoon (continuous vertical) is the default.
- The page slider starts at page 1 on the left in every reading direction.
- Live Activities and Dynamic Island for downloads, Liquid Glass controls on iOS 26, themes, alternate app icons and 20+ languages.
- The in-app update check and project links point to github.com/kuchie-app/Kuchie by default.

### Fixed
- History showed the resume page one lower than the reader (for example 1/18 while reading page 2).
- Library category filters could notify listeners while a widget was building, which Riverpod forbids.
- Release logging, HTTP client leaks and startup crash handling.

### Extension runtime and compatibility
- The embedded runtime is M-Extension-Server v1.0.8.1, built for iOS with three Kuchie patches (extension user-agents, detached views, WebP and bitmap pixels). Release IPAs include it.
- Cloudflare challenges are solved in a hidden WebView, using Mangayomi's remote WebView bridge.
- **Source settings** for extensions that offer them (server addresses, logins, languages, mirrors).
- Untrusted APKs (not signed by their store's key, or from stores without a SHA-256 key) install after you trust their signer, as in Mihon. Anime extensions and unsupported extension-lib versions are left out, as in Mihon.
- Fixed: UTF-8 requests to the runtime, full chapter data for page lists, empty URLs, large catalogues, long APK loads, and the 32-store limit.
- Tested against 80 public stores and 211 extensions with Suwayomi-Server as a reference; see docs/extension-compatibility.md.

### Known limitations
- Some extensions apply a changed setting only after Kuchie restarts, as in Mihon.
- Extensions built for Mihon forks (Komikku, Kotatsu, novel readers) need APIs Mihon does not have.

[1.0.0]: https://github.com/kuchie-app/Kuchie/releases/tag/v1.0.0
