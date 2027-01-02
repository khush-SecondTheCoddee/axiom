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
import android.graphics.drawable.GradientDrawable;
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
    private static final int REQ_MEDIA = 501;
    private static final int REQ_PICK = 502;
    private GridLayout grid;
    private TextView statusTxt;
    private final List<Uri> picked = new ArrayList<>();

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill); d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

    private String mediaPerm() {
        return Build.VERSION.SDK_INT >= 33 ? "android.permission.READ_MEDIA_IMAGES" : Manifest.permission.READ_EXTERNAL_STORAGE;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(12), dp(36), dp(12), dp(14));

        TextView title = new TextView(this);
        title.setText("Axiom Gallery");
        title.setTextColor(0xffe6edf3); title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        root.addView(title);

        statusTxt = new TextView(this);
        statusTxt.setTextColor(0xff3fb950); statusTxt.setTextSize(11.5f); statusTxt.setTypeface(Typeface.MONOSPACE);
        statusTxt.setPadding(0, dp(2), 0, dp(8));
        root.addView(statusTxt);

        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        Button scan = new Button(this);
        scan.setText("Scan Photos"); scan.setAllCaps(false); scan.setTextColor(0xff0d1117);
        scan.setBackground(box(ACCENT, 0, 8));
        scan.setLayoutParams(new LinearLayout.LayoutParams(0, dp(42), 1f));
        scan.setOnClickListener(v -> {
            if (checkSelfPermission(mediaPerm()) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[]{mediaPerm()}, REQ_MEDIA);
            } else render();
        });
        Button pick = new Button(this);
        pick.setText("Pick Image"); pick.setAllCaps(false); pick.setTextColor(ACCENT);
        pick.setBackground(box(0xff161b22, ACCENT, 8));
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(0, dp(42), 1f);
        plp.leftMargin = dp(8); pick.setLayoutParams(plp);
        pick.setOnClickListener(v -> {
            Intent it = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            it.setType("image/*"); it.addCategory(Intent.CATEGORY_OPENABLE);
            try { startActivityForResult(it, REQ_PICK); } catch (Exception ignored) {}
        });
        bar.addView(scan); bar.addView(pick);
        root.addView(bar);

        ScrollView scroll = new ScrollView(this);
        LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f);
        slp.topMargin = dp(10); scroll.setLayoutParams(slp);
        grid = new GridLayout(this);
        scroll.addView(grid);
        root.addView(scroll);

        setContentView(root);
        render();
    }

    @Override
    protected void onActivityResult(int req, int res, Intent data) {
        super.onActivityResult(req, res, data);
        if (req == REQ_PICK && res == RESULT_OK && data != null && data.getData() != null) {
            picked.add(0, data.getData());
            render();
        }
    }

    @Override
    public void onRequestPermissionsResult(int req, String[] perms, int[] res) {
        super.onRequestPermissionsResult(req, perms, res);
        render();
    }

    private Bitmap decodeThumb(Uri uri, int maxDim) {
        try {
            BitmapFactory.Options o = new BitmapFactory.Options();
            o.inJustDecodeBounds = true;
            try (InputStream is = getContentResolver().openInputStream(uri)) { BitmapFactory.decodeStream(is, null, o); }
            int w = Math.max(1, o.outWidth), h = Math.max(1, o.outHeight);
            int tw = (int) (nativeReady ? nativeFitW(w, h, maxDim) : maxDim);
            int sample = 1;
            while (w / sample > maxDim * 2 || h / sample > maxDim * 2) sample *= 2;
            o.inJustDecodeBounds = false; o.inSampleSize = sample;
            try (InputStream is = getContentResolver().openInputStream(uri)) {
                Bitmap b = BitmapFactory.decodeStream(is, null, o);
                if (b == null) return null;
                int fh = (int) (nativeReady ? nativeFitH(b.getWidth(), b.getHeight(), maxDim) : maxDim);
                return Bitmap.createScaledBitmap(b, Math.max(1, tw), Math.max(1, fh), true);
            }
        } catch (Exception e) { return null; }
    }

    private void openViewer(Uri uri) {
        try (InputStream is = getContentResolver().openInputStream(uri)) {
            Bitmap b = BitmapFactory.decodeStream(is);
            if (b == null) return;
            LinearLayout wrap = new LinearLayout(this);
            wrap.setOrientation(LinearLayout.VERTICAL); wrap.setBackgroundColor(Color.BLACK);
            wrap.setPadding(dp(8), dp(8), dp(8), dp(8));
            ImageView iv = new ImageView(this);
            iv.setImageBitmap(b); iv.setAdjustViewBounds(true);
            wrap.addView(iv, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(420)));
            TextView info = new TextView(this);
            info.setText(b.getWidth() + " × " + b.getHeight() + " px");
            info.setTextColor(0xffc9d1d9); info.setGravity(Gravity.CENTER); info.setTypeface(Typeface.MONOSPACE);
            wrap.addView(info);
            new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
                    .setView(wrap)
                    .setPositiveButton("Share", (d, w) -> {
                        Intent s = new Intent(Intent.ACTION_SEND);
                        s.setType("image/*"); s.putExtra(Intent.EXTRA_STREAM, uri);
                        s.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                        startActivity(Intent.createChooser(s, "Share image"));
                    })
                    .setNegativeButton("Close", null).show();
        } catch (Exception ignored) {}
    }

    private void render() {
        int sw = getResources().getDisplayMetrics().widthPixels;
        int cols = (int) (nativeReady ? nativeGridCols(sw) : 3);
        grid.removeAllViews();
        grid.setColumnCount(cols);
        int cell = (sw - dp(36)) / Math.max(1, cols);

        List<Uri> all = new ArrayList<>(picked);
        if (checkSelfPermission(mediaPerm()) == PackageManager.PERMISSION_GRANTED) {
            try (Cursor c = getContentResolver().query(
                    MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                    new String[]{MediaStore.Images.Media._ID},
                    null, null, MediaStore.Images.Media.DATE_MODIFIED + " DESC")) {
                int n = 0;
                while (c != null && c.moveToNext() && n < 36) {
                    long id = c.getLong(0);
                    all.add(ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id));
                    n++;
                }
            } catch (Exception ignored) {}
        }

        statusTxt.setText((nativeReady ? "ARM64 LIVE (v" + nativeVersion() + ")" : "JAVA")
                + " • " + cols + "-col grid • " + all.size() + " images");
        for (Uri u : all) {
            ImageView iv = new ImageView(this);
            iv.setScaleType(ImageView.ScaleType.CENTER_CROP);
            iv.setBackground(box(0xff161b22, 0xff30363d, 6));
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = cell - dp(4); lp.height = cell - dp(4);
            lp.setMargins(dp(2), dp(2), dp(2), dp(2));
            iv.setLayoutParams(lp);
            iv.setOnClickListener(v -> openViewer(u));
            grid.addView(iv);
            new Thread(() -> {
                Bitmap bm = decodeThumb(u, cell);
                if (bm != null) runOnUiThread(() -> iv.setImageBitmap(bm));
            }).start();
        }
    }
}
