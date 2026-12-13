package io.kuchie.runtime;

import java.util.Map;
import java.util.WeakHashMap;
import java.util.concurrent.locks.ReentrantLock;

/**
 * Lets a page or a series' details be fetched while the same extension is busy.
 *
 * <p>The runtime answers one request per extension at a time, so a chapter
 * opened during a check for new chapters waited for that whole list, half a
 * minute for a long series. Mihon runs these side by side. Requests the app
 * marks with {@link #HEADER} take turns on a lock of their own; everything
 * else, such as browsing with its pagination cursors, still shares one.
 * BytecodeOverlay routes the extension cache's lock through
 * {@link #lockFor(ReentrantLock)}.
 */
public final class InvocationLanes {
    static final String HEADER = "kuchie-lane";
    private static final String READING = "reading";
    private static final ThreadLocal<Boolean> reading = new ThreadLocal<>();
    // Keyed by each loaded extension's own lock, and gone with it.
    private static final Map<ReentrantLock, ReentrantLock> readingLocks = new WeakHashMap<>();

    private InvocationLanes() {
    }

    static void enter(String lane) {
        if (READING.equals(lane)) {
            reading.set(true);
        } else {
            reading.remove();
        }
    }

    static void leave() {
        reading.remove();
    }

    public static ReentrantLock lockFor(ReentrantLock extension) {
        if (reading.get() == null) {
            return extension;
        }
        synchronized (readingLocks) {
            return readingLocks.computeIfAbsent(extension, lock -> new ReentrantLock());
        }
    }
}
