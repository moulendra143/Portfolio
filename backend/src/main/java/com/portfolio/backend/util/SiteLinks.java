package com.portfolio.backend.util;

import java.util.regex.Pattern;

/** Turns stored links to this site's own files into relative links, so they work on any host. */
public final class SiteLinks {

    // Hosts this site used before. Some stored links still contain them.
    private static final Pattern OLD_ORIGIN = Pattern.compile(
            "^(https?://)?(localhost|127\\.0\\.0\\.1|13\\.49\\.252\\.198)(:8080|:80)?(?=/)");

    private SiteLinks() {
    }

    public static String toRelative(String link) {
        return link == null ? null : OLD_ORIGIN.matcher(link.trim()).replaceFirst("");
    }
}
