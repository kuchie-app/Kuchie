package io.kuchie.runtime;

import java.io.BufferedOutputStream;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Arrays;
import java.util.Comparator;
import java.util.HashSet;
import java.util.zip.Adler32;
import java.util.zip.CRC32;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;
import com.googlecode.d2j.dex.Dex2jar;
import com.googlecode.d2j.reader.MultiDexFileReader;
import com.googlecode.dex2jar.tools.BaksmaliBaseDexExceptionHandler;
import mextensionserver.util.BytecodeEditor;
import mextensionserver.util.PackageTools;

/**
 * Translates each extension APK's DEX code to JVM classes, with the
 * constructors R8 removed put back first (see ConstructorRestorer).
 * BytecodeOverlay routes the loader's {@code PackageTools.dex2jar} call here.
 *
 * <p>The server keeps each finished conversion between launches itself
 * (ConvertedJarCache, under {@code extension-jars}), keyed by its own
 * revision. Kuchie's translation can change without that revision changing,
 * so the server's copies are dropped whenever the runtime's JARs change, and
 * only the most recently used ones are kept. The conversions Kuchie kept
 * itself before the server did ({@code dex-jar-cache}) are removed.
 */
public final class DexJarCache {
    // Bump when the DEX translation changes without the runtime JARs changing.
    private static final String FORMAT = "3"; // 3: the server keeps the conversions
    private static final int MAX_ENTRIES = 48;
    // Beside the server's folder: the server removes anything else in it.
    private static final String STAMP_FILE = "extension-jars.kuchie-stamp";
    private static final String DATES_FILE = "extension-jars.kuchie-dates";
    private static final String SERVER_ROOT = "suwayomi.tachidesk.config.server.rootDir";

    private DexJarCache() {}

    static synchronized void configure(String dataDirectory) {
        deleteTree(new File(dataDirectory, "dex-jar-cache"));
        // Where the server keeps its conversions: its root, set from dataDirectory.
        String root = System.getProperty(SERVER_ROOT, dataDirectory);
        File conversions = new File(root, "extension-jars");
        if (!conversions.isDirectory() && !conversions.mkdirs()) {
            return;
        }
        File stampFile = new File(root, STAMP_FILE);
        File datesFile = new File(root, DATES_FILE);
        try {
            // The JARs' dates change only when Kuchie is installed or updated,
            // and only then are their contents read: other launches compare
            // two short files.
            String dates = datesStamp();
            if (!dates.equals(read(datesFile))) {
                String stamp = runtimeStamp();
                if (!stamp.equals(read(stampFile))) {
                    File[] revisions = conversions.listFiles(File::isDirectory);
                    if (revisions != null) {
                        for (File revision : revisions) {
                            deleteTree(revision);
                        }
                    }
                    Files.writeString(stampFile.toPath(), stamp, StandardCharsets.UTF_8);
                }
                Files.writeString(datesFile.toPath(), dates, StandardCharsets.UTF_8);
            }
        } catch (IOException | RuntimeException error) {
            // The conversions stay; loading still works.
        }
        prune(conversions);
    }

    /** Called instead of {@code PackageTools.INSTANCE.dex2jar(apk, jar)}. */
    public static void dex2jar(PackageTools tools, File apk, File jar) {
        translate(tools, apk, jar);
    }

    /**
     * The server's translation (PackageTools.dex2jar) with the constructors R8
     * removed put back first; see ConstructorRestorer. Anything unexpected
     * falls back to the server's own translation.
     */
    private static void translate(PackageTools tools, File apk, File jar) {
        try {
            var restorer = new ConstructorRestorer(
                    MultiDexFileReader.open(Files.readAllBytes(apk.toPath())));
            if (restorer.restoredCount() == 0) {
                tools.dex2jar(apk, jar);
                return;
            }
            var handler = new BaksmaliBaseDexExceptionHandler();
            var translated = new ByteArrayOutputStream();
            Dex2jar.from(restorer)
                    .withExceptionHandler(handler)
                    .reUseReg(false)
                    .topoLogicalSort()
                    .skipDebug(true)
                    .optimizeSynchronized(false)
                    .printIR(false)
                    .noCode(false)
                    .skipExceptions(false)
                    .dontSanitizeNames(true)
                    .doTranslate(translated);
            if (handler.hasException()) {
                tools.dex2jar(apk, jar);
                return;
            }
            writeClasses(translated.toByteArray(), jar);
            BytecodeEditor.INSTANCE.fixAndroidClasses(jar.toPath());
        } catch (Exception | LinkageError error) {
            tools.dex2jar(apk, jar);
        }
    }

    /** Writes dex2jar's stream of (name, class bytes) records as a JAR. */
    private static void writeClasses(byte[] translated, File jar) throws IOException {
        var seen = new HashSet<String>();
        try (var input = new DataInputStream(new ByteArrayInputStream(translated));
                var output = new ZipOutputStream(
                        new BufferedOutputStream(new FileOutputStream(jar)))) {
            while (input.available() > 0) {
                int nameLength = input.readInt();
                if (nameLength < 1 || nameLength > 1_048_576) {
                    throw new IOException("Invalid class name length " + nameLength);
                }
                String name = new String(input.readNBytes(nameLength), StandardCharsets.UTF_8);
                int classLength = input.readInt();
                if (classLength < 1 || classLength > translated.length) {
                    throw new IOException("Invalid class size for " + name);
                }
                byte[] bytes = input.readNBytes(classLength);
                if (bytes.length != classLength) {
                    throw new IOException("Incomplete class data for " + name);
                }
                if (!seen.add(name)) {
                    continue;
                }
                output.putNextEntry(new ZipEntry(name + ".class"));
                output.write(bytes);
                output.closeEntry();
            }
        }
    }

    /** Keeps the most recently used conversions of each server revision. */
    private static void prune(File conversions) {
        File[] revisions = conversions.listFiles(File::isDirectory);
        if (revisions == null) {
            return;
        }
        for (File revision : revisions) {
            File[] entries = revision.listFiles((dir, name) -> name.endsWith(".jar"));
            if (entries == null || entries.length <= MAX_ENTRIES) {
                continue;
            }
            Arrays.sort(entries, Comparator.comparingLong(File::lastModified));
            for (int i = 0; i < entries.length - MAX_ENTRIES; i++) {
                entries[i].delete();
            }
        }
    }

    private static void deleteTree(File root) {
        File[] entries = root.listFiles();
        if (entries != null) {
            for (File entry : entries) {
                deleteTree(entry);
            }
        }
        root.delete();
    }

    private static String read(File file) throws IOException {
        return file.isFile() ? Files.readString(file.toPath(), StandardCharsets.UTF_8) : "";
    }

    /** Each class path entry's name, size and date. */
    private static String datesStamp() {
        var stamp = new StringBuilder(FORMAT);
        String classPath = System.getProperty("java.class.path", "");
        for (String entry : classPath.split(File.pathSeparator)) {
            File file = new File(entry);
            stamp.append('\n').append(file.getName()).append(':').append(file.length())
                    .append(':').append(file.lastModified());
        }
        return stamp.toString();
    }

    /**
     * Identifies the runtime build by what its class path holds. Each Kuchie
     * build writes these JARs anew, so their dates change at every app update
     * even when nothing in them did; a stamp made of dates threw away every
     * extension's conversion at each update.
     */
    private static String runtimeStamp() {
        var stamp = new StringBuilder(FORMAT);
        String classPath = System.getProperty("java.class.path", "");
        for (String entry : classPath.split(File.pathSeparator)) {
            File file = new File(entry);
            String contents = file.isFile() ? contentsOf(file) : null;
            stamp.append('\n').append(file.getName()).append(':').append(contents != null
                    ? contents
                    : file.length() + ":" + file.lastModified());
        }
        return stamp.toString();
    }

    /**
     * Checksums of the JAR's table of contents, which holds each entry's
     * name, CRC and sizes, with the dates left out. Reads the table only
     * (a few MB for the server JAR), not the classes. Null when the JAR
     * cannot be read this way; the caller then falls back to its date.
     */
    private static String contentsOf(File jar) {
        try (var file = new RandomAccessFile(jar, "r")) {
            long length = file.length();
            // The end record (22 bytes) may be followed by a comment of up to 64 KB.
            int tail = (int) Math.min(length, 22 + 0xFFFF);
            byte[] end = new byte[tail];
            file.seek(length - tail);
            file.readFully(end);
            int record = -1;
            for (int at = tail - 22; at >= 0; at--) {
                if (end[at] == 0x50 && end[at + 1] == 0x4b && end[at + 2] == 5 && end[at + 3] == 6) {
                    record = at;
                    break;
                }
            }
            if (record < 0) {
                return null;
            }
            long size = u32(end, record + 12);
            long offset = u32(end, record + 16);
            // ZIP64 (over 65,535 entries or 4 GB): not needed so far.
            if (size >= 0xFFFFFFFFL || offset >= 0xFFFFFFFFL || offset + size > length) {
                return null;
            }
            byte[] table = new byte[(int) size];
            file.seek(offset);
            file.readFully(table);
            int at = 0;
            // About 25,000 entries in the server JAR, so plain stores rather
            // than calls: the iPhone runs this in an interpreter.
            while (at + 46 <= table.length && table[at] == 0x50 && table[at + 1] == 0x4b
                    && table[at + 2] == 1 && table[at + 3] == 2) {
                int name = (table[at + 28] & 0xff) | (table[at + 29] & 0xff) << 8;
                int extra = (table[at + 30] & 0xff) | (table[at + 31] & 0xff) << 8;
                int comment = (table[at + 32] & 0xff) | (table[at + 33] & 0xff) << 8;
                // Modification time and date.
                table[at + 12] = 0;
                table[at + 13] = 0;
                table[at + 14] = 0;
                table[at + 15] = 0;
                // Where the entry starts, which an earlier entry's local fields move.
                table[at + 42] = 0;
                table[at + 43] = 0;
                table[at + 44] = 0;
                table[at + 45] = 0;
                // Extra fields, which may hold more dates.
                int extraStart = at + 46 + name;
                int extraEnd = Math.min(table.length, extraStart + extra);
                for (int i = extraStart; i < extraEnd; i++) {
                    table[i] = 0;
                }
                at = extraStart + extra + comment;
            }
            if (at != table.length) {
                return null;
            }
            var crc = new CRC32();
            crc.update(table);
            var adler = new Adler32();
            adler.update(table);
            return table.length + ":" + Long.toHexString(crc.getValue()) + ":"
                    + Long.toHexString(adler.getValue());
        } catch (IOException | RuntimeException error) {
            return null;
        }
    }

    private static int u16(byte[] bytes, int at) {
        return (bytes[at] & 0xff) | (bytes[at + 1] & 0xff) << 8;
    }

    private static long u32(byte[] bytes, int at) {
        return u16(bytes, at) | (long) u16(bytes, at + 2) << 16;
    }
}
