// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

// What foliate-js uses and iOS 15 and 16, or an old Android System WebView,
// lack. A plain script, so it runs before any module and can still speak up
// when the modules do not even parse.
;(() => {
    const define = (target, name, value) => {
        if (!target[name]) Object.defineProperty(target, name,
            { value, writable: true, configurable: true })
    }
    const at = function (n) {
        const i = Math.trunc(n) || 0
        return this[i < 0 ? this.length + i : i]
    }
    for (const type of [Array, String, Uint8Array]) define(type.prototype, 'at', at)
    define(Array.prototype, 'findLastIndex', function (test, self) {
        for (let i = this.length - 1; i >= 0; i--)
            if (test.call(self, this[i], i, this)) return i
        return -1
    })
    define(Object, 'groupBy', (items, keyOf) => {
        const groups = Object.create(null)
        let i = 0
        for (const item of items) {
            const key = keyOf(item, i++)
            ;(groups[key] || (groups[key] = [])).push(item)
        }
        return groups
    })
    define(Map, 'groupBy', (items, keyOf) => {
        const groups = new Map()
        let i = 0
        for (const item of items) {
            const key = keyOf(item, i++)
            if (groups.has(key)) groups.get(key).push(item)
            else groups.set(key, [item])
        }
        return groups
    })

    // To the app, once it listens.
    const waiting = []
    const flush = () => {
        const bridge = window.flutter_inappwebview
        if (!bridge || !bridge.callHandler) return
        while (waiting.length) bridge.callHandler.apply(bridge, waiting.shift())
    }
    window.addEventListener('flutterInAppWebViewPlatformReady', flush)
    window.tellApp = (type, data) => {
        waiting.push(['book', type, data === undefined ? null : data])
        flush()
    }
    // Before the book is open an error means it never will be; `old` when
    // this browser cannot even read the reader's own code.
    window.bookState = 'loading'
    window.addEventListener('error', event => {
        if (window.bookState !== 'loading') return
        window.bookState = 'failed'
        window.tellApp('failed', { old: true, message: String(event.message || 'script') })
    }, true)
})()
