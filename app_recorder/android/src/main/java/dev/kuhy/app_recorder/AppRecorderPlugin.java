package dev.kuhy.app_recorder;

import android.app.Activity;
import android.graphics.Bitmap;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.view.PixelCopy;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** The two things Dart cannot do itself: name the app's folder, and take a picture of the app's own surface. */
public class AppRecorderPlugin implements FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private static final int WIDE = 540;
    private static final int QUALITY = 45;

    private final Handler main = new Handler(Looper.getMainLooper());
    private ExecutorService work;
    private MethodChannel channel;
    private Activity activity;

    @Override
    public void onAttachedToEngine(FlutterPluginBinding flutter) {
        work = Executors.newSingleThreadExecutor();
        channel = new MethodChannel(flutter.getBinaryMessenger(), "dev.kuhy.app_recorder");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(FlutterPluginBinding flutter) {
        channel.setMethodCallHandler(null);
        work.shutdown();
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "where":
                result.success(where());
                break;
            case "picture":
                picture(result);
                break;
            default:
                result.notImplemented();
        }
    }

    /** Null without a window: a background engine has nothing to record. */
    private Map<String, Object> where() {
        if (activity == null) return null;
        File dir = activity.getExternalFilesDir("recorder");
        if (dir == null) return null;
        int display = Build.VERSION.SDK_INT >= 30 && activity.getDisplay() != null
            ? activity.getDisplay().getDisplayId() : 0;
        return Map.of("dir", dir.getPath(), "app", activity.getPackageName(), "display", display);
    }

    private static SurfaceView surface(View v) {
        if (v instanceof SurfaceView && v.isShown()) return (SurfaceView) v;
        if (!(v instanceof ViewGroup)) return null;
        ViewGroup g = (ViewGroup) v;
        for (int i = 0; i < g.getChildCount(); i++) {
            SurfaceView found = surface(g.getChildAt(i));
            if (found != null) return found;
        }
        return null;
    }

    /** Only what Flutter itself drew, never another app, the keyboard or a notification. Null: no picture now. */
    private void picture(MethodChannel.Result result) {
        View root = activity == null ? null : activity.getWindow().getDecorView();
        SurfaceView from = root == null ? null : surface(root);
        if (Build.VERSION.SDK_INT < 30 || root == null || root.getWidth() == 0
                || from != null && !from.getHolder().getSurface().isValid()) {
            result.success(null);
            return;
        }
        View shown = from == null ? root : from;
        int high = WIDE * shown.getHeight() / shown.getWidth() / 2 * 2;
        Bitmap small = Bitmap.createBitmap(WIDE, high, Bitmap.Config.ARGB_8888);
        PixelCopy.OnPixelCopyFinishedListener done = code -> {
            if (code != PixelCopy.SUCCESS || work.isShutdown()) {
                result.success(null);
                return;
            }
            work.execute(() -> {
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                small.compress(Bitmap.CompressFormat.WEBP_LOSSY, QUALITY, out);
                small.recycle();
                main.post(() -> result.success(out.toByteArray()));
            });
        };
        try {
            if (from != null) {
                PixelCopy.request(from, small, done, main);
            } else {
                PixelCopy.request(activity.getWindow(), small, done, main);
            }
        } catch (IllegalArgumentException gone) { // the surface went away in between
            result.success(null);
        }
    }

    @Override
    public void onAttachedToActivity(ActivityPluginBinding binding) {
        activity = binding.getActivity();
    }

    @Override
    public void onReattachedToActivityForConfigChanges(ActivityPluginBinding binding) {
        activity = binding.getActivity();
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        activity = null;
    }

    @Override
    public void onDetachedFromActivity() {
        activity = null;
    }
}
