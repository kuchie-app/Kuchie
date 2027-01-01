package io.kuchie.runtime;

import fi.iki.elonen.NanoHTTPD;
import java.io.IOException;
import java.lang.reflect.Field;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import eu.kanade.tachiyomi.network.NetworkHelper;
import kotlinx.serialization.protobuf.ProtoBuf;
import kotlin.LazyKt;
import mextensionserver.MainKt;
import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import okhttp3.dnsoverhttps.DnsOverHttps;
import mextensionserver.controller.DalvikHandler;
import mextensionserver.controller.ImageProxyHandler;
import mextensionserver.impl.MExtensionServerLoader;
import mextensionserver.impl.MihonImageProxy;
import uy.kohesive.injekt.InjektKt;

public final class ExtensionRuntime extends NanoHTTPD {
    private static final String AUTH_HEADER = "x-kuchie-runtime-token";
    private static ExtensionRuntime active;
    private static boolean dependenciesReady;
    private final byte[] token;

    private ExtensionRuntime(int port, String token) {
        super("127.0.0.1", port);
        this.token = token.getBytes(StandardCharsets.US_ASCII);
        setServerSocketFactory(ExtensionRuntime::patientSocket);
    }

    /**
     * A listening socket that stays quiet once iOS has taken it from the
     * suspended app. Without a timeout the JDK's accept tries such a socket
     * again and again in native code, which keeps a whole core busy from the
     * moment the app is back until the next request opens a new listener. With
     * one it waits in poll instead, which never returns for a dead socket.
     */
    private static ServerSocket patientSocket() throws IOException {
        var socket = new ServerSocket();
        socket.setSoTimeout(Integer.MAX_VALUE);
        return socket;
    }

    public static synchronized int start(int port, String dataDirectory, String token)
            throws IOException {
        if (active != null) {
            if (accepting(active.getListeningPort())) {
                return active.getListeningPort();
            }
            // iOS reclaims a suspended app's listening sockets. Open a new
            // listener; loaded extensions stay in memory.
            active.stop();
            active = null;
        }
        if (token.length() < 32) {
            throw new IllegalArgumentException("Missing runtime token");
        }
        if (!dependenciesReady) {
            MainKt.initApplication(dataDirectory);
            DexJarCache.configure(dataDirectory);
            InjektKt.getInjekt().addSingleton(() -> ProtoBuf.class, ProtoBuf.Default);
            dependenciesReady = true;
        }
        var listener = new ExtensionRuntime(port, token);
        listener.start(SOCKET_READ_TIMEOUT, false);
        MihonImageProxy.INSTANCE.configure(listener.getListeningPort());
        active = listener;
        return listener.getListeningPort();
    }

    private static boolean accepting(int port) {
        try (var probe = new Socket()) {
            probe.connect(new InetSocketAddress("127.0.0.1", port), 1000);
            return true;
        } catch (IOException error) {
            return false;
        }
    }

    public static synchronized void shutdown() {
        if (active != null) {
            active.stop();
            active = null;
            MExtensionServerLoader.INSTANCE.cleanupTempFiles();
        }
    }

    @Override
    public Response serve(IHTTPSession request) {
        String path = request.getUri();
        Method method = request.getMethod();
        if (path.startsWith(ImageProxyHandler.ROUTE_PREFIX) && method == Method.GET) {
            return new ImageProxyHandler().serve(request);
        }
        if (!path.equals("/capabilities") && !path.equals("/dalvik") && !path.equals("/cookies")) {
            return newFixedLengthResponse(Response.Status.NOT_FOUND, MIME_PLAINTEXT, "");
        }
        String supplied = request.getHeaders().get(AUTH_HEADER);
        if (supplied == null ||
                !MessageDigest.isEqual(token, supplied.getBytes(StandardCharsets.US_ASCII))) {
            return newFixedLengthResponse(Response.Status.FORBIDDEN, MIME_PLAINTEXT, "");
        }
        if (path.equals("/capabilities") && method == Method.GET) {
            return newFixedLengthResponse(Response.Status.OK, "application/json",
                    """
                    {"mangayomiMihonBridge":1,"sourceFactory":true,"preferenceCallbacks":true,
                    "imageProxy":true,"sourceUrls":true,"extensionHandles":true,"extensionInfo":true,
                    "clearCookies":true}
                    """);
        }
        if (path.equals("/dalvik") && method == Method.POST) {
            // DalvikHandler loads the extension before it applies the request's
            // user agent, and an extension builds its headers, user agent
            // included, once on load. Applying it first keeps image requests
            // (Danbooru's CDN refuses the desktop Firefox default) on the
            // user agent Kuchie chose.
            applyUserAgent(request.getHeaders().get("user-agent"));
            applyDns(request.getHeaders().get("kuchie-dns"));
            InvocationLanes.enter(request.getHeaders().get(InvocationLanes.HEADER));
            try {
                return new DalvikHandler().serve(request);
            } finally {
                InvocationLanes.leave();
            }
        }
        if (path.equals("/cookies") && method == Method.DELETE) {
            // Extensions share one in-memory cookie jar, which also holds
            // Cloudflare clearance; Settings clears it with the WebView's.
            try {
                NetworkHelper network = InjektKt.getInjekt().getInstance(NetworkHelper.class);
                network.getCookieJar().clear();
                return newFixedLengthResponse(Response.Status.NO_CONTENT, MIME_PLAINTEXT, "");
            } catch (RuntimeException error) {
                return newFixedLengthResponse(Response.Status.INTERNAL_ERROR, MIME_PLAINTEXT, "");
            }
        }
        return newFixedLengthResponse(Response.Status.METHOD_NOT_ALLOWED, MIME_PLAINTEXT, "");
    }

    private static void applyUserAgent(String userAgent) {
        if (userAgent == null || userAgent.isBlank()) {
            return;
        }
        try {
            NetworkHelper network = InjektKt.getInjekt().getInstance(NetworkHelper.class);
            network.setUA(userAgent.trim());
        } catch (RuntimeException error) {
            // DalvikHandler applies it again once the extension is loaded.
        }
    }

    /** DoH resolvers Kuchie offers, with their own addresses for bootstrap. */
    private static final Map<String, List<String>> DOH_BOOTSTRAP = Map.of(
            "https://cloudflare-dns.com/dns-query", List.of("1.1.1.1", "1.0.0.1"),
            "https://dns.google/dns-query", List.of("8.8.8.8", "8.8.4.4"),
            "https://dns-unfiltered.adguard.com/dns-query", List.of("94.140.14.140", "94.140.14.141"),
            "https://dns.quad9.net/dns-query", List.of("9.9.9.9", "149.112.112.112"));
    private static String appliedDns = "off";
    private static OkHttpClient originalClient;
    private static OkHttpClient originalCloudflareClient;

    /**
     * Resolves the extensions' hosts through DNS over HTTPS, as Mihon's
     * Advanced → DNS over HTTPS does: some networks answer blocked sites with
     * a block page. Applied before an extension loads, since it builds its
     * client from NetworkHelper once; extensions loaded earlier keep theirs.
     */
    private static synchronized void applyDns(String url) {
        String wanted = url == null || url.isBlank() ? "off" : url.trim();
        if (wanted.equals(appliedDns)) {
            return;
        }
        if (!wanted.equals("off") && !DOH_BOOTSTRAP.containsKey(wanted)) {
            return;
        }
        try {
            NetworkHelper network = InjektKt.getInjekt().getInstance(NetworkHelper.class);
            if (originalClient == null) {
                originalClient = network.getClient();
                originalCloudflareClient = network.getCloudflareClient();
            }
            OkHttpClient client = originalClient;
            OkHttpClient cloudflare = originalCloudflareClient;
            if (!wanted.equals("off")) {
                List<InetAddress> hosts = new java.util.ArrayList<>();
                for (String address : DOH_BOOTSTRAP.get(wanted)) {
                    hosts.add(InetAddress.getByName(address));
                }
                DnsOverHttps dns = new DnsOverHttps.Builder()
                        .client(new OkHttpClient())
                        .url(HttpUrl.get(wanted))
                        .bootstrapDnsHosts(hosts)
                        .includeIPv6(false)
                        .build();
                client = originalClient.newBuilder().dns(dns).build();
                cloudflare = originalCloudflareClient.newBuilder().dns(dns).build();
            }
            replaceLazy(network, "client$delegate", client);
            replaceLazy(network, "cloudflareClient$delegate", cloudflare);
            appliedDns = wanted;
        } catch (ReflectiveOperationException | IOException | RuntimeException error) {
            // The network's own DNS stays; the source reports its error.
        }
    }

    private static void replaceLazy(NetworkHelper network, String name, OkHttpClient client)
            throws ReflectiveOperationException {
        Field field = NetworkHelper.class.getDeclaredField(name);
        field.setAccessible(true);
        field.set(network, LazyKt.lazyOf(client));
    }

    public static void main(String[] args) throws InterruptedException, IOException {
        String token = System.getenv("KUCHIE_QA_EXTENSION_RUNTIME_TOKEN");
        if (args.length != 2 || token == null) {
            throw new IllegalArgumentException("Set a QA runtime token and supply a port and data directory");
        }
        int port = start(Integer.parseInt(args[0]), args[1], token);
        Runtime.getRuntime().addShutdownHook(new Thread(ExtensionRuntime::shutdown));
        System.out.println("Extension runtime listening on 127.0.0.1:" + port);
        new CountDownLatch(1).await();
    }
}
