package dev.axiom.gallery;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.ContentUris;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.MediaStore;
import android.view.Gravity;
import android.widget.Button;
import android.widget.GridLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_gallery_a64");
            System.loadLibrary("ax_gallery_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeFitW(long w, long h, long maxDim);
    private native long nativeFitH(long w, long h, long maxDim);
    private native long nativeGridCols(long screenW);

    private static final int ACCENT = 0xffc084fc;
    private static final int REQ_MEDIA = 501, REQ_PICK = 502;
    private AxiomUi ui;
    private GridLayout grid;
    private TextView statusTxt;
    private int colsOverride = 0; // 0=Auto
    private boolean newestFirst = true;
    private final List<Uri> picked = new ArrayList<>();

    private String mediaPerm() {
        return Build.VERSION.SDK_INT >= 33 ? "android.permission.READ_MEDIA_IMAGES" : Manifest.permission.READ_EXTERNAL_STORAGE;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 12, 12, 12);

        root.addView(ui.header("G", "Axiom Gallery",
                nativeReady ? "ARM64 v" + nativeVersion() + " • Aspect-Fit Grid" : "Aspect-Fit Grid", nativeReady));

        LinearLayout bar = new LinearLayout(this); bar.setOrientation(LinearLayout.HORIZONTAL);
        Button scan = ui.primaryBtn("Scan Photos");
        scan.setLayoutParams(new LinearLayout.LayoutParams(0, ui.dp(40), 1f));
        scan.setOnClickListener(v -> {
            if (checkSelfPermission(mediaPerm()) != PackageManager.PERMISSION_GRANTED)
                requestPermissions(new String[]{mediaPerm()}, REQ_MEDIA);
            else render();
        });
        Button pick = ui.secondaryBtn("Pick", ui.accent);
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(0, ui.dp(40), 0.7f);
        plp.leftMargin = ui.dp(6); pick.setLayoutParams(plp);
        pick.setOnClickListener(v -> {
            Intent it = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            it.setType("image/*"); it.addCategory(Intent.CATEGORY_OPENABLE);
            try { startActivityForResult(it, REQ_PICK); } catch (Exception ignored) {}
        });
        Button colBtn = ui.secondaryBtn("Cols", ui.text);
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(0, ui.dp(40), 0.65f);
        clp.leftMargin = ui.dp(6); colBtn.setLayoutParams(clp);
        colBtn.setOnClickListener(v -> {
            colsOverride = colsOverride == 0 ? 2 : (colsOverride == 2 ? 3 : (colsOverride == 3 ? 4 : 0));
            ui.toast("Columns: " + (colsOverride == 0 ? "Auto" : colsOverride)); render();
        });
        Button sortBtn = ui.secondaryBtn("Sort", ui.textDim);
        LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(0, ui.dp(40), 0.65f);
        slp.leftMargin = ui.dp(6); sortBtn.setLayoutParams(slp);
        sortBtn.setOnClickListener(v -> { newestFirst = !newestFirst; ui.toast(newestFirst ? "Newest first" : "Oldest first"); render(); });
        bar.addView(scan); bar.addView(pick); bar.addView(colBtn); bar.addView(sortBtn);
        root.addView(bar, ui.matchWrap(0, 8));

        statusTxt = new TextView(this); statusTxt.setTextColor(ui.textDim);
        statusTxt.setTextSize(11.5f); statusTxt.setTypeface(Typeface.MONOSPACE);
        root.addView(statusTxt, ui.matchWrap(0, 8));

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        grid = new GridLayout(this); scroll.addView(grid); root.addView(scroll);

        setContentView(root);
        render();
    }

    @Override protected void onActivityResult(int req, int res, Intent data) {
        super.onActivityResult(req, res, data);
        if (req == REQ_PICK && res == RESULT_OK && data != null && data.getData() != null) { picked.add(0, data.getData()); render(); }
    }
    @Override public void onRequestPermissionsResult(int req, String[] p, int[] r) { super.onRequestPermissionsResult(req, p, r); render(); }

    private Bitmap decodeThumb(Uri uri, int maxDim) {
        try {
            BitmapFactory.Options o = new BitmapFactory.Options(); o.inJustDecodeBounds = true;
            try (InputStream is = getContentResolver().openInputStream(uri)) { BitmapFactory.decodeStream(is, null, o); }
            int w = Math.max(1, o.outWidth), h = Math.max(1, o.outHeight);
            int tw = (int) (nativeReady ? nativeFitW(w, h, maxDim) : maxDim);
            int sample = 1; while (w / sample > maxDim * 2 || h / sample > maxDim * 2) sample *= 2;
            o.inJustDecodeBounds = false; o.inSampleSize = sample;
            try (InputStream is = getContentResolver().openInputStream(uri)) {
                Bitmap b = BitmapFactory.decodeStream(is, null, o); if (b == null) return null;
                int fh = (int) (nativeReady ? nativeFitH(b.getWidth(), b.getHeight(), maxDim) : maxDim);
                return Bitmap.createScaledBitmap(b, Math.max(1, tw), Math.max(1, fh), true);
            }
        } catch (Exception e) { return null; }
    }

    private void openViewer(Uri uri) {
        try (InputStream is = getContentResolver().openInputStream(uri)) {
            Bitmap b = BitmapFactory.decodeStream(is); if (b == null) return;
            LinearLayout wrap = new LinearLayout(this); wrap.setOrientation(LinearLayout.VERTICAL);
            wrap.setBackgroundColor(Color.BLACK); wrap.setPadding(ui.dp(8), ui.dp(8), ui.dp(8), ui.dp(8));
            ImageView iv = new ImageView(this); iv.setImageBitmap(b); iv.setAdjustViewBounds(true);
            wrap.addView(iv, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, ui.dp(420)));
            TextView info = new TextView(this);
            info.setText(b.getWidth() + " × " + b.getHeight() + " px • fit " + (nativeReady ? nativeFitW(b.getWidth(), b.getHeight(), 320) + "×" + nativeFitH(b.getWidth(), b.getHeight(), 320) : "auto"));
            info.setTextColor(0xffc9d1d9); info.setGravity(Gravity.CENTER); info.setTypeface(Typeface.MONOSPACE);
            wrap.addView(info);
            new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert).setView(wrap)
                    .setPositiveButton("Share", (d, w) -> {
                        Intent s = new Intent(Intent.ACTION_SEND); s.setType("image/*");
                        s.putExtra(Intent.EXTRA_STREAM, uri); s.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                        startActivity(Intent.createChooser(s, "Share image"));
                    }).setNegativeButton("Close", null).show();
        } catch (Exception ignored) {}
    }

    private void render() {
        int sw = getResources().getDisplayMetrics().widthPixels;
        int cols = colsOverride > 0 ? colsOverride : (int) (nativeReady ? nativeGridCols(sw) : 3);
        grid.removeAllViews(); grid.setColumnCount(cols);
        int cell = (sw - ui.dp(36)) / Math.max(1, cols);
        List<Uri> all = new ArrayList<>(picked);
        if (checkSelfPermission(mediaPerm()) == PackageManager.PERMISSION_GRANTED) {
            try (Cursor c = getContentResolver().query(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                    new String[]{MediaStore.Images.Media._ID}, null, null,
                    MediaStore.Images.Media.DATE_MODIFIED + (newestFirst ? " DESC" : " ASC"))) {
                int n = 0; while (c != null && c.moveToNext() && n < 48) {
                    all.add(ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, c.getLong(0))); n++;
                }
            } catch (Exception ignored) {}
        }
        statusTxt.setText(cols + "-col (" + (colsOverride == 0 ? "auto" : "manual") + ") • "
                + (newestFirst ? "newest" : "oldest") + " • " + all.size() + " images");
        for (Uri u : all) {
            ImageView iv = new ImageView(this);
            iv.setScaleType(ImageView.ScaleType.CENTER_CROP);
            iv.setBackground(ui.round(ui.surface, ui.border, 8));
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = cell - ui.dp(4); lp.height = cell - ui.dp(4); lp.setMargins(ui.dp(2), ui.dp(2), ui.dp(2), ui.dp(2));
            iv.setLayoutParams(lp); iv.setOnClickListener(v -> openViewer(u));
            grid.addView(iv);
            new Thread(() -> { Bitmap bm = decodeThumb(u, cell); if (bm != null) runOnUiThread(() -> iv.setImageBitmap(bm)); }).start();
        }
    }
}
