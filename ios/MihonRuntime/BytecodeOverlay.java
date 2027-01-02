import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashSet;
import java.util.Map;
import java.util.jar.JarFile;
import java.util.jar.JarOutputStream;
import java.util.zip.ZipEntry;
import org.objectweb.asm.tree.AbstractInsnNode;
import org.objectweb.asm.tree.ClassNode;
import org.objectweb.asm.tree.FieldInsnNode;
import org.objectweb.asm.tree.InsnList;
import org.objectweb.asm.tree.InsnNode;
import org.objectweb.asm.tree.JumpInsnNode;
import org.objectweb.asm.tree.LabelNode;
import org.objectweb.asm.tree.VarInsnNode;
import org.objectweb.asm.ClassReader;
import org.objectweb.asm.ClassVisitor;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.FieldVisitor;
import org.objectweb.asm.Label;
import org.objectweb.asm.MethodVisitor;
import org.objectweb.asm.Opcodes;
import org.objectweb.asm.Type;
import org.objectweb.asm.commons.ClassRemapper;
import org.objectweb.asm.commons.GeneratorAdapter;
import org.objectweb.asm.commons.Method;
import org.objectweb.asm.commons.Remapper;

/** Applies compatibility fixes to the checksum-pinned upstream v16 runtime. */
public final class BytecodeOverlay {
    private static final String CLASS_HIERARCHY = "mextensionserver/util/BytecodeEditor$ClassHierarchy.class";
    private static final String HIERARCHY = "mextensionserver/util/BytecodeEditor$ClassHierarchy";
    private static final String SOURCE_FRAMES = "io/kuchie/runtime/SourceFrames";
    private static final String ANALYSIS_FRAME = "org/objectweb/asm/tree/analysis/Frame.class";
    private static final String MERGE_SIGNATURE = "(Lorg/objectweb/asm/tree/analysis/Frame;"
            + "Lorg/objectweb/asm/tree/analysis/Interpreter;)Z";
    private static final String CHAPTER_ACCESS = "eu/kanade/tachiyomi/source/model/SChapter$ContentAccess.class";
    private static final String REPAIR_SIGNATURE =
            "(Lorg/objectweb/asm/tree/analysis/SourceValue;Ljava/lang/String;Ljava/lang/String;)Z";
    private static final String ANALYZER = "org/objectweb/asm/tree/analysis/Analyzer";
    private static final String ANALYZE_SIGNATURE =
            "(Ljava/lang/String;Lorg/objectweb/asm/tree/MethodNode;)[Lorg/objectweb/asm/tree/analysis/Frame;";
    private static final Type COMPRESSION = Type.getObjectType("okhttp3/CompressionInterceptor");
    private static final Type ALGORITHM =
            Type.getObjectType("okhttp3/CompressionInterceptor$DecompressionAlgorithm");
    private static final Type ALGORITHMS = Type.getType("[" + ALGORITHM.getDescriptor());
    private static final String CONSTRUCTOR_SIGNATURE = "(" + ALGORITHMS.getDescriptor() + ")V";
    private static final Method SUPPORTED_ALGORITHMS =
            new Method("kuchieSupportedAlgorithms", ALGORITHMS, new Type[] {ALGORITHMS});
    private static final String PORTABLE_ZSTD = "mextensionserver/util/PortableZstd";
    private static final Map<String, String> CACHE_CODECS = Map.of(
            "io/airlift/compress/zstd/ZstdOutputStream", "java/util/zip/DeflaterOutputStream",
            "io/airlift/compress/zstd/ZstdInputStream", "java/util/zip/InflaterInputStream");
    private static final String IMAGE_PROXY = "mextensionserver/impl/MihonImageProxy";
    private static final String IMAGE_SECRET = "kuchieImageTokenSecret";
    private static final String LOADER = "mextensionserver/impl/MExtensionServerLoader";
    private static final String PACKAGE_TOOLS = "mextensionserver/util/PackageTools";
    private static final String DEX2JAR_SIGNATURE = "(Ljava/io/File;Ljava/io/File;)V";
    private static final String DEX_JAR_CACHE = "io/kuchie/runtime/DexJarCache";
    private static final String INSTANCE_CACHE = "mextensionserver/impl/ExtensionInstanceCache";
    private static final String LOCK_SIGNATURE = "()Ljava/util/concurrent/locks/ReentrantLock;";
    private static final String INVOCATION_LANES = "io/kuchie/runtime/InvocationLanes";
    private static final String FUNCTION = "kotlin/jvm/functions/Function1";
    private static final Type SOURCE_API = Type.getObjectType("io/kuchie/runtime/SourceApi");
    private static final String CONFIGURABLE_SOURCE = "eu/kanade/tachiyomi/source/ConfigurableSource";
    private static final String HTTP_SOURCE = "eu/kanade/tachiyomi/source/online/HttpSource";
    private static final String APP_INFO = "eu/kanade/tachiyomi/AppInfo";
    private static final String HOST_RATE_LIMIT =
            "eu/kanade/tachiyomi/network/interceptor/SpecificHostRateLimitInterceptorKt";
    private static final String CLIENT_BUILDER = "Lokhttp3/OkHttpClient$Builder;";
    private static final Type DURATION = Type.getObjectType("kotlin/time/Duration");
    private static final Method DURATION_MILLIS = new Method("getInWholeMilliseconds-impl", "(J)J");

    public static void main(String[] arguments) throws Exception {
        if (arguments.length != 2) {
            throw new IllegalArgumentException("Provide the upstream JAR and overlay destination");
        }
        try (var input = new JarFile(arguments[0]);
             var output = new JarOutputStream(Files.newOutputStream(Path.of(arguments[1])))) {
            if (input.getEntry(CHAPTER_ACCESS) != null) {
                throw new IllegalArgumentException("The runtime has its own " + CHAPTER_ACCESS
                        + ": remove Kuchie's from model/, see README.md");
            }
            writeClass(output, CLASS_HIERARCHY, analyzeOnce(new ClassReader(keepUnknownAllocations(
                    new ClassReader(fixDexAnalysis(readClass(input, CLASS_HIERARCHY)))))));
            writeClass(output, ANALYSIS_FRAME, skipSameValues(readClass(input, ANALYSIS_FRAME)));
            String compressionClass = COMPRESSION.getInternalName() + ".class";
            writeClass(output, compressionClass, fixCompression(readClass(input, compressionClass)));
            String zstdClass = PORTABLE_ZSTD + ".class";
            writeClass(output, zstdClass, compressCaches(readClass(input, zstdClass)));
            String imageProxyClass = IMAGE_PROXY + ".class";
            writeClass(output, imageProxyClass, keepImageProtocols(
                    new ClassReader(protectImageTokens(readClass(input, imageProxyClass)))));
            String loaderClass = LOADER + ".class";
            writeClass(output, loaderClass, cacheDexTranslation(readClass(input, loaderClass)));
            String instanceCacheClass = INSTANCE_CACHE + ".class";
            writeClass(output, instanceCacheClass, takeTurnsToLoad(
                    new ClassReader(separateLanes(readClass(input, instanceCacheClass)))));
            completeSourceApi(input, output);
        }
    }

    /** A method to add to a server class: it calls SourceApi's {@code helper} with its arguments. */
    private record Added(int access, Method method, Method helper) {
        Added(int access, String name, String descriptor, String helper, String helperDescriptor) {
            this(access, new Method(name, descriptor), new Method(helper, helperDescriptor));
        }
    }

    private static void completeSourceApi(JarFile input, JarOutputStream output) throws Exception {
        // The methods of extensions-lib 1.5 that the server's classes lack; see SourceApi.
        int statically = Opcodes.ACC_PUBLIC | Opcodes.ACC_STATIC;
        String preferences = "Landroid/content/SharedPreferences;";
        String ofSource = "(L" + CONFIGURABLE_SOURCE + ";)" + preferences;
        addMethods(input, output, CONFIGURABLE_SOURCE, new Added(Opcodes.ACC_PUBLIC,
                "getSourcePreferences", "()" + preferences, "getSourcePreferences", ofSource));
        // Kotlin classes built without JVM default methods call this copy instead.
        addMethods(input, output, CONFIGURABLE_SOURCE + "$DefaultImpls", new Added(statically,
                "getSourcePreferences", ofSource, "getSourcePreferences", ofSource));

        String id = "(Ljava/lang/String;Ljava/lang/String;I)J";
        addMethods(input, output, HTTP_SOURCE,
                new Added(Opcodes.ACC_PROTECTED, "generateId", id, "generateId", id));

        String types = "()Ljava/util/List;";
        addMethods(input, output, APP_INFO, new Added(Opcodes.ACC_PUBLIC,
                "getSupportedImageMimeTypes", types, "getSupportedImageMimeTypes", types));

        // Kotlin names a function that takes a Duration after its parameters,
        // so this has the suffix of the server's own one, for an HttpUrl.
        String limit = "(" + CLIENT_BUILDER + "Ljava/lang/String;IJ)" + CLIENT_BUILDER;
        String limitWithDefault =
                "(" + CLIENT_BUILDER + "Ljava/lang/String;IJILjava/lang/Object;)" + CLIENT_BUILDER;
        addMethods(input, output, HOST_RATE_LIMIT,
                new Added(statically, "rateLimitHost-Wn2Vu4Y", limit, "rateLimitHost", limit),
                new Added(statically | Opcodes.ACC_SYNTHETIC, "rateLimitHost-Wn2Vu4Y$default",
                        limitWithDefault, "rateLimitHost", limitWithDefault));
    }

    private static void addMethods(JarFile input, JarOutputStream output, String owner, Added... added)
            throws Exception {
        var writer = new ClassWriter(ClassWriter.COMPUTE_MAXS);
        readClass(input, owner + ".class").accept(new ClassVisitor(Opcodes.ASM9, writer) {
            @Override
            public MethodVisitor visitMethod(int access, String name, String descriptor,
                    String signature, String[] exceptions) {
                for (var addition : added) {
                    if (addition.method.equals(new Method(name, descriptor))) {
                        throw new IllegalArgumentException("The runtime has its own " + owner + "." + name);
                    }
                }
                return super.visitMethod(access, name, descriptor, signature, exceptions);
            }
        }, 0);
        for (var addition : added) {
            var code = new GeneratorAdapter(addition.access, addition.method, null, null, writer);
            Type[] arguments = addition.method.getArgumentTypes();
            if (addition.helper.getArgumentTypes().length > arguments.length) {
                // The helper asks for the source itself too.
                code.loadThis();
            }
            for (int i = 0; i < arguments.length; i++) {
                code.loadArg(i);
                if (arguments[i] == Type.LONG_TYPE) {
                    // The only longs here are Kotlin's packed Durations.
                    code.invokeStatic(DURATION, DURATION_MILLIS);
                }
            }
            code.invokeStatic(SOURCE_API, addition.helper);
            code.returnValue();
            code.endMethod();
        }
        writeClass(output, owner + ".class", writer.toByteArray());
    }

    private static ClassReader readClass(JarFile input, String name) throws Exception {
        var entry = input.getJarEntry(name);
        if (entry == null) {
            throw new IllegalArgumentException("Missing pinned runtime class: " + name);
        }
        try (var bytecode = input.getInputStream(entry)) {
            return new ClassReader(bytecode);
        }
    }

    private static void writeClass(JarOutputStream output, String name, byte[] bytecode) throws Exception {
        output.putNextEntry(new ZipEntry(name));
        output.write(bytecode);
        output.closeEntry();
    }

    private static byte[] fixDexAnalysis(ClassReader input) {
        // DEX translation can undercount the operand stack slots. Upstream routes every
        // analysis through one helper that retries with a larger bound; computing the
        // exact limits first lets the allocation repair reach the method on the first pass.
        int[] replaced = {0};
        var writer = new ClassWriter(0);
        input.accept(new ClassVisitor(Opcodes.ASM9, writer) {
            @Override
            public MethodVisitor visitMethod(int access, String name, String descriptor,
                    String signature, String[] exceptions) {
                var delegate = super.visitMethod(access, name, descriptor, signature, exceptions);
                return new MethodVisitor(Opcodes.ASM9, delegate) {
                    @Override
                    public void visitMethodInsn(int opcode, String owner, String name,
                            String descriptor, boolean isInterface) {
                        if (opcode == Opcodes.INVOKEVIRTUAL && ANALYZER.equals(owner)
                                && "analyze".equals(name) && ANALYZE_SIGNATURE.equals(descriptor)) {
                            name = "analyzeAndComputeMaxs";
                            replaced[0]++;
                        }
                        super.visitMethodInsn(opcode, owner, name, descriptor, isInterface);
                    }
                };
            }
        }, 0);
        if (replaced[0] != 1) {
            throw new IllegalArgumentException("Expected 1 runtime ASM analysis call. Found " + replaced[0]);
        }
        return writer.toByteArray();
    }

    private static byte[] keepUnknownAllocations(ClassReader input) {
        // The allocation repair gives an object the type its use asks for when
        // the two share a parent. A class the runtime does not have looks like
        // Object's sibling, as neither has a known parent, so passing one to an
        // Object parameter (List.add) made it "new Object" with the other
        // class's constructor, and the JVM refused the whole extension class.
        // Object asks for nothing, so there is nothing to repair. The server
        // does the same from v1.0.10.2 on.
        int[] replaced = {0};
        var writer = new ClassWriter(0);
        input.accept(new ClassVisitor(Opcodes.ASM9, writer) {
            @Override
            public MethodVisitor visitMethod(int access, String name, String descriptor,
                    String signature, String[] exceptions) {
                var delegate = super.visitMethod(access, name, descriptor, signature, exceptions);
                if (!"repairAllocation".equals(name) || !REPAIR_SIGNATURE.equals(descriptor)) {
                    return delegate;
                }
                return new MethodVisitor(Opcodes.ASM9, delegate) {
                    @Override
                    public void visitCode() {
                        super.visitCode();
                        var repair = new Label();
                        super.visitLdcInsn("java/lang/Object");
                        super.visitVarInsn(Opcodes.ALOAD, 2);
                        super.visitMethodInsn(Opcodes.INVOKEVIRTUAL, "java/lang/String",
                                "equals", "(Ljava/lang/Object;)Z", false);
                        super.visitJumpInsn(Opcodes.IFEQ, repair);
                        super.visitInsn(Opcodes.ICONST_0);
                        super.visitInsn(Opcodes.IRETURN);
                        super.visitLabel(repair);
                        super.visitFrame(Opcodes.F_SAME, 0, null, 0, null);
                        replaced[0]++;
                    }
                };
            }
        }, 0);
        if (replaced[0] != 1) {
            throw new IllegalArgumentException("Expected 1 runtime allocation repair. Found " + replaced[0]);
        }
        return writer.toByteArray();
    }

    private static byte[] analyzeOnce(ClassReader input) {
        // Five passes over an extension's untouched code each analysed every
        // method again. The first result now serves the others (SourceFrames);
        // repairDexAllocations changes the code, so it keeps its own analysis.
        int[] replaced = {0};
        var writer = new ClassWriter(0);
        input.accept(new ClassVisitor(Opcodes.ASM9, writer) {
            @Override
            public MethodVisitor visitMethod(int access, String name, String descriptor,
                    String signature, String[] exceptions) {
                var delegate = super.visitMethod(access, name, descriptor, signature, exceptions);
                if ("repairDexAllocations".equals(name)) {
                    return delegate;
                }
                return new MethodVisitor(Opcodes.ASM9, delegate) {
                    @Override
                    public void visitMethodInsn(int opcode, String owner, String name,
                            String descriptor, boolean isInterface) {
                        if (HIERARCHY.equals(owner) && "analyzeSources".equals(name)
                                && ANALYZE_SIGNATURE.equals(descriptor)) {
                            name = "kuchieSourceFrames";
                            replaced[0]++;
                        }
                        super.visitMethodInsn(opcode, owner, name, descriptor, isInterface);
                    }
                };
            }

            @Override
            public void visitEnd() {
                super.visitField(Opcodes.ACC_PRIVATE, "kuchieFrames",
                        "L" + SOURCE_FRAMES + ";", null, null).visitEnd();
                writeSourceFrames(super.visitMethod(Opcodes.ACC_PRIVATE | Opcodes.ACC_FINAL,
                        "kuchieSourceFrames", ANALYZE_SIGNATURE, null, null));
                super.visitEnd();
            }
        }, 0);
        if (replaced[0] != 4) {
            throw new IllegalArgumentException("Expected 4 passes over untouched code. Found " + replaced[0]);
        }
        return writer.toByteArray();
    }

    /**
     * if (kuchieFrames == null) kuchieFrames = new SourceFrames();
     * return kuchieFrames.knows(owner, method)
     *         ? kuchieFrames.of(owner, method)
     *         : kuchieFrames.keep(analyzeSources(owner, method), owner, method);
     */
    private static void writeSourceFrames(MethodVisitor code) {
        String field = "L" + SOURCE_FRAMES + ";";
        var ready = new Label();
        var analyze = new Label();
        code.visitCode();
        // The first pass runs in the constructor, before a field could be set there.
        code.visitVarInsn(Opcodes.ALOAD, 0);
        code.visitFieldInsn(Opcodes.GETFIELD, HIERARCHY, "kuchieFrames", field);
        code.visitJumpInsn(Opcodes.IFNONNULL, ready);
        code.visitVarInsn(Opcodes.ALOAD, 0);
        code.visitTypeInsn(Opcodes.NEW, SOURCE_FRAMES);
        code.visitInsn(Opcodes.DUP);
        code.visitMethodInsn(Opcodes.INVOKESPECIAL, SOURCE_FRAMES, "<init>", "()V", false);
        code.visitFieldInsn(Opcodes.PUTFIELD, HIERARCHY, "kuchieFrames", field);
        code.visitLabel(ready);
        code.visitFrame(Opcodes.F_SAME, 0, null, 0, null);
        code.visitVarInsn(Opcodes.ALOAD, 0);
        code.visitFieldInsn(Opcodes.GETFIELD, HIERARCHY, "kuchieFrames", field);
        code.visitVarInsn(Opcodes.ALOAD, 1);
        code.visitVarInsn(Opcodes.ALOAD, 2);
        code.visitMethodInsn(Opcodes.INVOKEVIRTUAL, SOURCE_FRAMES, "knows",
                "(Ljava/lang/String;Lorg/objectweb/asm/tree/MethodNode;)Z", false);
        code.visitJumpInsn(Opcodes.IFEQ, analyze);
        code.visitVarInsn(Opcodes.ALOAD, 0);
        code.visitFieldInsn(Opcodes.GETFIELD, HIERARCHY, "kuchieFrames", field);
        code.visitVarInsn(Opcodes.ALOAD, 1);
        code.visitVarInsn(Opcodes.ALOAD, 2);
        code.visitMethodInsn(Opcodes.INVOKEVIRTUAL, SOURCE_FRAMES, "of", ANALYZE_SIGNATURE, false);
        code.visitInsn(Opcodes.ARETURN);
        code.visitLabel(analyze);
        code.visitFrame(Opcodes.F_SAME, 0, null, 0, null);
        code.visitVarInsn(Opcodes.ALOAD, 0);
        code.visitFieldInsn(Opcodes.GETFIELD, HIERARCHY, "kuchieFrames", field);
        code.visitVarInsn(Opcodes.ALOAD, 0);
        code.visitVarInsn(Opcodes.ALOAD, 1);
        code.visitVarInsn(Opcodes.ALOAD, 2);
        code.visitMethodInsn(Opcodes.INVOKESPECIAL, HIERARCHY, "analyzeSources", ANALYZE_SIGNATURE, false);
        code.visitVarInsn(Opcodes.ALOAD, 1);
        code.visitVarInsn(Opcodes.ALOAD, 2);
        code.visitMethodInsn(Opcodes.INVOKEVIRTUAL, SOURCE_FRAMES, "keep", "([Lorg/objectweb/asm/tree/analysis/Frame;"
                + ANALYZE_SIGNATURE.substring(1), false);
        code.visitInsn(Opcodes.ARETURN);
        code.visitMaxs(4, 3);
        code.visitEnd();
    }

    private static byte[] skipSameValues(ClassReader input) {
        // Where two paths through a method meet, ASM merges each local and
        // stack value of both and compares the result with what it had, even
        // when both paths hold the very same value, as nearly all do. In an
        // interpreter those calls were 40% of a conversion. An interpreter's
        // merge answers its first value when nothing is new, so skipping the
        // calls changes no result.
        var frame = new ClassNode();
        input.accept(frame, 0);
        var merge = frame.methods.stream()
                .filter(method -> "merge".equals(method.name) && MERGE_SIGNATURE.equals(method.desc))
                .findFirst()
                .orElseThrow(() -> new IllegalArgumentException("Missing ASM's frame merge"));
        AbstractInsnNode loopBody = null;
        AbstractInsnNode merged = null;
        LabelNode next = null;
        for (var instruction : merge.instructions) {
            if (loopBody == null && instruction instanceof VarInsnNode load
                    && load.getOpcode() == Opcodes.ALOAD && load.var == 2) {
                loopBody = load;
            } else if (merged == null && instruction instanceof VarInsnNode store
                    && store.getOpcode() == Opcodes.ASTORE && store.var == 5) {
                merged = store;
            } else if (next == null && instruction instanceof JumpInsnNode jump
                    && jump.getOpcode() == Opcodes.IFNE) {
                next = jump.label;
            }
        }
        if (loopBody == null || merged == null || next == null) {
            throw new IllegalArgumentException("ASM's frame merge has changed");
        }
        // if (values[i] == frame.values[i]) continue;
        var same = value(0);
        same.add(value(1));
        same.add(new JumpInsnNode(Opcodes.IF_ACMPEQ, next));
        merge.instructions.insertBefore(loopBody, same);
        // if (v == values[i]) continue;
        var unchanged = new InsnList();
        unchanged.add(new VarInsnNode(Opcodes.ALOAD, 5));
        unchanged.add(value(0));
        unchanged.add(new JumpInsnNode(Opcodes.IF_ACMPEQ, next));
        merge.instructions.insert(merged, unchanged);
        var writer = new ClassWriter(0);
        frame.accept(writer);
        return writer.toByteArray();
    }

    /** {@code values[i]} of the frame in local variable {@code owner}, in ASM's merge loop. */
    private static InsnList value(int owner) {
        var load = new InsnList();
        load.add(new VarInsnNode(Opcodes.ALOAD, owner));
        load.add(new FieldInsnNode(Opcodes.GETFIELD, "org/objectweb/asm/tree/analysis/Frame",
                "values", "[Lorg/objectweb/asm/tree/analysis/Value;"));
        load.add(new VarInsnNode(Opcodes.ILOAD, 4));
        load.add(new InsnNode(Opcodes.AALOAD));
        return load;
    }

    private static byte[] keepImageProtocols(ClassReader input) {
        // The image proxy pins its requests to HTTP/1.1. Cloudflare refuses a
        // browser user agent over HTTP/1.1 (Danbooru's image server answers
        // 403) while the same request over HTTP/2 passes, so drop the pin and
        // let page and poster requests negotiate like the extension's others.
        // The builder stays on the stack: popping the list leaves exactly what
        // protocols() would have returned.
        int[] replaced = {0};
        var writer = new ClassWriter(0);
        input.accept(new ClassVisitor(Opcodes.ASM9, writer) {
            @Override
            public MethodVisitor visitMethod(int access, String name, String descriptor,
                    String signature, String[] exceptions) {
                var delegate = super.visitMethod(access, name, descriptor, signature, exceptions);
                return new MethodVisitor(Opcodes.ASM9, delegate) {
                    @Override
                    public void visitMethodInsn(int opcode, String owner, String name,
                            String descriptor, boolean isInterface) {
                        if (opcode == Opcodes.INVOKEVIRTUAL
                                && "okhttp3/OkHttpClient$Builder".equals(owner)
                                && "protocols".equals(name)
                                && "(Ljava/util/List;)Lokhttp3/OkHttpClient$Builder;".equals(descriptor)) {
                            super.visitInsn(Opcodes.POP);
                            replaced[0]++;
                            return;
                        }
                        super.visitMethodInsn(opcode, owner, name, descriptor, isInterface);
                    }
                };
            }
        }, 0);
        if (replaced[0] < 1) {
            throw new IllegalArgumentException("Expected a runtime image protocol pin. Found none");
        }
        return writer.toByteArray();
    }

    private static byte[] cacheDexTranslation(ClassReader input) {
        // Route the loader's DEX-to-JAR translation through DexJarCache, which
        // takes the same receiver and arguments as a static call.
        int[] replaced = {0};
        var writer = new ClassWriter(0);
        input.accept(new ClassVisitor(Opcodes.ASM9, writer) {
            @Override
            public MethodVisitor visitMethod(int access, String name, String descriptor,
                    String signature, String[] exceptions) {
                var delegate = super.visitMethod(access, name, descriptor, signature, exceptions);
                return new MethodVisitor(Opcodes.ASM9, delegate) {
                    @Override
                    public void visitMethodInsn(int opcode, String owner, String name,
                            String descriptor, boolean isInterface) {
                        if (opcode == Opcodes.INVOKEVIRTUAL && PACKAGE_TOOLS.equals(owner)
                                && "dex2jar".equals(name) && DEX2JAR_SIGNATURE.equals(descriptor)) {
                            super.visitMethodInsn(Opcodes.INVOKESTATIC, DEX_JAR_CACHE, name,
                                    "(L" + PACKAGE_TOOLS + ";Ljava/io/File;Ljava/io/File;)V", false);
                            replaced[0]++;
                            return;
                        }
                        super.visitMethodInsn(opcode, owner, name, descriptor, isInterface);
                    }
                };
            }
        }, 0);
        if (replaced[0] != 1) {
            throw new IllegalArgumentException("Expected 1 runtime DEX translation call. Found " + replaced[0]);
        }
        return writer.toByteArray();
    }

    private static byte[] separateLanes(ClassReader input) {
        // Both ways of calling a loaded extension, by APK and by handle, take
        // its lock here; InvocationLanes picks which one.
        int[] replaced = {0};
        var writer = new ClassWriter(0);
        input.accept(new ClassVisitor(Opcodes.ASM9, writer) {
            @Override
            public MethodVisitor visitMethod(int access, String name, String descriptor,
                    String signature, String[] exceptions) {
                var delegate = super.visitMethod(access, name, descriptor, signature, exceptions);
                return new MethodVisitor(Opcodes.ASM9, delegate) {
                    @Override
                    public void visitMethodInsn(int opcode, String owner, String name,
                            String descriptor, boolean isInterface) {
                        super.visitMethodInsn(opcode, owner, name, descriptor, isInterface);
                        if ((INSTANCE_CACHE + "$Entry").equals(owner)
                                && "getInvocationLock".equals(name) && LOCK_SIGNATURE.equals(descriptor)) {
                            super.visitMethodInsn(Opcodes.INVOKESTATIC, INVOCATION_LANES, "lockFor",
                                    "(Ljava/util/concurrent/locks/ReentrantLock;)"
                                            + "Ljava/util/concurrent/locks/ReentrantLock;", false);
                            replaced[0]++;
                        }
                    }
                };
            }
        }, 0);
        if (replaced[0] != 2) {
            throw new IllegalArgumentException("Expected 2 extension locks. Found " + replaced[0]);
        }
        return writer.toByteArray();
    }

    private static byte[] takeTurnsToLoad(ClassReader input) {
        // The one load in entryFor goes through InvocationLanes, which lets
        // extensions load one or two at a time.
        int[] replaced = {0};
        var writer = new ClassWriter(0);
        input.accept(new ClassVisitor(Opcodes.ASM9, writer) {
            @Override
            public MethodVisitor visitMethod(int access, String name, String descriptor,
                    String signature, String[] exceptions) {
                var delegate = super.visitMethod(access, name, descriptor, signature, exceptions);
                if (!"entryFor".equals(name)) {
                    return delegate;
                }
                return new MethodVisitor(Opcodes.ASM9, delegate) {
                    @Override
                    public void visitMethodInsn(int opcode, String owner, String name,
                            String descriptor, boolean isInterface) {
                        if (opcode == Opcodes.INVOKEINTERFACE && FUNCTION.equals(owner)
                                && "invoke".equals(name)
                                && "(Ljava/lang/Object;)Ljava/lang/Object;".equals(descriptor)) {
                            super.visitMethodInsn(Opcodes.INVOKESTATIC, INVOCATION_LANES, "load",
                                    "(L" + FUNCTION + ";Ljava/lang/Object;)Ljava/lang/Object;", false);
                            replaced[0]++;
                            return;
                        }
                        super.visitMethodInsn(opcode, owner, name, descriptor, isInterface);
                    }
                };
            }
        }, 0);
        if (replaced[0] != 1) {
            throw new IllegalArgumentException("Expected 1 extension load. Found " + replaced[0]);
        }
        return writer.toByteArray();
    }

    private static byte[] compressCaches(ClassReader input) {
        // Extensions compress the files they keep for themselves, such as the
        // filters read from a site, and the server gives them a Zstandard in
        // Java for it. That needs sun.misc.Unsafe, which the iPhone's Java
        // image lacks, so no file was ever written and those filters never
        // appeared. Only the extension that wrote a file reads it, so Deflate,
        // which the image has as native code, does the same job. Responses
        // from the network don't come through here: see fixCompression.
        var replaced = new HashSet<String>();
        var writer = new ClassWriter(0);
        input.accept(new ClassRemapper(writer, new Remapper(Opcodes.ASM9) {
            @Override
            public String map(String name) {
                String codec = CACHE_CODECS.get(name);
                if (codec == null) {
                    return name;
                }
                replaced.add(name);
                return codec;
            }
        }), 0);
        if (!replaced.equals(CACHE_CODECS.keySet())) {
            throw new IllegalArgumentException("Expected 2 runtime cache codecs. Found " + replaced);
        }
        return writer.toByteArray();
    }

    private static byte[] fixCompression(ClassReader input) {
        // The iOS runtime has no Zstandard JNI library. Keep the remaining codecs
        // in their original order for both negotiation and decompression.
        int[] replaced = {0};
        var writer = new ClassWriter(ClassWriter.COMPUTE_FRAMES);
        input.accept(new ClassVisitor(Opcodes.ASM9, writer) {
            @Override
            public MethodVisitor visitMethod(int access, String name, String descriptor,
                    String signature, String[] exceptions) {
                var delegate = super.visitMethod(access, name, descriptor, signature, exceptions);
                if (!name.equals("<init>") || !descriptor.equals(CONSTRUCTOR_SIGNATURE)) {
                    return delegate;
                }
                return new MethodVisitor(Opcodes.ASM9, delegate) {
                    @Override
                    public void visitFieldInsn(int opcode, String owner, String name, String descriptor) {
                        if (opcode == Opcodes.PUTFIELD && owner.equals(COMPRESSION.getInternalName())
                                && name.equals("algorithms") && descriptor.equals(ALGORITHMS.getDescriptor())) {
                            super.visitMethodInsn(Opcodes.INVOKESTATIC, owner,
                                    SUPPORTED_ALGORITHMS.getName(), SUPPORTED_ALGORITHMS.getDescriptor(), false);
                            replaced[0]++;
                        }
                        super.visitFieldInsn(opcode, owner, name, descriptor);
                    }
                };
            }
        }, ClassReader.SKIP_FRAMES);
        if (replaced[0] != 1) {
            throw new IllegalArgumentException("Expected 1 runtime compression initialization. Found " + replaced[0]);
        }
        addSupportedAlgorithms(writer);
        return writer.toByteArray();
    }

    private static void addSupportedAlgorithms(ClassWriter writer) {
        var method = new GeneratorAdapter(Opcodes.ACC_PRIVATE | Opcodes.ACC_STATIC,
                SUPPORTED_ALGORITHMS, null, null, writer);
        Type list = Type.getType(java.util.ArrayList.class);
        Type string = Type.getType(String.class);
        method.newInstance(list);
        method.dup();
        method.invokeConstructor(list, Method.getMethod("void <init>()"));
        int supported = method.newLocal(list);
        method.storeLocal(supported);
        int index = method.newLocal(Type.INT_TYPE);
        method.push(0);
        method.storeLocal(index);
        var next = method.mark();
        method.loadLocal(index);
        method.loadArg(0);
        method.arrayLength();
        var complete = method.newLabel();
        method.ifICmp(GeneratorAdapter.GE, complete);
        method.loadArg(0);
        method.loadLocal(index);
        method.arrayLoad(ALGORITHM);
        int codec = method.newLocal(ALGORITHM);
        method.storeLocal(codec);
        method.push("zstd");
        method.loadLocal(codec);
        method.invokeInterface(ALGORITHM, Method.getMethod("String getEncoding()"));
        method.invokeVirtual(string, Method.getMethod("boolean equalsIgnoreCase(String)"));
        var skip = method.newLabel();
        method.ifZCmp(GeneratorAdapter.NE, skip);
        method.loadLocal(supported);
        method.loadLocal(codec);
        method.invokeVirtual(list, Method.getMethod("boolean add(Object)"));
        method.pop();
        method.mark(skip);
        method.iinc(index, 1);
        method.goTo(next);
        method.mark(complete);
        method.loadLocal(supported);
        method.push(0);
        method.newArray(ALGORITHM);
        method.invokeVirtual(list, Method.getMethod("Object[] toArray(Object[])"));
        method.checkCast(ALGORITHMS);
        method.returnValue();
        method.endMethod();
    }

    private static byte[] protectImageTokens(ClassReader input) {
        // The loopback image route uses bearer URLs. Hash each key followed by
        // a process-local secret so public comic identifiers cannot reconstruct a URL.
        int[] initialized = {0};
        int[] protectedTokens = {0};
        var writer = new ClassWriter(ClassWriter.COMPUTE_MAXS);
        input.accept(new ClassVisitor(Opcodes.ASM9, writer) {
            @Override
            public FieldVisitor visitField(int access, String name, String descriptor,
                    String signature, Object value) {
                if (name.equals(IMAGE_SECRET)) {
                    throw new IllegalArgumentException("Unexpected runtime image token field");
                }
                return super.visitField(access, name, descriptor, signature, value);
            }

            @Override
            public MethodVisitor visitMethod(int access, String name, String descriptor,
                    String signature, String[] exceptions) {
                var delegate = super.visitMethod(access, name, descriptor, signature, exceptions);
                if (name.equals("<clinit>")) {
                    return new MethodVisitor(Opcodes.ASM9, delegate) {
                        @Override
                        public void visitCode() {
                            super.visitCode();
                            super.visitTypeInsn(Opcodes.NEW, "java/security/SecureRandom");
                            super.visitInsn(Opcodes.DUP);
                            super.visitMethodInsn(Opcodes.INVOKESPECIAL,
                                    "java/security/SecureRandom", "<init>", "()V", false);
                            super.visitIntInsn(Opcodes.BIPUSH, 32);
                            super.visitIntInsn(Opcodes.NEWARRAY, Opcodes.T_BYTE);
                            super.visitInsn(Opcodes.DUP_X1);
                            super.visitMethodInsn(Opcodes.INVOKEVIRTUAL,
                                    "java/security/SecureRandom", "nextBytes", "([B)V", false);
                            super.visitFieldInsn(Opcodes.PUTSTATIC, IMAGE_PROXY, IMAGE_SECRET, "[B");
                            initialized[0]++;
                        }
                    };
                }
                if (name.equals("tokenForKey") && descriptor.equals("(Ljava/lang/String;)Ljava/lang/String;")) {
                    return new MethodVisitor(Opcodes.ASM9, delegate) {
                        @Override
                        public void visitMethodInsn(int opcode, String owner, String name,
                                String descriptor, boolean isInterface) {
                            if (opcode == Opcodes.INVOKEVIRTUAL && owner.equals("java/security/MessageDigest")
                                    && name.equals("digest") && descriptor.equals("([B)[B")) {
                                super.visitInsn(Opcodes.DUP2);
                                super.visitMethodInsn(Opcodes.INVOKEVIRTUAL,
                                        owner, "update", "([B)V", false);
                                super.visitInsn(Opcodes.POP);
                                super.visitFieldInsn(Opcodes.GETSTATIC, IMAGE_PROXY, IMAGE_SECRET, "[B");
                                protectedTokens[0]++;
                            }
                            super.visitMethodInsn(opcode, owner, name, descriptor, isInterface);
                        }
                    };
                }
                return delegate;
            }
        }, 0);
        if (initialized[0] != 1 || protectedTokens[0] != 1) {
            throw new IllegalArgumentException("Missing pinned runtime image token initialization");
        }
        writer.visitField(Opcodes.ACC_PRIVATE | Opcodes.ACC_STATIC | Opcodes.ACC_FINAL,
                IMAGE_SECRET, "[B", null, null).visitEnd();
        return writer.toByteArray();
    }
}
