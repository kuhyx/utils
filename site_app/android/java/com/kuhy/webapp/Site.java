package com.kuhy.webapp;

import android.content.res.AssetManager;
import android.net.Uri;
import android.webkit.WebResourceResponse;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.HashMap;
import java.util.Map;

/** The files in assets/site, answered at the path the live site has them at: /apps/NAME/ and /apps/shared/. */
final class Site {
    /** Google reserves this host for apps' own files, so no real site can ever be behind it. */
    private static final String HOST = "appassets.androidplatform.net";
    private static final String BASE = "/apps/";
    private static final Map<String, String> TYPES = Map.ofEntries(
        Map.entry("html", "text/html"), Map.entry("js", "text/javascript"), Map.entry("mjs", "text/javascript"),
        Map.entry("css", "text/css"), Map.entry("json", "application/json"), Map.entry("wasm", "application/wasm"),
        Map.entry("svg", "image/svg+xml"), Map.entry("png", "image/png"), Map.entry("jpg", "image/jpeg"),
        Map.entry("jpeg", "image/jpeg"), Map.entry("webp", "image/webp"), Map.entry("gif", "image/gif"),
        Map.entry("ico", "image/x-icon"), Map.entry("txt", "text/plain"), Map.entry("wgsl", "text/plain"),
        Map.entry("woff2", "font/woff2"), Map.entry("woff", "font/woff"), Map.entry("ttf", "font/ttf"),
        Map.entry("otf", "font/otf"), Map.entry("mp3", "audio/mpeg"), Map.entry("ogg", "audio/ogg"),
        Map.entry("wav", "audio/wav"), Map.entry("mp4", "video/mp4"), Map.entry("webm", "video/webm"),
        Map.entry("webmanifest", "application/manifest+json"), Map.entry("zip", "application/zip"));

    private final AssetManager assets;
    private final String name;
    private final Map<String, String> headers = new HashMap<>();

    Site(AssetManager assets, String name) {
        this.assets = assets;
        this.name = name;
        headers.put("Cache-Control", "no-cache");
        try (InputStream policy = assets.open("policy.txt")) {
            headers.put("Content-Security-Policy", new String(policy.readAllBytes()).trim());
        } catch (IOException missing) {
            throw new IllegalStateException(missing);
        }
    }

    String home() {
        return "https://" + HOST + BASE + name + "/";
    }

    boolean owns(Uri url) {
        return HOST.equals(url.getHost());
    }

    /** The answer to one request of the page, or null for a scheme the WebView handles itself (blob:, data:). */
    WebResourceResponse answer(Uri url) {
        String scheme = url.getScheme();
        if (!"https".equals(scheme) && !"http".equals(scheme)) {
            return null;
        }
        String path = url.getPath();
        if (!owns(url) || path == null || !path.startsWith(BASE)) {
            return missing();
        }
        path = path.substring(BASE.length()) + (path.endsWith("/") ? "index.html" : "");
        try {
            InputStream file = assets.open("site/" + path, AssetManager.ACCESS_STREAMING);
            String type = TYPES.getOrDefault(path.substring(path.lastIndexOf('.') + 1), "application/octet-stream");
            boolean text = type.startsWith("text/") || type.endsWith("json") || type.endsWith("xml");
            return new WebResourceResponse(type, text ? "utf-8" : null, 200, "OK", headers, file);
        } catch (IOException none) {
            return missing();
        }
    }

    private WebResourceResponse missing() {
        return new WebResourceResponse(
            "text/plain", "utf-8", 404, "Not Found", headers, new ByteArrayInputStream(new byte[0]));
    }
}
