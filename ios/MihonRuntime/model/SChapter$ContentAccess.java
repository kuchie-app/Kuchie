package eu.kanade.tachiyomi.source.model;

import kotlin.time.Instant;

/**
 * Whether a chapter can be read, from tachiyomix 1.7 (the library extensions
 * are built against), which the server's models lack.
 *
 * <p>Extensions ask whether the app's SChapter has getContentAccess() before
 * they use this, and otherwise write a lock in the chapter's name. They are
 * told no: Kuchie has no other place that shows it. The type has to exist
 * all the same, because the JVM looks it up when it verifies the class that
 * lists the chapters, and refuses the class without it. Android doesn't.
 */
public interface SChapter$ContentAccess {
    final class Open implements SChapter$ContentAccess {
        public static final Open INSTANCE = new Open();

        private Open() {}
    }

    final class Unlocked implements SChapter$ContentAccess {
        public static final Unlocked INSTANCE = new Unlocked();

        private Unlocked() {}
    }

    final class Locked implements SChapter$ContentAccess {
        public static final Locked INSTANCE = new Locked();

        private Locked() {}
    }

    final class Scheduled implements SChapter$ContentAccess {
        private final Instant unlockAt;

        public Scheduled(Instant unlockAt) {
            this.unlockAt = unlockAt;
        }

        public Instant getUnlockAt() {
            return unlockAt;
        }
    }
}
