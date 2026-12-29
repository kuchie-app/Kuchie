package app.cash.quickjs;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import io.roastedroot.quickjs4j.core.Builtins;
import io.roastedroot.quickjs4j.core.Engine;
import io.roastedroot.quickjs4j.core.Runner;
import java.io.Closeable;
import java.lang.reflect.Array;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Executors;

/**
 * Runs an extension's JavaScript the way QuickJs does on Android. It stands in
 * for the server's class of this name, which failed on every script: it cut
 * its result marker at the wrong place, took one expression only, would have
 * answered a second call with the first result, and hid JavaScript errors.
 */
public final class QuickJs implements Closeable {
    private static final ObjectMapper JSON = new ObjectMapper();
    private static final String BRIDGE = "kuchieQuickJs";

    /** Enough for the engine's own limit to end a runaway recursion first. */
    private static final long STACK_BYTES = 16 << 20;

    // Numbers JSON has no form for travel as {"number": "NaN"}.
    private static final String CODEC = """
            const encode = (value) => {
              if (typeof value === 'number') return Number.isFinite(value) ? value : { number: String(value) };
              if (typeof value === 'string' || typeof value === 'boolean') return value;
              return Array.isArray(value) ? Array.from(value, (item) => encode(item)) : null;
            };
            const decode = (value) => Array.isArray(value) ? value.map(decode)
              : value !== null && typeof value === 'object' ? Number(value.number) : value;
            """;

    // An indirect eval runs a whole script in the global scope and gives the
    // value of its last statement. Text goes as it is: encoding a long one
    // twice takes seconds without a JIT.
    private static final String EVALUATE = CODEC + """
            let answer;
            try {
              const value = (0, eval)(kuchieQuickJs.input());
              answer = typeof value === 'string' ? value : { value: encode(value) };
            } catch (error) {
              answer = { error: String(error?.message ?? error) };
            }
            if (typeof answer === 'string') kuchieQuickJs.text(answer);
            else kuchieQuickJs.answer(JSON.stringify(answer));
            """;

    private static final String BIND = CODEC + """
            const { name, methods } = JSON.parse(kuchieQuickJs.input());
            globalThis[name] = Object.fromEntries(methods.map((method) => [method, (...values) => {
              const result = JSON.parse(kuchieQuickJs.call(JSON.stringify([name, method, values.map(encode)])));
              if ('error' in result) throw new Error(result.error);
              return decode(result.value);
            }]));
            """;

    private record Bound(Object object, Map<String, Method> methods) {}

    private final Map<String, Bound> bound = new HashMap<>();
    private Runner runner;
    private String input;
    private String text;
    private String answer;
    private Throwable thrown;

    private QuickJs() {
        runner = start();
    }

    private Runner start() {
        var builtins = Builtins.builder(BRIDGE)
                .addVoidToString("input", () -> input)
                .addStringToVoid("text", value -> text = value)
                .addStringToVoid("answer", value -> answer = value)
                .addStringToString("call", this::call)
                .build();
        return Runner.builder()
                .withEngine(Engine.builder().addBuiltins(builtins).build())
                .withExecutorService(Executors.newSingleThreadExecutor(work -> {
                    var thread = new Thread(null, work, "quickjs", STACK_BYTES);
                    thread.setDaemon(true);
                    return thread;
                }))
                .build();
    }

    public static QuickJs create() {
        return new QuickJs();
    }

    public Object evaluate(String script, String fileName) {
        return evaluate(script);
    }

    /** The value of the script's last statement; an object that is not an array gives null. */
    public Object evaluate(String script) {
        thrown = null;
        text = null;
        run(EVALUATE, script);
        if (text != null) {
            return text;
        }
        Map<?, ?> result = read(answer, Map.class);
        if (result.containsKey("error")) {
            throw new QuickJsException((String) result.get("error"), thrown);
        }
        return decode(result.get("value"));
    }

    public byte[] compile(String script, String fileName) {
        return script.getBytes(StandardCharsets.UTF_8);
    }

    public Object execute(byte[] compiled) {
        return evaluate(new String(compiled, StandardCharsets.UTF_8));
    }

    /** Scripts can call the methods of {@code type} on {@code object} under this name. */
    public <T> void set(String name, Class<T> type, T object) {
        Map<String, Method> methods = new HashMap<>();
        for (var method : type.getMethods()) {
            if (method.getDeclaringClass() != Object.class) {
                methods.put(method.getName(), method);
            }
        }
        bound.put(name, new Bound(object, methods));
        run(BIND, write(Map.of("name", name, "methods", methods.keySet())));
    }

    @Override
    public void close() {
        if (runner != null) {
            runner.close();
            runner = null;
        }
    }

    private void run(String script, String input) {
        if (runner == null) {
            throw new IllegalStateException("QuickJs instance was closed");
        }
        this.input = input;
        try {
            runner.compileAndExec(script);
        } catch (RuntimeException error) {
            // JavaScript errors come back as an answer, so the engine itself
            // broke. It can't go on; what later scripts find is a new one.
            runner.close();
            runner = start();
            throw new QuickJsException("The JavaScript engine stopped", error);
        } finally {
            this.input = null;
        }
    }

    private String call(String request) {
        List<?> call = read(request, List.class);
        var target = bound.get((String) call.get(0));
        var method = target.methods().get((String) call.get(1));
        List<?> values = (List<?>) call.get(2);
        try {
            Class<?>[] types = method.getParameterTypes();
            var arguments = new Object[types.length];
            for (int i = 0; i < types.length; i++) {
                Object value = i < values.size() ? decode(values.get(i)) : null;
                arguments[i] = types[i].isInstance(value) ? value : JSON.convertValue(value, types[i]);
            }
            method.setAccessible(true);
            return write(Collections.singletonMap("value", encode(method.invoke(target.object(), arguments))));
        } catch (InvocationTargetException error) {
            thrown = error.getCause();
        } catch (ReflectiveOperationException | RuntimeException error) {
            thrown = error;
        }
        return write(Map.of("error", String.valueOf(thrown.getMessage())));
    }

    private static Object decode(Object value) {
        if (value instanceof List<?> items) {
            return items.stream().map(QuickJs::decode).toArray();
        }
        if (value instanceof Map<?, ?> number) {
            return Double.valueOf((String) number.get("number"));
        }
        if (value instanceof Number number && number.doubleValue() != number.intValue()) {
            return number.doubleValue();
        }
        return value instanceof Number number ? (Object) number.intValue() : value;
    }

    private static Object encode(Object value) {
        if (value instanceof Double number && !Double.isFinite(number)) {
            return Map.of("number", number.toString());
        }
        if (value != null && value.getClass().isArray()) {
            List<Object> items = new ArrayList<>();
            for (int i = 0; i < Array.getLength(value); i++) {
                items.add(encode(Array.get(value, i)));
            }
            return items;
        }
        return value instanceof String || value instanceof Number || value instanceof Boolean ? value : null;
    }

    private static <T> T read(String json, Class<T> type) {
        try {
            return JSON.readValue(json, type);
        } catch (JsonProcessingException error) {
            throw new QuickJsException(error.getMessage(), error);
        }
    }

    private static String write(Object value) {
        try {
            return JSON.writeValueAsString(value);
        } catch (JsonProcessingException error) {
            throw new QuickJsException(error.getMessage(), error);
        }
    }
}
