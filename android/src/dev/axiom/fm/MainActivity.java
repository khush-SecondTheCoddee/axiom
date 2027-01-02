package dev.axiom.fm;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.Settings;
import android.util.DisplayMetrics;
import android.view.Choreographer;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;

/**
 * Axiom FM — Zero-Copy 60/90/120 Hz Native Android Shell.
 *
 * - Reads real device resolution via DisplayMetrics.getRealMetrics() (fallback 480x800).
 * - Requests MANAGE_EXTERNAL_STORAGE on Android 11+ to browse /sdcard, gracefully
 *   falling back to getFilesDir() if denied.
 * - Uses AndroidBitmap_lockPixels() in libaxfm_jni.so so Axiom writes dirty rects
 *   directly into the ARGB_8888 Bitmap backing store (zero pipe copies, zero heap clones).
 * - Drives redraws via Choreographer.FrameCallback locked to display VSync.
 */
public final class MainActivity extends Activity implements Choreographer.FrameCallback {
    private static final int TOUCH_DOWN = 0;
    private static final int TOUCH_MOVE = 1;
    private static final int TOUCH_UP   = 2;
    private static final int TOUCH_BACK = 3;
    private static final int REQ_ALL_FILES = 1001;

    static {
        // Load zero-libc Axiom FM ET_DYN engine first, then JNI bridge
        System.loadLibrary("axfm");
        System.loadLibrary("axfm_jni");
    }

    private native int nativeInit(int width, int height, String rootPath);
    private native int nativeTouch(int type, int x, int y);
    private native int nativeRender(Bitmap bitmap);

    private Bitmap framebuffer;
    private AxiomView contentView;
    private Choreographer choreographer;
    private int screenW = 480;
    private int screenH = 800;
    private boolean running = false;
    private boolean requestedStorage = false;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        // Read real device native pixel resolution (never hardcode 480x800)
        DisplayMetrics dm = new DisplayMetrics();
        getWindowManager().getDefaultDisplay().getRealMetrics(dm);
        screenW = dm.widthPixels > 0 ? dm.widthPixels : 480;
        screenH = dm.heightPixels > 0 ? dm.heightPixels : 800;

        framebuffer = Bitmap.createBitmap(screenW, screenH, Bitmap.Config.ARGB_8888);
        contentView = new AxiomView(this);
        setContentView(contentView);

        String root = resolveRootDir();
        nativeInit(screenW, screenH, root);
        nativeRender(framebuffer);

        choreographer = Choreographer.getInstance();
        maybeRequestAllFilesAccess();
    }

    private String resolveRootDir() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (Environment.isExternalStorageManager()) {
                return Environment.getExternalStorageDirectory().getAbsolutePath();
            }
            return getFilesDir().getAbsolutePath();
        }
        return Environment.getExternalStorageDirectory().getAbsolutePath();
    }

    private void maybeRequestAllFilesAccess() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
                && !Environment.isExternalStorageManager()
                && !requestedStorage) {
            requestedStorage = true;
            try {
                Intent intent = new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION);
                intent.setData(Uri.parse("package:" + getPackageName()));
                startActivityForResult(intent, REQ_ALL_FILES);
            } catch (Exception ignored) {
                // Graceful fallback to getFilesDir() already active
            }
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQ_ALL_FILES) {
            nativeInit(screenW, screenH, resolveRootDir());
            nativeRender(framebuffer);
            contentView.invalidate();
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        running = true;
        choreographer.postFrameCallback(this);
    }

    @Override
    protected void onPause() {
        running = false;
        choreographer.removeFrameCallback(this);
        super.onPause();
    }

    @Override
    public void doFrame(long frameTimeNanos) {
        if (!running) return;
        // Zero-copy dirty render: returns 0 (0 pixels touched) on static frames
        if (nativeRender(framebuffer) > 0) {
            contentView.invalidate();
        }
        choreographer.postFrameCallback(this);
    }

    @Override
    public void onBackPressed() {
        nativeTouch(TOUCH_BACK, 0, 0);
        if (nativeRender(framebuffer) > 0) {
            contentView.invalidate();
        }
    }

    private final class AxiomView extends View {
        AxiomView(Activity ctx) {
            super(ctx);
            setFocusable(true);
            setFocusableInTouchMode(true);
        }

        @Override
        protected void onDraw(Canvas canvas) {
            if (framebuffer != null) {
                canvas.drawBitmap(framebuffer, 0f, 0f, null);
            }
        }

        @Override
        public boolean onTouchEvent(MotionEvent ev) {
            int x = Math.max(0, Math.min(screenW - 1, (int) ev.getX()));
            int y = Math.max(0, Math.min(screenH - 1, (int) ev.getY()));
            int action = ev.getActionMasked();
            int rc = 0;
            if (action == MotionEvent.ACTION_DOWN) {
                rc = nativeTouch(TOUCH_DOWN, x, y);
            } else if (action == MotionEvent.ACTION_MOVE) {
                rc = nativeTouch(TOUCH_MOVE, x, y);
            } else if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
                rc = nativeTouch(TOUCH_UP, x, y);
            }
            if (rc == 1) {
                finish();
                return true;
            }
            return true;
        }
    }
}
