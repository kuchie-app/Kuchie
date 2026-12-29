import app.cash.quickjs.QuickJs;
import app.cash.quickjs.QuickJsException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.function.Supplier;

/** Checks that extensions' JavaScript gives what QuickJs gives on Android. See check_extension_runtime.sh. */
public final class QuickJsCheck {
    public interface Tools {
        String join(String text, int number);

        double half(double number);

        boolean not(boolean value);

        String[] split(String text);

        int count(String[] items);

        Object nothing();

        void fail();
    }

    private static final Tools TOOLS = new Tools() {
        public String join(String text, int number) { return text + number; }

        public double half(double number) { return number / 2; }

        public boolean not(boolean value) { return !value; }

        public String[] split(String text) { return text.split(","); }

        public int count(String[] items) { return items.length; }

        public Object nothing() { return null; }

        public void fail() { throw new IllegalStateException("no"); }
    };

    private static final String PACKED = "eval(function(p,a,c,k,e,d){while(c--)if(k[c])p=p.replace("
            + "new RegExp('\\\\b'+c.toString(a)+'\\\\b','g'),k[c]);return p}"
            + "('0 1=\\'2\\';1',3,3,'var|w|ok'.split('|'),0,{}))";

    private static int failures;

    public static void main(String[] arguments) throws Exception {
        try (var js = QuickJs.create()) {
            values(js);
            errors(js);
            javaObjects(js);
        }
        var closed = QuickJs.create();
        closed.close();
        closed.close();
        expect("closed", () -> closed.evaluate("1"),
                "java.lang.IllegalStateException: QuickJs instance was closed");
        sideBySide();
        System.out.println(failures == 0 ? "QuickJs: all as expected" : "QuickJs: " + failures + " wrong");
        System.exit(failures == 0 ? 0 : 1);
    }

    private static void values(QuickJs js) {
        expect("sum", () -> js.evaluate("1+2"), "Integer:3");
        expect("second call", () -> js.evaluate("'b'+4"), "String:b4");
        expect("empty text", () -> js.evaluate("''"), "String:");
        expect("number after text", () -> js.evaluate("5"), "Integer:5");
        expect("several statements", () -> js.evaluate("var k = 'abc';\n"
                + "function reverse(s) { return s.split('').reverse().join('') }\nreverse(k);"), "String:cba");
        expect("kept between calls", () -> js.evaluate("reverse('xyz')"), "String:zyx");
        expect("undefined", () -> js.evaluate("undefined"), "null");
        expect("null", () -> js.evaluate("null"), "null");
        expect("nothing", () -> js.evaluate(""), "null");
        expect("declaration", () -> js.evaluate("var n = 5;"), "null");
        expect("boolean", () -> js.evaluate("1 < 2"), "Boolean:true");
        expect("fraction", () -> js.evaluate("1/4"), "Double:0.25");
        expect("whole quotient", () -> js.evaluate("10/2"), "Integer:5");
        expect("large number", () -> js.evaluate("Math.pow(2, 40)"), "Double:1.099511627776E12");
        expect("not a number", () -> js.evaluate("0/0"), "Double:NaN");
        expect("infinity", () -> js.evaluate("-1/0"), "Double:-Infinity");
        expect("array", () -> js.evaluate("['a', 1, [true, null], {x: 1}, 0.5]"),
                "[String:a, Integer:1, [Boolean:true, null], null, Double:0.5]");
        expect("array with a hole", () -> js.evaluate("[, 1]"), "[null, Integer:1]");
        expect("object", () -> js.evaluate("({a: 1})"), "null");
        expect("function", () -> js.evaluate("(function () {})"), "null");
        expect("object as text", () -> js.evaluate("JSON.stringify({a: [1, 'é\\n']})"),
                "String:{\"a\":[1,\"é\\n\"]}");
        expect("other scripts", () -> js.evaluate("'漫画 \uD83D\uDE00 \u2028 \"q\" \\\\ \\n'"),
                "String:漫画 \uD83D\uDE00 \u2028 \"q\" \\ \n");
        expect("its own console", () -> js.evaluate("console.log('QUICJS_RESULT:9'); 7"), "Integer:7");
        expect("strict mode", () -> js.evaluate("'use strict'; var s = 1; s + 1"), "Integer:2");
        expect("packed script", () -> js.evaluate(PACKED), "String:ok");
        expect("file name", () -> js.evaluate("3", "a.js"), "Integer:3");
        expect("compiled", () -> js.execute(js.compile("var z = 8; z + 'é'", "a.js")), "String:8é");
        expect("long text", () -> ((String) js.evaluate("'" + "x".repeat(100_000) + "' + 1")).length(),
                "Integer:100001");
    }

    private static void errors(QuickJs js) {
        expect("error", () -> js.evaluate("throw new TypeError('boom')"), "JavaScript error: boom");
        expect("thrown number", () -> js.evaluate("throw 2"), "JavaScript error: 2");
        expect("thrown null", () -> js.evaluate("throw null"), "JavaScript error: null");
        expect("unknown name", () -> js.evaluate("nope()"), "JavaScript error: 'nope' is not defined");
        expect("syntax", () -> js.evaluate("var x = = 3"),
                "JavaScript error: unexpected token in expression: '='");
        expect("after an error", () -> js.evaluate("reverse('ab')"), "String:ba");
        expect("endless recursion", () -> js.evaluate("(function f() { return f() + 1 })()"),
                "JavaScript error: The JavaScript engine stopped");
        expect("after endless recursion", () -> js.evaluate("4"), "Integer:4");
    }

    private static void javaObjects(QuickJs js) {
        js.set("tools", Tools.class, TOOLS);
        expect("Java methods", () -> js.evaluate(
                "tools.join('a', 2) + tools.half(3) + tools.not(true) + tools.nothing()"), "String:a21.5falsenull");
        expect("Java arrays", () -> js.evaluate("tools.split('a,b').concat(tools.count(['p', 'q', 'r']))"),
                "[String:a, String:b, Integer:3]");
        expect("not a number in Java", () -> js.evaluate("isNaN(tools.half(NaN))"), "Boolean:true");
        expect("Java error", () -> js.evaluate("tools.fail()"),
                "JavaScript error: no, from java.lang.IllegalStateException: no");
        expect("caught Java error", () -> js.evaluate("try { tools.fail() } catch (e) { 'got ' + e.message }"),
                "String:got no");
        expect("later error", () -> js.evaluate("throw new Error('own')"), "JavaScript error: own");
    }

    private static void sideBySide() throws Exception {
        try (var pool = Executors.newFixedThreadPool(4)) {
            List<Future<Object>> results = new ArrayList<>();
            for (int i = 0; i < 8; i++) {
                int number = i;
                results.add(pool.submit(() -> {
                    try (var js = QuickJs.create()) {
                        js.evaluate("var v = " + number);
                        return js.evaluate("v * 2");
                    }
                }));
            }
            for (int i = 0; i < results.size(); i++) {
                Object result = results.get(i).get();
                expect("engine " + i + " beside others", () -> result, "Integer:" + i * 2);
            }
        }
    }

    private static void expect(String what, Supplier<Object> script, String expected) {
        String result;
        try {
            result = describe(script.get());
        } catch (QuickJsException error) {
            result = "JavaScript error: " + error.getMessage();
            if (error.getCause() instanceof IllegalStateException) {
                result += ", from " + error.getCause();
            }
        } catch (RuntimeException error) {
            result = error.toString();
        }
        if (!result.equals(expected)) {
            failures++;
            System.out.println("WRONG " + what + ": " + result + "\n  expected " + expected);
        }
    }

    private static String describe(Object value) {
        if (value instanceof Object[] items) {
            return Arrays.stream(items).map(QuickJsCheck::describe).toList().toString();
        }
        return value == null ? "null" : value.getClass().getSimpleName() + ":" + value;
    }
}
