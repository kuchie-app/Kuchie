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
import java.nio.file.StandardCopyOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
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
 * Keeps the JVM classes translated from each extension APK between launches.
 *
 * <p>The runtime translates an APK's DEX code to JVM classes every time it loads
 * the extension. Under the Zero interpreter that translation is the slowest part
 * of opening an extension after Kuchie restarts. BytecodeOverlay routes the
 * loader's {@code PackageTools.dex2jar} call here; the translated JAR is stored
 * under the APK's SHA-256 in app-private storage and copied back on the next
 * load. Entries are dropped whenever the runtime's own JARs change.
 */
public final class DexJarCache {
    // Bump when the DEX translation changes without the runtime JARs changing.
    private static final String FORMAT = "2"; // 2: R8 constructors restored
    private static final int MAX_ENTRIES = 48;
    private static final String STAMP_FILE = "runtime-stamp";
    private static volatile File directory;

    private DexJarCache() {}

    static synchronized void configure(String dataDirectory) {
        if (directory != null) {
            return;
        }
        File candidate = new File(dataDirectory, "dex-jar-cache");
        if (!candidate.isDirectory() && !candidate.mkdirs()) {
            return;
        }
        String stamp = runtimeStamp();
        File stampFile = new File(candidate, STAMP_FILE);
        try {
            String previous = stampFile.isFile()
                    ? Files.readString(stampFile.toPath(), StandardCharsets.UTF_8)
                    : "";
            if (!stamp.equals(previous)) {
                clear(candidate);
                Files.writeString(stampFile.toPath(), stamp, StandardCharsets.UTF_8);
            }
            directory = candidate;
        } catch (IOException | RuntimeException error) {
            // Without a trustworthy stamp the cache stays off; loading still works.
        }
    }

    /** Called instead of {@code PackageTools.INSTANCE.dex2jar(apk, jar)}. */
    public static void dex2jar(PackageTools tools, File apk, File jar) {
        File cacheDirectory = directory;
        String key = cacheDirectory == null ? null : key(apk);
        if (key != null) {
            File cached = new File(cacheDirectory, key + ".jar");
            if (cached.isFile() && cached.length() > 0) {
                try {
                    Files.copy(cached.toPath(), jar.toPath(), StandardCopyOption.REPLACE_EXISTING);
                    cached.setLastModified(System.currentTimeMillis());
                    return;
                } catch (IOException | RuntimeException error) {
                    cached.delete();
                }
            }
        }
        translate(tools, apk, jar);
        if (key != null && jar.isFile() && jar.length() > 0) {
            store(cacheDirectory, key, jar);
        }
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

    private static void store(File cacheDirectory, String key, File jar) {
        File partial = new File(cacheDirectory, key + ".partial");
        try {
            Files.copy(jar.toPath(), partial.toPath(), StandardCopyOption.REPLACE_EXISTING);
            Files.move(partial.toPath(), new File(cacheDirectory, key + ".jar").toPath(),
                    StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
            prune(cacheDirectory);
        } catch (IOException | RuntimeException error) {
            partial.delete();
        }
    }

    private static void prune(File cacheDirectory) {
        File[] entries = cacheDirectory.listFiles((dir, name) -> name.endsWith(".jar"));
        if (entries == null || entries.length <= MAX_ENTRIES) {
            return;
        }
        Arrays.sort(entries, Comparator.comparingLong(File::lastModified));
        for (int i = 0; i < entries.length - MAX_ENTRIES; i++) {
            entries[i].delete();
        }
    }

    private static void clear(File cacheDirectory) {
        File[] entries = cacheDirectory.listFiles();
        if (entries == null) {
            return;
        }
        for (File entry : entries) {
            if (entry.isFile()) {
                entry.delete();
            }
        }
    }

    private static String key(File apk) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256")
                    .digest(Files.readAllBytes(apk.toPath()));
            var text = new StringBuilder(digest.length * 2);
            for (byte value : digest) {
                text.append(Character.forDigit((value >> 4) & 0xf, 16))
                        .append(Character.forDigit(value & 0xf, 16));
            }
            return text.toString();
        } catch (IOException | NoSuchAlgorithmException | RuntimeException error) {
            return null;
        }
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
