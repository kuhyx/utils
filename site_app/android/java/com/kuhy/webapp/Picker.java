package com.kuhy.webapp;

import android.app.Activity;
import android.content.ClipData;
import android.content.Intent;
import android.net.Uri;
import android.webkit.MimeTypeMap;
import android.webkit.WebChromeClient.FileChooserParams;
import java.util.ArrayList;
import java.util.List;

/** The system file picker for the page's file inputs. */
final class Picker {
    /** FileChooserParams.MODE_OPEN_FOLDER, which the SDK names only since Android 16. */
    private static final int FOLDER = 2;

    private final Activity app;

    Picker(Activity app) {
        this.app = app;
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

    Uri[] chosen(Intent data) {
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
}
