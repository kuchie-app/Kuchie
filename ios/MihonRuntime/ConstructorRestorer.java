package io.kuchie.runtime;

import com.googlecode.d2j.DexConstants;
import com.googlecode.d2j.Method;
import com.googlecode.d2j.reader.BaseDexFileReader;
import com.googlecode.d2j.reader.Op;
import com.googlecode.d2j.visitors.DexClassVisitor;
import com.googlecode.d2j.visitors.DexCodeVisitor;
import com.googlecode.d2j.visitors.DexFileVisitor;
import com.googlecode.d2j.visitors.DexMethodVisitor;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Restores the constructors R8 removes from minified extensions.
 *
 * <p>R8 drops a constructor that only calls its parent's and makes callers
 * call the parent's directly: {@code new Child} followed by
 * {@code Parent.<init>}. ART accepts that; the JVM doesn't, and dex2jar
 * "fixes" it by creating the parent instead. Filters then come out as the
 * wrong class (a cast fails in the extension's search) or as an abstract one
 * (InstantiationError), so searching such a source always failed.
 *
 * <p>This reader shows dex2jar each such child with the constructor it lost,
 * forwarding to the parent's, and points the call at it, so the translated
 * code creates the class the extension meant.
 */
final class ConstructorRestorer implements BaseDexFileReader {
    private final BaseDexFileReader dex;
    /** Class → its parent, for every class in the DEX. */
    private final Map<String, String> parents = new HashMap<>();
    /** Class → descriptors of the constructors it declares. */
    private final Map<String, Set<String>> constructors = new HashMap<>();
    /** Class → constructors to add: descriptor → the parent constructor. */
    private final Map<String, Map<String, Method>> missing = new LinkedHashMap<>();

    ConstructorRestorer(BaseDexFileReader dex) {
        this.dex = dex;
        dex.accept(new Survey(), 0);
        dex.accept(new FindMissing(), 0);
    }

    /** How many constructors were restored; zero leaves the DEX as it was. */
    int restoredCount() {
        int count = 0;
        for (Map<String, Method> added : missing.values()) {
            count += added.size();
        }
        return count;
    }

    @Override
    public int getDexVersion() {
        return dex.getDexVersion();
    }

    @Override
    public List<String> getClassNames() {
        return dex.getClassNames();
    }

    @Override
    public void accept(DexFileVisitor visitor) {
        dex.accept(new Restore(visitor));
    }

    @Override
    public void accept(DexFileVisitor visitor, int config) {
        dex.accept(new Restore(visitor), config);
    }

    @Override
    public void accept(DexFileVisitor visitor, int classIndex, int config) {
        dex.accept(new Restore(visitor), classIndex, config);
    }

    private static String descriptor(Method method) {
        return String.join("", method.getParameterTypes());
    }

    private boolean isAncestor(String ancestor, String type) {
        for (String parent = parents.get(type); parent != null; parent = parents.get(parent)) {
            if (parent.equals(ancestor)) {
                return true;
            }
        }
        return false;
    }

    /** The class a constructor call on [args]' receiver should go to, if any. */
    private String restoredOwner(Map<Integer, String> created, Op op, int[] args, Method method) {
        if ((op != Op.INVOKE_DIRECT && op != Op.INVOKE_DIRECT_RANGE)
                || !"<init>".equals(method.getName()) || args.length == 0) {
            return null;
        }
        String type = created.get(args[0]);
        if (type == null || type.equals(method.getOwner()) || !isAncestor(method.getOwner(), type)) {
            return null;
        }
        Set<String> declared = constructors.get(type);
        return declared != null && declared.contains(descriptor(method)) ? null : type;
    }

    /** Tracks which register holds a just-created object of which class. */
    private static void track(Map<Integer, String> created, Op op, int to, int from) {
        if (op == Op.MOVE_OBJECT || op == Op.MOVE_OBJECT_FROM16 || op == Op.MOVE_OBJECT_16) {
            String type = created.get(from);
            if (type == null) {
                created.remove(to);
            } else {
                created.put(to, type);
            }
        }
    }

    private final class Survey extends DexFileVisitor {
        @Override
        public DexClassVisitor visit(int access, String name, String superName, String[] interfaces) {
            if (superName != null) {
                parents.put(name, superName);
            }
            Set<String> declared = constructors.computeIfAbsent(name, key -> new HashSet<>());
            return new DexClassVisitor() {
                @Override
                public DexMethodVisitor visitMethod(int methodAccess, Method method) {
                    if ("<init>".equals(method.getName())) {
                        declared.add(descriptor(method));
                    }
                    return null;
                }
            };
        }
    }

    private final class FindMissing extends DexFileVisitor {
        @Override
        public DexClassVisitor visit(int access, String name, String superName, String[] interfaces) {
            return new DexClassVisitor() {
                @Override
                public DexMethodVisitor visitMethod(int methodAccess, Method method) {
                    return new DexMethodVisitor() {
                        @Override
                        public DexCodeVisitor visitCode() {
                            Map<Integer, String> created = new HashMap<>();
                            return new DexCodeVisitor() {
                                @Override
                                public void visitTypeStmt(Op op, int a, int b, String type) {
                                    if (op == Op.NEW_INSTANCE) {
                                        created.put(a, type);
                                    }
                                }

                                @Override
                                public void visitStmt2R(Op op, int a, int b) {
                                    track(created, op, a, b);
                                }

                                @Override
                                public void visitMethodStmt(Op op, int[] args, Method call) {
                                    String type = restoredOwner(created, op, args, call);
                                    if (type != null) {
                                        missing.computeIfAbsent(type, key -> new LinkedHashMap<>())
                                                .putIfAbsent(descriptor(call), call);
                                    }
                                }
                            };
                        }
                    };
                }
            };
        }
    }

    private final class Restore extends DexFileVisitor {
        Restore(DexFileVisitor visitor) {
            super(visitor);
        }

        @Override
        public DexClassVisitor visit(int access, String name, String superName, String[] interfaces) {
            DexClassVisitor target = super.visit(access, name, superName, interfaces);
            if (target == null) {
                return null;
            }
            return new DexClassVisitor(target) {
                @Override
                public DexMethodVisitor visitMethod(int methodAccess, Method method) {
                    DexMethodVisitor methodTarget = super.visitMethod(methodAccess, method);
                    if (methodTarget == null) {
                        return null;
                    }
                    return new DexMethodVisitor(methodTarget) {
                        @Override
                        public DexCodeVisitor visitCode() {
                            DexCodeVisitor codeTarget = super.visitCode();
                            if (codeTarget == null) {
                                return null;
                            }
                            Map<Integer, String> created = new HashMap<>();
                            return new DexCodeVisitor(codeTarget) {
                                @Override
                                public void visitTypeStmt(Op op, int a, int b, String type) {
                                    if (op == Op.NEW_INSTANCE) {
                                        created.put(a, type);
                                    }
                                    super.visitTypeStmt(op, a, b, type);
                                }

                                @Override
                                public void visitStmt2R(Op op, int a, int b) {
                                    track(created, op, a, b);
                                    super.visitStmt2R(op, a, b);
                                }

                                @Override
                                public void visitMethodStmt(Op op, int[] args, Method call) {
                                    String type = restoredOwner(created, op, args, call);
                                    super.visitMethodStmt(op, args, type == null ? call
                                            : new Method(type, "<init>",
                                                    call.getParameterTypes(), "V"));
                                }
                            };
                        }
                    };
                }

                @Override
                public void visitEnd() {
                    Map<String, Method> added = missing.get(name);
                    if (added != null) {
                        for (Method parent : added.values()) {
                            addConstructor(this, name, parent);
                        }
                    }
                    super.visitEnd();
                }
            };
        }
    }

    /** Adds {@code name.<init>} with [parent]'s parameters, calling [parent]. */
    private static void addConstructor(DexClassVisitor visitor, String name, Method parent) {
        String[] parameters = parent.getParameterTypes();
        Method constructor = new Method(name, "<init>", parameters, "V");
        DexMethodVisitor method = visitor.visitMethod(
                DexConstants.ACC_PUBLIC | DexConstants.ACC_CONSTRUCTOR | DexConstants.ACC_SYNTHETIC,
                constructor);
        if (method == null) {
            return;
        }
        DexCodeVisitor code = method.visitCode();
        if (code != null) {
            // Arguments arrive in the last registers; with no locals they are
            // all of them: this, then each parameter (two for long and double).
            int registers = 1;
            for (String parameter : parameters) {
                registers += parameter.equals("J") || parameter.equals("D") ? 2 : 1;
            }
            int[] args = new int[registers];
            for (int i = 0; i < registers; i++) {
                args[i] = i;
            }
            code.visitRegister(registers);
            code.visitMethodStmt(
                    registers > 5 ? Op.INVOKE_DIRECT_RANGE : Op.INVOKE_DIRECT, args, parent);
            code.visitStmt0R(Op.RETURN_VOID);
            code.visitEnd();
        }
        method.visitEnd();
    }
}
