package eu.kanade.tachiyomi.extension.en.qalantern;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Paint;
import androidx.preference.ListPreference;
import androidx.preference.PreferenceScreen;
import androidx.preference.SwitchPreferenceCompat;
import app.cash.quickjs.QuickJs;
import eu.kanade.tachiyomi.source.ConfigurableSource;
import eu.kanade.tachiyomi.source.model.Filter;
import eu.kanade.tachiyomi.source.model.FilterList;
import eu.kanade.tachiyomi.source.model.MangasPage;
import eu.kanade.tachiyomi.source.model.Page;
import eu.kanade.tachiyomi.source.model.SChapter;
import eu.kanade.tachiyomi.source.model.SManga;
import eu.kanade.tachiyomi.source.online.HttpSource;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import okhttp3.HttpUrl;
import okhttp3.MediaType;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.Response;
import okhttp3.ResponseBody;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.jsoup.Jsoup;

/**
 * A Mihon source over the feeds of tool/qa/local_source.py. It uses what real extensions use:
 * filters, settings, JavaScript, Jsoup, and a client that changes images on their way in.
 */
public class Lantern extends HttpSource implements ConfigurableSource {
    private static final String BASE = "http://127.0.0.1:14568";
    private final String lang;
    private final OkHttpClient client;

    public Lantern(String lang) {
        this.lang = lang;
        client = getNetwork().getClient().newBuilder().addInterceptor(chain -> {
            Request request = chain.request();
            Response response = chain.proceed(request);
            return "stamp".equals(request.url().fragment()) ? stamp(response) : response;
        }).build();
    }

    @Override public String getName() { return "QA Lantern"; }
    @Override public String getLang() { return lang; }
    @Override public String getBaseUrl() { return BASE; }
    @Override public boolean getSupportsLatest() { return true; }
    @Override public OkHttpClient getClient() { return client; }

    /** Marks a page's corner, as proof that it went through the extension's client. */
    private static Response stamp(Response response) throws IOException {
        Bitmap page;
        try (ResponseBody body = response.body()) {
            page = BitmapFactory.decodeStream(body.byteStream()).copy(Bitmap.Config.ARGB_8888, true);
        }
        Paint paint = new Paint();
        paint.setColor(0xFFE0453A);
        new Canvas(page).drawRect(0, 0, page.getWidth() / 5f, page.getWidth() / 5f, paint);
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        page.compress(Bitmap.CompressFormat.PNG, 100, out);
        return response.newBuilder().body(ResponseBody.create(MediaType.get("image/png"), out.toByteArray())).build();
    }

    private Request get(String path) {
        return new Request.Builder().url(HttpUrl.get(BASE).resolve(path)).headers(getHeaders()).build();
    }

    private static JSONObject json(Response response) {
        try (ResponseBody body = response.body()) {
            return new JSONObject(body.string());
        } catch (IOException | JSONException error) {
            throw new RuntimeException(error);
        }
    }

    private MangasPage catalog(Response response) {
        String wanted = response.request().url().queryParameter("q");
        boolean reversed = "1".equals(response.request().url().queryParameter("reversed"));
        List<SManga> found = new ArrayList<>();
        JSONArray all = json(response).optJSONArray("manga");
        for (int i = 0; i < all.length(); i++) {
            JSONObject item = all.optJSONObject(i);
            String title = item.optString("title");
            if (wanted != null && !title.toLowerCase(Locale.ROOT).contains(wanted.toLowerCase(Locale.ROOT))) continue;
            SManga manga = SManga.Companion.create();
            manga.setUrl(item.optString("chapters"));
            manga.setTitle(title);
            manga.setThumbnail_url(BASE + item.optString("cover"));
            found.add(reversed ? 0 : found.size(), manga);
        }
        return new MangasPage(found, false);
    }

    @Override protected Request popularMangaRequest(int page) { return get("/catalog.json"); }
    @Override protected MangasPage popularMangaParse(Response response) { return catalog(response); }
    @Override protected Request latestUpdatesRequest(int page) { return get("/catalog.json?reversed=1"); }
    @Override protected MangasPage latestUpdatesParse(Response response) { return catalog(response); }

    @Override
    protected Request searchMangaRequest(int page, String query, FilterList filters) {
        boolean reversed = false;
        for (Filter<?> filter : filters) {
            if (filter instanceof Reversed) reversed = ((Reversed) filter).getState();
        }
        HttpUrl url = HttpUrl.get(BASE + "/catalog.json").newBuilder()
            .addQueryParameter("q", query).addQueryParameter("reversed", reversed ? "1" : "0").build();
        return new Request.Builder().url(url).headers(getHeaders()).build();
    }

    @Override protected MangasPage searchMangaParse(Response response) { return catalog(response); }

    @Override
    public FilterList getFilterList() {
        return new FilterList(new Filter.Header("Filters for QA"), new Reversed(), new Genre());
    }

    static class Reversed extends Filter.CheckBox {
        Reversed() { super("Newest first", false); }
    }

    static class Genre extends Filter.Select<String> {
        Genre() { super("Genre", new String[] {"All", "Mystery", "Sea"}, 0); }
    }

    @Override
    protected SManga mangaDetailsParse(Response response) {
        response.close();
        String sum;
        try (QuickJs js = QuickJs.create()) {
            sum = String.valueOf(js.evaluate("[1,2,3].map(x => x * 2).join('+')"));
        }
        SManga manga = SManga.Companion.create();
        manga.setAuthor(Jsoup.parse("<p>Kuchie <b>QA</b></p>").text());
        manga.setGenre("Mystery, Sea");
        manga.setStatus(SManga.ONGOING);
        manga.setDescription("Made for testing. JavaScript says " + sum + ". Setting: "
            + getSourcePreferences().getString("quality", "high") + ".");
        return manga;
    }

    @Override
    protected List<SChapter> chapterListParse(Response response) {
        HttpUrl base = response.request().url();
        List<SChapter> chapters = new ArrayList<>();
        JSONArray all = json(response).optJSONArray("chapters");
        for (int i = 0; i < all.length(); i++) {
            JSONObject item = all.optJSONObject(i);
            SChapter chapter = SChapter.Companion.create();
            chapter.setUrl(base.resolve(item.optString("pages")).encodedPath());
            chapter.setName(item.optString("title"));
            chapter.setChapter_number(i + 1);
            chapter.setDate_upload(1_760_000_000_000L + i * 86_400_000L);
            chapters.add(0, chapter);
        }
        return chapters;
    }

    @Override
    protected List<Page> pageListParse(Response response) {
        HttpUrl base = response.request().url();
        boolean stamped = getSourcePreferences().getBoolean("stamp", true);
        List<Page> pages = new ArrayList<>();
        JSONArray all = json(response).optJSONArray("pages");
        for (int i = 0; i < all.length(); i++) {
            pages.add(new Page(i, "", base.resolve(all.optString(i)) + (stamped ? "#stamp" : ""), (String) null));
        }
        return pages;
    }

    @Override protected String imageUrlParse(Response response) { throw new UnsupportedOperationException(); }

    @Override
    public void setupPreferenceScreen(PreferenceScreen screen) {
        SwitchPreferenceCompat stamp = new SwitchPreferenceCompat(screen.getContext());
        stamp.setKey("stamp");
        stamp.setTitle("Mark pages");
        stamp.setSummary("Draws a red corner on every page");
        stamp.setDefaultValue(true);
        screen.addPreference(stamp);
        ListPreference quality = new ListPreference(screen.getContext());
        quality.setKey("quality");
        quality.setTitle("Quality");
        quality.setEntries(new String[] {"High", "Low"});
        quality.setEntryValues(new String[] {"high", "low"});
        quality.setDefaultValue("high");
        quality.setSummary("%s");
        screen.addPreference(quality);
    }
}
