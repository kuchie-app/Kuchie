package io.kuchie.runtime;

import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import org.objectweb.asm.Opcodes;
import org.objectweb.asm.tree.AbstractInsnNode;
import org.objectweb.asm.tree.MethodInsnNode;
import org.objectweb.asm.tree.MethodNode;
import org.objectweb.asm.tree.analysis.Frame;
import org.objectweb.asm.tree.analysis.SourceValue;

/**
 * Where the values in an extension's methods come from, worked out once per
 * method while the extension is converted.
 *
 * <p>The server reads this from the same untouched code in five passes and
 * analysed every method again in each. On an iPhone, where Java runs in an
 * interpreter, that was over half of the time an extension takes to open
 * after it is installed or updated. BytecodeOverlay routes those passes here;
 * the last one, which rewrites the code, still analyses it itself.
 */
public final class SourceFrames {
    private final Map<String, Frame<SourceValue>[]> methods = new HashMap<>();

    private static String key(String owner, MethodNode method) {
        return owner + '.' + method.name + method.desc;
    }

    /** Whether {@code method} was analysed before, with or without a result. */
    public boolean knows(String owner, MethodNode method) {
        String key = key(owner, method);
        if (!methods.containsKey(key)) {
            return false;
        }
        Frame<SourceValue>[] frames = methods.get(key);
        return frames == null || frames.length == method.instructions.size();
    }

    /** Null when the method could not be analysed, as the server's own answer is. */
    public Frame<SourceValue>[] of(String owner, MethodNode method) {
        return methods.get(key(owner, method));
    }

    /**
     * Keeps what the passes read of {@code frames}: the operand stack where a
     * method is called or a value returned. All frames of a large extension
     * would not fit a 2 GB device's heap.
     */
    public Frame<SourceValue>[] keep(
            Frame<SourceValue>[] frames, String owner, MethodNode method) {
        Frame<SourceValue>[] kept = null;
        if (frames != null) {
            kept = Arrays.copyOf(frames, frames.length);
            AbstractInsnNode instruction = method.instructions.getFirst();
            for (int i = 0; i < kept.length; i++, instruction = instruction.getNext()) {
                kept[i] = frames[i] != null && (instruction instanceof MethodInsnNode
                        || instruction.getOpcode() == Opcodes.ARETURN) ? stackOf(frames[i]) : null;
            }
        }
        methods.put(key(owner, method), kept);
        return kept;
    }

    private static Frame<SourceValue> stackOf(Frame<SourceValue> frame) {
        int size = frame.getStackSize();
        var stack = new Frame<SourceValue>(0, size);
        for (int i = 0; i < size; i++) {
            stack.push(frame.getStack(i));
        }
        return stack;
    }
}
