import java.nio.file.Files;
import java.nio.file.Path;
import java.util.jar.JarFile;
import java.util.jar.JarOutputStream;
import java.util.zip.ZipEntry;
import org.objectweb.asm.ClassReader;
import org.objectweb.asm.ClassVisitor;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.FieldVisitor;
import org.objectweb.asm.MethodVisitor;
import org.objectweb.asm.Opcodes;
import org.objectweb.asm.Type;
import org.objectweb.asm.commons.GeneratorAdapter;
import org.objectweb.asm.commons.Method;

/** Applies compatibility fixes to the checksum-pinned upstream v16 runtime. */
public final class BytecodeOverlay {
    private static final String CLASS_HIERARCHY = "mextensionserver/util/BytecodeEditor$ClassHierarchy.class";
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
            writeClass(output, CLASS_HIERARCHY, fixDexAnalysis(readClass(input, CLASS_HIERARCHY)));
            String compressionClass = COMPRESSION.getInternalName() + ".class";
            writeClass(output, compressionClass, fixCompression(readClass(input, compressionClass)));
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
