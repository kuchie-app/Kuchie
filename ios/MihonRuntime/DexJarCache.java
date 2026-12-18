package io.kuchie.runtime;

import java.io.BufferedOutputStream;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Arrays;
import java.util.Comparator;
import java.util.HashSet;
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
        String stamp = runtimeStamp();
        File stampFile = new File(root, STAMP_FILE);
        try {
            String previous = stampFile.isFile()
                    ? Files.readString(stampFile.toPath(), StandardCharsets.UTF_8)
                    : "";
            if (!stamp.equals(previous)) {
                File[] revisions = conversions.listFiles(File::isDirectory);
                if (revisions != null) {
                    for (File revision : revisions) {
                        deleteTree(revision);
                    }
                }
                Files.writeString(stampFile.toPath(), stamp, StandardCharsets.UTF_8);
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

    /** Identifies the runtime build: each class path JAR's name, size and date. */
    private static String runtimeStamp() {
        var stamp = new StringBuilder(FORMAT);
        String classPath = System.getProperty("java.class.path", "");
        for (String entry : classPath.split(File.pathSeparator)) {
            File file = new File(entry);
            stamp.append('\n').append(file.getName()).append(':').append(file.length())
                    .append(':').append(file.lastModified());
        }
        return stamp.toString();
    }
}
