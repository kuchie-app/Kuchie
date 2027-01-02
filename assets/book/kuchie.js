// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

// Kuchie's side of the book reader. The app serves this page and the open
// book, and calls `kuchie.*`; this page answers with `tellApp`.

import './foliate/view.js'
import { EPUB } from './foliate/epub.js'
import { MOBI } from './foliate/mobi.js'
import { unzlibSync } from './foliate/vendor/fflate.js'
import * as CFI from './foliate/epubcfi.js'
import { relativeSizes } from './clean.js'

const tell = globalThis.tellApp
let view
let look = {}
let lastSection = 0

// --- The book's bytes -----------------------------------------------------

const pathTo = name => `book/entry/${name.split('/').map(encodeURIComponent).join('/')}`

const decodeText = buffer => {
    const bytes = new Uint8Array(buffer)
    const label = bytes[0] === 0xff && bytes[1] === 0xfe ? 'utf-16le'
        : bytes[0] === 0xfe && bytes[1] === 0xff ? 'utf-16be'
        : /^[^>]*\sencoding\s*=\s*["']([\w.:-]+)["']/.exec(
            String.fromCharCode(...bytes.subarray(0, 200)))?.[1]
    let text
    try {
        text = new TextDecoder(label ?? 'utf-8').decode(buffer)
    } catch {
        text = new TextDecoder().decode(buffer)
    }
    // It goes on to the page as UTF-8, and must not say otherwise.
    return text.replace(/^(\s*<\?xml[^>]*?)\s+encoding\s*=\s*["'][^"']*["']/, '$1')
}

const sha1 = async text => {
    const hex = await globalThis.flutter_inappwebview.callHandler('sha1', text)
    return Uint8Array.from({ length: hex.length / 2 },
        (_, i) => parseInt(hex.substr(i * 2, 2), 16))
}

const openEpub = async () => {
    const sizes = new Map(Object.entries(await (await fetch('book/names')).json()))
    // Books made on Windows name their files in another case than they use.
    const lower = new Map(Array.from(sizes.keys(), name => [name.toLowerCase(), name]))
    const find = name => sizes.has(name) ? name : lower.get(name?.toLowerCase())
    const load = async (name, read) => {
        const found = find(name)
        return found == null ? null : read(await fetch(pathTo(found)))
    }
    return new EPUB({
        loadText: name => load(name, async r => decodeText(await r.arrayBuffer())),
        loadBlob: name => load(name, r => r.blob()),
        getSize: name => sizes.get(find(name)) ?? 0,
        sha1,
    }).init()
}

// A MOBI is read record by record, a few KB each; blocks save the trips.
class RemoteFile {
    static block = 512 * 1024
    #blocks = new Map()
    constructor(size) {
        this.size = size
    }
    #load(n) {
        const known = this.#blocks.get(n)
        this.#blocks.delete(n)
        const start = n * RemoteFile.block
        const loading = known ?? fetch(
            `book/range/${start}-${Math.min(start + RemoteFile.block, this.size)}`)
            .then(r => r.arrayBuffer()).then(buffer => new Uint8Array(buffer))
        this.#blocks.set(n, loading)
        if (this.#blocks.size > 4)
            this.#blocks.delete(this.#blocks.keys().next().value)
        return loading
    }
    slice(start = 0, end = this.size) {
        return { arrayBuffer: () => this.#read(start, Math.min(end, this.size)) }
    }
    async #read(start, end) {
        const out = new Uint8Array(Math.max(0, end - start))
        for (let at = start; at < end;) {
            const n = Math.floor(at / RemoteFile.block)
            const from = at - n * RemoteFile.block
            const bytes = await this.#load(n)
            const part = bytes.subarray(from, from + end - at)
            if (!part.length) break
            out.set(part, at - start)
            at += part.length
        }
        return out.buffer
    }
}

const openMobi = async size => {
    const book = await new MOBI({ unzlib: unzlibSync }).open(new RemoteFile(size))
    // What is left after the last page break is often nothing to read.
    for (const section of book.sections) {
        if (section.size > 512 || !section.createDocument) continue
        const { body } = await section.createDocument()
        if (!body?.textContent.trim() && !body?.querySelector('img, svg'))
            section.linear = 'no'
    }
    return book
}

// --- How it looks ---------------------------------------------------------

const FONTS = {
    serif: 'ui-serif, "New York", Georgia, "Noto Serif", serif',
    sans: '-apple-system, system-ui, Roboto, "Noto Sans", sans-serif',
}

const styles = ({ fontSize, font, lineHeight, colors }) => `
@namespace epub "http://www.idpf.org/2007/ops";
html {
    color-scheme: ${colors.dark ? 'dark' : 'light'};
    font-size: ${fontSize}px !important;
    background: ${colors.background} !important;
    ${colors.own ? '' : `color: ${colors.text} !important;`}
    -webkit-text-size-adjust: 100%;
    text-size-adjust: 100%;
}
${colors.own ? '' : `
body, body *:not(img, svg, svg *, video, math, math *) {
    color: inherit !important;
    background: none !important;
    border-color: currentColor !important;
}
body a:any-link { color: ${colors.link} !important; }
`}
p, li, blockquote, dd, dt, td, th {
    line-height: ${lineHeight} !important;
}
body { line-height: ${lineHeight}; }
p, li, blockquote, dd {
    -webkit-hyphens: auto;
    hyphens: auto;
    hanging-punctuation: allow-end last;
    widows: 2;
}
[align="left"] { text-align: left; }
[align="right"] { text-align: right; }
[align="center"] { text-align: center; }
[align="justify"] { text-align: justify; }
${FONTS[font] ? `
html, body, body *:not(pre, pre *, code, code *, kbd, samp, tt, math, math *, svg, svg *) {
    font-family: ${FONTS[font]} !important;
}` : ''}
pre { white-space: pre-wrap !important; }
table { max-width: 100%; }
font[size="1"] { font-size: .63rem; }
font[size="2"] { font-size: .82rem; }
font[size="3"] { font-size: 1rem; }
font[size="4"] { font-size: 1.13rem; }
font[size="5"] { font-size: 1.5rem; }
font[size="6"] { font-size: 2rem; }
font[size="7"] { font-size: 3rem; }
font[size^="+"] { font-size: 1.2em; }
font[size^="-"] { font-size: .83em; }
aside[epub|type~="endnote"], aside[epub|type~="footnote"],
aside[epub|type~="note"], aside[epub|type~="rearnote"] { display: block; }
`

const applyLook = () => {
    document.body.style.background = look.colors.background
    if (!view?.renderer) return
    const { renderer } = view
    if (view.isFixedLayout) return
    const flow = look.scroll ? 'scrolled' : 'paginated'
    renderer.setAttribute('max-inline-size', '720px')
    renderer.setAttribute('gap', '8%')
    renderer.setAttribute('margin', look.scroll ? '24px' : '20px')
    renderer.toggleAttribute('animated', look.animated)
    if (renderer.getAttribute('flow') !== flow) renderer.setAttribute('flow', flow)
    renderer.setStyles(styles(look))
}

// --- Where the reader is --------------------------------------------------

const fractionNow = (fraction, section) => {
    const { renderer } = view
    // Scrolling reports the top of the screen, so the end would never be 100%.
    if (!view.isFixedLayout && renderer.scrolled && renderer.viewSize - renderer.end <= 2
        && section?.current >= lastSection) return 1
    // An empty page is no part of anything: it is where its chapter starts.
    const known = Number.isFinite(fraction) ? fraction
        : view.getSectionFractions()[section?.current] ?? 0
    return Math.min(1, Math.max(0, known))
}

// The first words on screen, which name a bookmark.
const wordsIn = range => {
    const root = range?.commonAncestorContainer
    if (!root) return ''
    const walker = root.ownerDocument.createTreeWalker(root, NodeFilter.SHOW_TEXT)
    let words = '', block = null
    for (let node = root.nodeType === 3 ? root : walker.nextNode();
        node && words.length < 160; node = walker.nextNode()) {
        if (!range.intersectsNode(node)) continue
        const from = node === range.startContainer ? range.startOffset : 0
        const to = node === range.endContainer ? range.endOffset : undefined
        const parent = node.parentElement?.closest('p, li, div, h1, h2, h3, h4, h5, h6, td, blockquote')
        words += (parent === block ? '' : ' ') + node.data.slice(from, to)
        block = parent
    }
    return words.replace(/\s+/g, ' ').trim().slice(0, 120)
}

// [range] from its first letter or picture on. What comes before that depends
// on how the page is laid out: the end of the paragraph above, or a tag.
const fromFirstSeen = range => {
    const root = range?.commonAncestorContainer
    if (!root) return range
    const { SHOW_ELEMENT, SHOW_TEXT } = NodeFilter
    const walker = root.ownerDocument.createTreeWalker(root, SHOW_ELEMENT | SHOW_TEXT)
    for (let node = root; node; node = walker.nextNode()) {
        const text = node.nodeType === 3
        if (!text && !/^(img|svg|video|canvas|hr)$/i.test(node.localName)) continue
        if (!range.intersectsNode(node)) continue
        const from = node === range.startContainer ? range.startOffset : 0
        const to = node === range.endContainer ? range.endOffset : undefined
        if (text && !node.data.slice(from, to).trim()) continue
        const seen = range.cloneRange()
        if (text) seen.setStart(node, from)
        else seen.setStartBefore(node)
        return seen
    }
    return range
}

// The bookmark on the page [cfi], if there is one.
let marks = []
// The section with the match on show.
let matchIn = -1
let page = ''
const markOn = cfi => marks.find(mark => {
    if (mark === cfi) return true
    try {
        const at = CFI.collapse(mark)
        return CFI.compare(at, CFI.collapse(cfi)) >= 0
            && CFI.compare(at, CFI.collapse(cfi, true)) < 0
    } catch {
        return false
    }
}) ?? null

const onRelocate = ({ detail }) => {
    const { fraction, section, tocItem, range, reason } = detail
    const cfi = range ? view.getCFI(section.current, fromFirstSeen(range)) : detail.cfi
    page = cfi
    // A match stays marked until its page is turned, also into the next chapter.
    if (reason === 'page' || reason === 'snap' || section?.current !== matchIn)
        view.clearSearch()
    const now = fractionNow(fraction, section)
    tell('place', {
        place: cfi,
        percent: now >= 1 ? 100 : Math.floor(now * 100),
        chapter: tocItem?.label?.trim() ?? '',
        href: tocItem?.href ?? null,
        text: wordsIn(range),
        mark: markOn(cfi),
    })
}

const contentsOf = items => (items ?? []).map(({ label, href, subitems }) => ({
    label: (label ?? '').replace(/\s+/g, ' ').trim(),
    href: href ?? null,
    items: contentsOf(subitems),
}))

// --- Touches --------------------------------------------------------------

let lastTouch = 0, lastTap = 0, lastClick = 0
// When a touch last ended that had text selected.
let lastSelecting = 0

// Where the text was while it last scrolled.
const trail = []
const onScroll = () => {
    trail.push({ time: Date.now(), at: view.renderer.start })
    if (trail.length > 32) trail.shift()
}
// Whether the text ran at [time]. A scroll creeps on for a second or two
// after it looks still.
const wasScrolling = time => {
    const lately = trail.filter(spot => spot.time <= time && spot.time > time - 150)
    return lately.length > 1 && Math.abs(lately.at(-1).at - lately[0].at) > 6
}

const isControl = element => !!element?.closest?.(
    'a[href], button, input, select, textarea, summary, audio, video')

// What the book shows at a point of the screen.
const elementAt = (x, y) => {
    for (const { doc } of view.renderer.getContents()) {
        const frame = doc?.defaultView?.frameElement
        if (!frame) continue
        const rect = frame.getBoundingClientRect()
        const scale = frame.offsetWidth ? rect.width / frame.offsetWidth : 1
        const element = doc.elementFromPoint((x - rect.left) / scale, (y - rect.top) / scale)
        if (element) return element
    }
    return null
}

const watchTouches = target => {
    const doc = target.ownerDocument ?? target
    const inBook = doc !== document
    const at = ({ clientX, clientY }) => {
        const frame = inBook ? doc.defaultView?.frameElement : null
        if (!frame) return { x: clientX, y: clientY }
        const rect = frame.getBoundingClientRect()
        const scale = frame.offsetWidth ? rect.width / frame.offsetWidth : 1
        return { x: rect.left + clientX * scale, y: rect.top + clientY * scale }
    }
    const selecting = () => doc.getSelection()?.type === 'Range'
    // How far a finger pulled on through the text, which runs sideways in
    // books written from top to bottom.
    const pulled = (dx, dy) => ({ 'vertical-rl': dx, 'vertical-lr': -dx })[
        inBook ? doc.defaultView.getComputedStyle(doc.body).writingMode : ''] ?? -dy
    let start
    target.addEventListener('touchstart', event => {
        const touch = event.changedTouches[0]
        const { renderer } = view
        start = event.touches.length > 1 ? null : {
            x: touch.screenX, y: touch.screenY,
            selecting: selecting(),
            atTop: renderer.scrolled && renderer.start <= 1,
            atBottom: renderer.scrolled && renderer.viewSize - renderer.end <= 2,
        }
    }, { passive: true })
    target.addEventListener('touchmove', event => {
        if (!start || start.moved || !view.renderer.scrolled) return
        const { screenX, screenY } = event.changedTouches[0]
        if (Math.hypot(screenX - start.x, screenY - start.y) < 10) return
        start.moved = true
        tell('scrolled')
    }, { passive: true })
    target.addEventListener('touchend', event => {
        lastTouch = event.timeStamp
        if (!start || event.touches.length) return
        const touch = event.changedTouches[0]
        const dx = touch.screenX - start.x, dy = touch.screenY - start.y
        const { atTop, atBottom } = start
        const selected = start.selecting || selecting()
        start = null
        if (selected) lastSelecting = Date.now()
        // The app tells of taps itself.
        if (selected || Math.hypot(dx, dy) < 10) return
        if (view.isFixedLayout) {
            if (visualViewport.scale < 1.05 && Math.abs(dx) > 48
                && Math.abs(dx) > Math.abs(dy) * 1.5) dx < 0 ? view.goRight() : view.goLeft()
        }
        // One chapter is laid out at a time: pulling past its end goes on.
        else if (atBottom && pulled(dx, dy) > 48) view.next()
        else if (atTop && pulled(dx, dy) < -48) view.prev()
    }, { passive: true })
    // Without a touch, as from VoiceOver.
    target.addEventListener('click', event => {
        if (event.defaultPrevented || event.timeStamp - lastTouch < 800
            || Date.now() - lastTap < 800 || selecting() || isControl(event.target)) return
        lastClick = Date.now()
        const { x, y } = at(event)
        tell('tap', { x: x / innerWidth, y: y / innerHeight })
    })
    target.addEventListener('keydown', event => {
        const turn = {
            ArrowRight: () => view.goRight(), ArrowLeft: () => view.goLeft(),
            ArrowDown: () => view.next(), ArrowUp: () => view.prev(),
            PageDown: () => view.next(), PageUp: () => view.prev(),
            ' ': () => event.shiftKey ? view.prev() : view.next(),
        }[event.key]
        if (!turn || event.metaKey || event.ctrlKey || event.altKey) return
        event.preventDefault()
        turn()
    })
}

// --- What the app calls ---------------------------------------------------

let searching = 0

globalThis.kuchie = {
    async open({ kind, size, place, percent, look: first }) {
        look = first
        applyLook()
        try {
            const book = kind === 'mobi' ? await openMobi(size) : await openEpub()
            if (!book.sections?.length) throw new Error('No pages')
            book.transformTarget?.addEventListener('data', ({ detail }) => {
                if (detail.type === 'text/css')
                    detail.data = Promise.resolve(detail.data).then(relativeSizes)
            })
            view = document.createElement('foliate-view')
            document.body.append(view)
            await view.open(book)
            if (view.isFixedLayout) document.querySelector('meta[name="viewport"]').content =
                'width=device-width, initial-scale=1, maximum-scale=5, viewport-fit=cover'
            lastSection = book.sections.findLastIndex(section => section.linear !== 'no')
            applyLook()
            view.addEventListener('load', ({ detail: { doc } }) => watchTouches(doc))
            view.addEventListener('relocate', onRelocate)
            view.addEventListener('external-link', event => {
                event.preventDefault()
                tell('link', event.detail.href_)
            })
            view.history.addEventListener('index-change',
                () => tell('history', view.history.canGoBack))
            watchTouches(document.documentElement)
            view.renderer.addEventListener('scroll', onScroll)
            await this.start(place, percent)
            globalThis.bookState = 'open'
            tell('opened', {
                contents: contentsOf(book.toc),
                rightToLeft: book.dir === 'rtl',
                fixed: view.isFixedLayout,
            })
        } catch (error) {
            console.error(error)
            globalThis.bookState = 'failed'
            tell('failed', { old: false, message: String(error?.message ?? error) })
        }
    },
    async start(place, percent) {
        const target = place ? view.resolveNavigation(place) : null
        if (target?.index >= 0) try {
            await view.renderer.goTo(target)
            view.history.pushState(place)
            return
        } catch (error) {
            console.warn(error)
        }
        if (percent > 0) await this.goToPercent(percent)
        else await view.init({})
    },
    look(next) {
        look = next
        applyLook()
    },
    next: () => view?.next(),
    previous: () => view?.prev(),
    right: () => view?.goRight(),
    left: () => view?.goLeft(),
    goTo: target => view?.goTo(target),
    goToPercent: percent => view?.goToFraction(percent / 100),
    back: () => view?.history.back(),
    // A tap the app saw, at a part of the screen's size, by a finger that came
    // down at [down]. The page itself never hears of the second of two quick
    // ones, nor of one that comes just after a scroll.
    tap(x, y, down) {
        if (!view || Date.now() - lastClick < 300) return
        lastTap = Date.now()
        // It only stopped the scroll.
        if (view.renderer.scrolled && wasScrolling(down)) return
        const { offsetLeft, offsetTop, width, height } = visualViewport
        const element = elementAt(offsetLeft + x * width, offsetTop + y * height)
        if (isControl(element) || lastTap - lastSelecting < 300
            || element?.ownerDocument.getSelection()?.type === 'Range') return
        tell('tap', { x, y })
    },
    marks(places) {
        marks = places
        if (page) tell('mark', markOn(page))
    },
    showMatch(place) {
        matchIn = view.resolveNavigation(place).index
        return view.showMatch(place, { color: look.colors.link })
    },
    async search(id, query) {
        searching = id
        let count = 0
        try {
            for await (const result of view.search({ query, matchDiacritics: true })) {
                if (searching !== id) return
                if (result.subitems) {
                    count += result.subitems.length
                    tell('found', {
                        id,
                        chapter: result.label?.trim() ?? '',
                        items: result.subitems.map(({ cfi, excerpt }) => ({ place: cfi, ...excerpt })),
                    })
                    if (count >= 300) break
                }
                // Lets taps and page turns in between chapters.
                await new Promise(resolve => setTimeout(resolve))
            }
        } catch (error) {
            console.warn(error)
        }
        if (searching === id) tell('searched', { id })
    },
    stopSearch() {
        searching = 0
    },
}

tell('ready')
