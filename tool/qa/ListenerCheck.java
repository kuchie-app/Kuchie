import io.kuchie.runtime.ExtensionRuntime;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.foreign.FunctionDescriptor;
import java.lang.foreign.Linker;
import java.lang.foreign.ValueLayout;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.time.Duration;

/**
 * Checks that the runtime's listener rests once iOS has taken its socket, and that the next start
 * opens a new one. The sockets can only be taken on a Mac. See check_extension_runtime.sh.
 */
public final class ListenerCheck {
    private static final String TOKEN = "0123456789abcdef0123456789abcdef";

    public static void main(String[] arguments) throws Throwable {
        String directory = Files.createTempDirectory("kuchie-listener").toString();
        int port = ExtensionRuntime.start(0, directory, TOKEN);
        for (int i = 0; i < 50; i++) {
            answers(port);
        }
        check("the same listener stays", ExtensionRuntime.start(0, directory, TOKEN) == port);
        // Blocked in accept, the JDK tries a dead socket again in native code without a pause.
        check("waits in poll, not in accept", waitsIn("poll"));

        if (System.getProperty("os.name").startsWith("Mac")) {
            try (var open = new Socket("127.0.0.1", port)) {
                open.getOutputStream().write("GET /capabilities HTTP/1.1\r\n".getBytes());
                takeSockets();
                Thread.sleep(500);
                long used = processorTime().toMillis();
                Thread.sleep(2000);
                used = processorTime().toMillis() - used;
                check("rests without its socket, used " + used + " ms in 2 s", used < 400);
            }
            int next = ExtensionRuntime.start(0, directory, TOKEN);
            check("a new listener opens", next != port);
            answers(next);
        }
        System.out.println("The listener is fine");
        System.exit(0);
    }

    /** What iOS does to a suspended app, here to this process only. */
    private static void takeSockets() throws Throwable {
        var linker = Linker.nativeLinker();
        var function = linker.downcallHandle(
                linker.defaultLookup().find("pid_shutdown_sockets").orElseThrow(),
                FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.JAVA_INT, ValueLayout.JAVA_INT));
        int result = (int) function.invokeExact((int) ProcessHandle.current().pid(), 2);
        check("the sockets are taken", result == 0);
    }

    private static Duration processorTime() {
        return ProcessHandle.current().info().totalCpuDuration().orElseThrow();
    }

    private static boolean waitsIn(String method) throws InterruptedException {
        for (int i = 0; i < 50; i++) {
            for (var entry : Thread.getAllStackTraces().entrySet()) {
                var stack = entry.getValue();
                if (entry.getKey().getName().equals("NanoHttpd Main Listener") && stack.length > 0
                        && stack[0].getMethodName().equals(method)) {
                    return true;
                }
            }
            Thread.sleep(20);
        }
        return false;
    }

    private static void answers(int port) throws Exception {
        try (var socket = new Socket("127.0.0.1", port)) {
            socket.setSoTimeout(5000);
            OutputStream output = socket.getOutputStream();
            output.write(("GET /capabilities HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n"
                    + "x-kuchie-runtime-token: " + TOKEN + "\r\n\r\n").getBytes(StandardCharsets.US_ASCII));
            output.flush();
            InputStream input = socket.getInputStream();
            String answer = new String(input.readAllBytes(), StandardCharsets.UTF_8);
            if (!answer.startsWith("HTTP/1.1 200") || !answer.contains("mangayomiMihonBridge")) {
                throw new AssertionError("Unexpected answer: " + answer);
            }
        }
    }

    private static void check(String what, boolean holds) {
        if (!holds) {
            throw new AssertionError("Not so: " + what);
        }
    }
}
