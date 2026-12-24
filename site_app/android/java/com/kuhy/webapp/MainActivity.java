package com.kuhy.webapp;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.Toast;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;

/** One browser app of kuhy's, run from the APK's own files (site_app/android.py puts them there). */
public final class MainActivity extends Activity {
    private static final int PICK = 1;
    private static final String PAGE_COLOUR = "colour";

    private FrameLayout root;
    private WebView web;
    private Site site;
    private Picker picker;
    private ValueCallback<Uri[]> picking;
    private OnBackInvokedCallback back;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        String name;
        try {
            ApplicationInfo info = getPackageManager().getApplicationInfo(getPackageName(), PackageManager.GET_META_DATA);
            name = info.metaData.getString("site");
        } catch (PackageManager.NameNotFoundException gone) {
            throw new IllegalStateException(gone);
        }
        site = new Site(getAssets(), name);
        picker = new Picker(this);
        root = new FrameLayout(this);
        root.setOnApplyWindowInsetsListener((view, given) -> {
            Insets bars = given.getInsets(
                WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return WindowInsets.CONSUMED;
        });
        getWindow().setDecorFitsSystemWindows(false);
        setContentView(root);
        paint(getPreferences(MODE_PRIVATE).getInt(PAGE_COLOUR, field()));
        open();
    }

    /** The icon's field colour. Every app has its own R class, so this shared code asks by name. */
    private int field() {
        return getColor(getResources().getIdentifier("field", "color", getPackageName()));
    }

    private void open() {
        web = new WebView(this);
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowContentAccess(false);
        settings.setMediaPlaybackRequiresUserGesture(false);
        WebView.setWebContentsDebuggingEnabled((getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0);
        web.setBackgroundColor(Color.TRANSPARENT);
        web.addJavascriptInterface(new Bridge(this), "KuhyAndroid");
        web.setWebViewClient(new Pages());
        web.setWebChromeClient(new Dialogs());
        root.addView(web);
        web.loadUrl(site.home());
    }

    /** Colours the strips behind the system bars like the page, and their icons to be readable on it. */
    void paint(int colour) {
        root.setBackgroundColor(colour);
        getPreferences(MODE_PRIVATE).edit().putInt(PAGE_COLOUR, colour).apply();
        int both = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
            | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
        getWindow().getInsetsController().setSystemBarsAppearance(Color.luminance(colour) > 0.4 ? both : 0, both);
    }

    void say(String text) {
        Toast.makeText(this, text, Toast.LENGTH_LONG).show();
    }

    /** Back goes through the page's own history first; at its start the system closes the app as usual. */
    private void followHistory() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return;
        }
        if (web.canGoBack() && back == null) {
            back = () -> web.goBack();
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, back);
        } else if (!web.canGoBack() && back != null) {
            getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(back);
            back = null;
        }
    }

    @Override
    public void onBackPressed() { // Android 11 and 12
        if (web.canGoBack()) {
            web.goBack();
        } else {
            super.onBackPressed();
        }
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        if (request == PICK && picking != null) {
            picking.onReceiveValue(result == RESULT_OK ? picker.chosen(data) : null);
            picking = null;
        }
    }

    @Override
    protected void onDestroy() {
        web.destroy();
        super.onDestroy();
    }

    private final class Pages extends WebViewClient {
        @Override
        public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
            return site.answer(request.getUrl());
        }

        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            if (site.owns(request.getUrl())) {
                return false;
            }
            try {
                startActivity(new Intent(Intent.ACTION_VIEW, request.getUrl()).addCategory(Intent.CATEGORY_BROWSABLE));
            } catch (ActivityNotFoundException none) {
                say("No app opens " + request.getUrl());
            }
            return true;
        }

        @Override
        public void doUpdateVisitedHistory(WebView view, String url, boolean reload) {
            followHistory();
        }

        @Override
        public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
            root.removeView(web); // out of memory, usually: a fresh page beats a dead app
            web.destroy();
            open();
            return true;
        }
    }

    private final class Dialogs extends WebChromeClient {
        @Override
        public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> answer, FileChooserParams wanted) {
            if (picking != null) {
                picking.onReceiveValue(null);
            }
            picking = answer;
            try {
                startActivityForResult(picker.intent(wanted), PICK);
            } catch (ActivityNotFoundException none) {
                picking = null;
                say("No file picker on this phone");
                return false;
            }
            return true;
        }
    }
}
