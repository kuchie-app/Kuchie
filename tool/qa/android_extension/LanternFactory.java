package eu.kanade.tachiyomi.extension.en.qalantern;

import eu.kanade.tachiyomi.source.Source;
import eu.kanade.tachiyomi.source.SourceFactory;
import java.util.Arrays;
import java.util.List;

/** Two sources, as an extension for several languages has. */
public class LanternFactory implements SourceFactory {
    @Override
    public List<Source> createSources() {
        return Arrays.asList(new Lantern("en"), new Lantern("id"));
    }
}
