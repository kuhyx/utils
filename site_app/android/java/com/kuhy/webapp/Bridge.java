package com.kuhy.webapp;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.net.Uri;
import android.os.Environment;
import android.provider.MediaStore;
import android.util.Base64;
import android.webkit.JavascriptInterface;
import java.io.IOException;
import java.io.OutputStream;
import java.util.HashMap;
import java.util.Map;

/** What bridge.js calls. WebView runs these off the UI thread, one call at a time. */
final class Bridge {
    private record Download(String name, Uri uri, OutputStream out) {}

    private final MainActivity app;
    private final ContentResolver files;
    private final Map<Integer, Download> open = new HashMap<>();
    private int next;

    Bridge(MainActivity app) {
        this.app = app;
        this.files = app.getContentResolver();
    }

    /** Starts a file in Downloads; answers its number, or -1 when that failed (the user was told). */
    @JavascriptInterface
    public int begin(String name, String type) {
        ContentValues row = new ContentValues();
        row.put(MediaStore.Downloads.DISPLAY_NAME, name);
        row.put(MediaStore.Downloads.MIME_TYPE, type.isEmpty() ? "application/octet-stream" : type.split(";")[0]);
        row.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
        row.put(MediaStore.Downloads.IS_PENDING, 1);
        try {
            Uri uri = files.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, row);
            open.put(++next, new Download(name, uri, files.openOutputStream(uri)));
            return next;
        } catch (IOException | RuntimeException error) {
            failed(name, String.valueOf(error.getMessage()));
            return -1;
        }
    }

    @JavascriptInterface
    public void write(int id, String base64) throws IOException {
        open.get(id).out().write(Base64.decode(base64, Base64.DEFAULT));
    }

    @JavascriptInterface
    public void end(int id) throws IOException {
        Download done = open.remove(id);
        done.out().close();
        ContentValues row = new ContentValues();
        row.put(MediaStore.Downloads.IS_PENDING, 0);
        files.update(done.uri(), row, null, null);
        app.runOnUiThread(() -> app.say("Saved to Downloads: " + done.name()));
    }

    @JavascriptInterface
    public void failed(String name, String why) {
        app.runOnUiThread(() -> app.say("Could not save " + name + ": " + why));
    }

    @JavascriptInterface
    public void copy(String text) {
        clipboard().setPrimaryClip(ClipData.newPlainText("", text));
    }

    @JavascriptInterface
    public String paste() {
        ClipData held = clipboard().getPrimaryClip();
        return held == null || held.getItemCount() == 0 ? "" : held.getItemAt(0).coerceToText(app).toString();
    }

    @JavascriptInterface
    public void paint(int colour) {
        app.runOnUiThread(() -> app.paint(0xFF000000 | colour));
    }

    private ClipboardManager clipboard() {
        return app.getSystemService(ClipboardManager.class);
    }
}
