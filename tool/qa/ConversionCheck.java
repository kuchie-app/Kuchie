import eu.kanade.tachiyomi.source.model.SChapter;
import eu.kanade.tachiyomi.source.model.SManga;
import io.kuchie.runtime.DexJarCache;
import java.io.File;
import java.net.URL;
import java.net.URLClassLoader;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.jar.JarFile;
import java.util.jar.JarOutputStream;
import java.util.zip.ZipEntry;
import mextensionserver.util.BytecodeEditor;
import mextensionserver.util.PackageTools;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.Label;
import org.objectweb.asm.MethodVisitor;
import org.objectweb.asm.Opcodes;

/**
 * Checks that the JVM accepts what the extension runtime makes of extensions.
 * Without arguments it converts a class made here; with APK files, those.
 */
public final class ConversionCheck {
    private static final String MODEL = "eu/kanade/tachiyomi/source/model/";

    public static void main(String[] apks) throws Exception {
        List<String> problems = new ArrayList<>();
        File jar = File.createTempFile("conversion-check", ".jar");
        try {
            if (apks.length == 0) {
                writeExtension(jar);
                BytecodeEditor.INSTANCE.fixAndroidClasses(jar.toPath());
                verify("made-up extension", jar, problems);
                checkModels(problems);
            }
            for (String apk : apks) {
                DexJarCache.dex2jar(PackageTools.INSTANCE, new File(apk), jar);
                verify(new File(apk).getName(), jar, problems);
            }
        } finally {
            jar.delete();
        }
        problems.forEach(System.err::println);
        if (!problems.isEmpty()) {
            System.exit(1);
        }
    }

    /** Asks for each class's constructors, which makes the JVM verify it without running it. */
    private static void verify(String extension, File jar, List<String> problems) throws Exception {
        int classes = 0;
        int refused = 0;
        try (var file = new JarFile(jar);
                var loader = new URLClassLoader(new URL[] {jar.toURI().toURL()})) {
            for (var entry : Collections.list(file.entries())) {
                if (!entry.getName().endsWith(".class")) {
                    continue;
                }
                classes++;
                String name = entry.getName().replace(".class", "").replace('/', '.');
                try {
                    Class.forName(name, false, loader).getDeclaredConstructors();
                } catch (LinkageError error) {
                    refused++;
                    problems.add(extension + ": " + name + ": " + error);
                }
            }
        }
        if (classes == 0) {
            problems.add(extension + ": no classes");
        }
        System.out.println(extension + ": " + classes + " classes, " + refused + " refused");
    }

    /** What Keiyoushi's shared code does with models the runtime may not have. */
    private static void writeExtension(File jar) throws Exception {
        var writer = new ClassWriter(ClassWriter.COMPUTE_MAXS);
        writer.visit(Opcodes.V1_6, Opcodes.ACC_PUBLIC, "Mapper", null, "java/lang/Object", null);

        // links.add(new Missing()): a class no runtime has, given to an Object parameter.
        var links = writer.visitMethod(Opcodes.ACC_PUBLIC | Opcodes.ACC_STATIC,
                "links", "(Ljava/util/List;)V", null, null);
        links.visitCode();
        links.visitVarInsn(Opcodes.ALOAD, 0);
        links.visitTypeInsn(Opcodes.NEW, MODEL + "SManga$Missing");
        links.visitInsn(Opcodes.DUP);
        links.visitMethodInsn(Opcodes.INVOKESPECIAL, MODEL + "SManga$Missing", "<init>", "()V", false);
        links.visitMethodInsn(Opcodes.INVOKEINTERFACE, "java/util/List", "add", "(Ljava/lang/Object;)Z", true);
        links.visitInsn(Opcodes.POP);
        links.visitInsn(Opcodes.RETURN);
        links.visitMaxs(0, 0);
        links.visitEnd();

        // chapter.contentAccess = if (locked) Locked else Open
        var access = writer.visitMethod(Opcodes.ACC_PUBLIC | Opcodes.ACC_STATIC,
                "access", "(L" + MODEL + "SChapter;Z)V", null, null);
        access.visitCode();
        var open = new Label();
        var set = new Label();
        access.visitVarInsn(Opcodes.ALOAD, 0);
        access.visitVarInsn(Opcodes.ILOAD, 1);
        access.visitJumpInsn(Opcodes.IFEQ, open);
        pushState(access, "Locked");
        access.visitJumpInsn(Opcodes.GOTO, set);
        access.visitLabel(open);
        pushState(access, "Open");
        access.visitLabel(set);
        access.visitMethodInsn(Opcodes.INVOKEINTERFACE, MODEL + "SChapter",
                "setContentAccess", "(L" + MODEL + "SChapter$ContentAccess;)V", true);
        access.visitInsn(Opcodes.RETURN);
        access.visitMaxs(0, 0);
        access.visitEnd();
        writer.visitEnd();

        try (var output = new JarOutputStream(Files.newOutputStream(jar.toPath()))) {
            output.putNextEntry(new ZipEntry("Mapper.class"));
            output.write(writer.toByteArray());
            output.closeEntry();
        }
    }

    private static void pushState(MethodVisitor code, String state) {
        String type = MODEL + "SChapter$ContentAccess$" + state;
        code.visitFieldInsn(Opcodes.GETSTATIC, type, "INSTANCE", "L" + type + ";");
    }

    /**
     * Extensions put what the app's models have no member for in the
     * description, or a lock in the chapter's name. A runtime that gains one
     * hides it from the reader until Kuchie shows it elsewhere.
     */
    private static void checkModels(List<String> problems) {
        var unseen = List.of("getAltTitles", "getRating", "getStats", "getExternalLinks",
                "getExtraInfo", "getContentAccess");
        for (var model : List.of(SManga.class, SChapter.class)) {
            for (var method : model.getMethods()) {
                if (unseen.contains(method.getName())) {
                    problems.add(model.getSimpleName() + "." + method.getName()
                            + ": Kuchie doesn't show this, and extensions now leave it out of the text");
                }
            }
        }
    }
}
