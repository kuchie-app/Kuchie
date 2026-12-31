// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

const XHTML = 'http://www.w3.org/1999/xhtml'

// A page of a book shows text and what the book itself holds: it runs nothing
// and asks the internet for nothing.
const POLICY = "default-src 'none'; img-src blob: data:; media-src blob: data:; "
    + "font-src blob: data:; style-src blob: data: 'unsafe-inline'; "
    + "form-action 'none'; base-uri 'none'"

const GONE = 'script, base, applet, frameset, portal, '
    + 'meta[http-equiv], meta[charset], link:not([rel~="stylesheet" i])'
const EMBEDS = 'iframe, frame, object, embed'
const LOADS = ['src', 'href', 'poster', 'data', 'srcset', 'background', 'action',
    'formaction', 'ping']
const isOwn = url => /^\s*(blob:|data:(image|font|audio|video)\/|#)/i.test(url)
const hasScheme = url => /^\s*([a-z][a-z\d+.-]*:|\/\/)/i.test(url)
const runs = url => /^\s*(javascript|vbscript|data)\s*:/i.test(
    url.replace(/[\u0000-\u0020]+/g, ''))

// Absolute sizes would ignore the reader's font size.
const KEYWORDS = {
    'xx-small': .56, 'x-small': .63, small: .81, medium: 1,
    large: 1.13, 'x-large': 1.5, 'xx-large': 2,
}
export const relativeSizes = css => css
    .replace(/(font-size\s*:\s*)(\d*\.?\d+)(px|pt)\b/gi, (_, name, size, unit) =>
        `${name}${+(size / (unit.toLowerCase() === 'pt' ? 12 : 16)).toFixed(3)}rem`)
    .replace(/(font-size\s*:\s*)(xx-small|x-small|small|medium|large|x-large|xx-large)\b/gi,
        (_, name, word) => `${name}${KEYWORDS[word.toLowerCase()]}rem`)

export const cleanDocument = doc => {
    const root = doc.documentElement
    if (!root) return
    for (const el of doc.querySelectorAll(GONE)) el.remove()
    for (const el of doc.querySelectorAll(EMBEDS)) {
        // A picture embedded that way is still a picture.
        const src = el.getAttribute('data') || el.getAttribute('src') || ''
        if (/^image\//i.test(el.getAttribute('type') || '') && isOwn(src)) {
            const img = doc.createElementNS(XHTML, 'img')
            img.setAttribute('src', src)
            el.replaceWith(img)
        } else el.replaceWith(...(el.localName === 'object' ? el.childNodes : []))
    }
    // Nothing runs, so what a book shows for that case is what to show.
    for (const el of doc.querySelectorAll('noscript')) el.replaceWith(...el.childNodes)
    for (const el of doc.querySelectorAll('animate, set, animateTransform'))
        if (/href/i.test(el.getAttribute('attributeName') || '')) el.remove()
    for (const el of doc.querySelectorAll('*')) {
        for (const { name, localName, value } of Array.from(el.attributes)) {
            const attr = localName.toLowerCase()
            if (attr.startsWith('on')) el.removeAttribute(name)
            else if (attr === 'style') el.setAttribute(name, relativeSizes(value))
            else if (LOADS.includes(attr)) {
                // Links stay as they are: tapping one is the reader's choice.
                const link = attr === 'href' && el.localName === 'a'
                if (link ? runs(value) : hasScheme(value) && !isOwn(value))
                    el.removeAttribute(name)
            }
        }
        if (el.localName === 'style')
            el.textContent = relativeSizes(el.textContent)
    }
    const head = root.localName === 'html' ? doc.head ?? root : null
    if (!head) return
    const charset = doc.createElementNS(XHTML, 'meta')
    charset.setAttribute('charset', 'utf-8')
    const policy = doc.createElementNS(XHTML, 'meta')
    policy.setAttribute('http-equiv', 'Content-Security-Policy')
    policy.setAttribute('content', POLICY)
    head.prepend(charset, policy)
}
