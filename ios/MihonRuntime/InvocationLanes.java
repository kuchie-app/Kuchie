package io.kuchie.runtime;

import java.util.Map;
import java.util.WeakHashMap;
import java.util.concurrent.locks.ReentrantLock;
import kotlin.jvm.functions.Function1;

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

    // Loading an extension reads its whole APK, converts it the first time
    // and defines its classes: the heaviest work the runtime does. Since
    // v1.0.10.0 the server loads every extension asked for at once, up to
    // eight during a Local update check, which on a 2 or 3 GB device (256 MB
    // heap, see MihonRuntimeBridge.mm) fills the heap and takes every core
    // from the app. Loads take turns instead: one at a time there, as before, two
    // on larger devices. A details or pages request (the user waiting) goes
    // before the loads still waiting.
    private static final int LOAD_SLOTS =
            Runtime.getRuntime().maxMemory() <= 320L * 1024 * 1024 ? 1 : 2;
    private static final Object loadTurns = new Object();
    private static int loadsRunning;
    private static int readersWaiting;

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

    /** Called instead of the extension cache's {@code load.invoke(data)}. */
    public static Object load(Function1<Object, Object> load, Object data) {
        boolean reader = reading.get() != null;
        boolean interrupted = false;
        synchronized (loadTurns) {
            if (reader) {
                readersWaiting++;
            }
            try {
                while (loadsRunning >= LOAD_SLOTS || (!reader && readersWaiting > 0)) {
                    try {
                        loadTurns.wait();
                    } catch (InterruptedException error) {
                        // Waits on, as the server's own lock did.
                        interrupted = true;
                    }
                }
            } finally {
                if (reader) {
                    readersWaiting--;
                    // A load held back for this one may take a slot left free.
                    loadTurns.notifyAll();
                }
            }
            loadsRunning++;
        }
        if (interrupted) {
            Thread.currentThread().interrupt();
        }
        try {
            return load.invoke(data);
        } finally {
            synchronized (loadTurns) {
                loadsRunning--;
                loadTurns.notifyAll();
            }
        }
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
