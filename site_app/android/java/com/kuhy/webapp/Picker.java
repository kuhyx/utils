package com.kuhy.webapp;

import android.app.Activity;
import android.content.ClipData;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.provider.OpenableColumns;
import android.webkit.MimeTypeMap;
import android.webkit.WebChromeClient.FileChooserParams;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;

/**
 * The system file picker for the page's file inputs. The page gets copies of the chosen files: a WebView
 * gives a file of another app no date, and one that the page keeps in IndexedDB has 0 bytes after a restart.
 */
final class Picker {
    /** FileChooserParams.MODE_OPEN_FOLDER, which the SDK names only since Android 16. */
    private static final int FOLDER = 2;

    private final Activity app;
    private final File copies;
    private int copied;

    /** The page that used the copies of the last run is gone, so they go too. */
    Picker(Activity app) {
        this.app = app;
        copies = new File(app.getCacheDir(), "picked");
        delete(copies);
    }

    private static void delete(File old) {
        File[] inside = old.listFiles();
        for (File one : inside == null ? new File[0] : inside) {
            delete(one);
        }
        old.delete();
    }

    Intent intent(FileChooserParams wanted) {
        if (wanted.getMode() == FOLDER) {
            return new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
        }
        Intent pick = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*");
        pick.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, wanted.getMode() == FileChooserParams.MODE_OPEN_MULTIPLE);
        String[] types = types(wanted.getAcceptTypes());
        return types.length == 0 ? pick : pick.putExtra(Intent.EXTRA_MIME_TYPES, types);
    }

    /** The accept attribute as MIME types; none when one entry has no type Android knows, so nothing is greyed out. */
    private static String[] types(String[] accept) {
        List<String> types = new ArrayList<>();
        for (String entry : accept) {
            String text = entry.trim().toLowerCase();
            String type = text.startsWith(".")
                ? MimeTypeMap.getSingleton().getMimeTypeFromExtension(text.substring(1)) : text;
            if (type == null || type.isEmpty()) {
                return new String[0];
            }
            types.add(type);
        }
        return types.toArray(new String[0]);
    }

    /** Gives the page the chosen files, or null for none; copying a hundred photos must not freeze the screen. */
    void take(Intent data, Consumer<Uri[]> page) {
        Uri[] all = chosen(data);
        new Thread(() -> {
            for (int at = 0; all != null && at < all.length; at++) {
                all[at] = copy(all[at]);
            }
            app.runOnUiThread(() -> page.accept(all));
        }).start();
    }

    private static Uri[] chosen(Intent data) {
        ClipData many = data == null ? null : data.getClipData();
        if (many == null) {
            return data == null || data.getData() == null ? null : new Uri[] {data.getData()};
        }
        Uri[] all = new Uri[many.getItemCount()];
        for (int at = 0; at < all.length; at++) {
            all[at] = many.getItemAt(at).getUri();
        }
        return all;
    }

    /** The file under its own name and date; what cannot be copied (a folder, a full disk) goes to the page as it is. */
    private Uri copy(Uri from) {
        if (DocumentsContract.isTreeUri(from)) {
            return from;
        }
        String name = "file";
        long changed = 0;
        try (Cursor row = app.getContentResolver().query(from, null, null, null, null)) {
            if (row != null && row.moveToFirst()) {
                int named = row.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                int dated = row.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED);
                name = named < 0 || row.isNull(named) ? name : new File(row.getString(named)).getName();
                changed = dated < 0 ? 0 : row.getLong(dated);
            }
        }
        File to = new File(new File(copies, String.valueOf(copied++)), name);
        to.getParentFile().mkdirs();
        try (InputStream in = app.getContentResolver().openInputStream(from)) {
            if (in == null) {
                throw new FileNotFoundException(from.toString());
            }
            Files.copy(in, to.toPath());
        } catch (IOException | SecurityException refused) {
            to.delete();
            return from;
        }
        if (changed > 0) {
            to.setLastModified(changed);
        }
        return Uri.fromFile(to);
    }
}
