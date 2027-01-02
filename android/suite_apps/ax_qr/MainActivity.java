package dev.axiom.qr;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.nio.charset.StandardCharsets;

/**
 * Axiom QR — Zero-dependency QR Code Generator (Versions 1..6, Byte mode, ECC-L)
 * backed by libax_qr_a64.so for version, matrix size, and capacity calculations.
 * Includes full GF(256) Reed-Solomon ECC encoding, format info BCH, and mask 0.
 */
public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_qr_a64");
            System.loadLibrary("ax_qr_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeVerForLen(long len);
    private native long nativeModules(long ver);
    private native long nativeCapBytes(long ver);

    private static final int ACCENT = 0xff94a3b8;
    // ECC-L table for versions 1..6: {totalDataCodewords, ecCodewordsPerBlock}
    private static final int[][] ECC_L = {
        {0, 0}, {19, 7}, {34, 10}, {55, 15}, {80, 20}, {108, 26}, {136, 18} // v6 uses 2 blocks
    };
    private static final int[] NUM_BLOCKS = {0, 1, 1, 1, 1, 1, 2};
    private static final int[] ALIGN_POS = {0, 0, 18, 22, 26, 30, 34};

    private EditText input;
    private ImageView qrView;
    private TextView metaView;

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill); d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(0xff0d1117);
        scroll.setFillViewport(true);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(16), dp(36), dp(16), dp(20));
        scroll.addView(root);

        TextView title = new TextView(this);
        title.setText("Axiom QR");
        title.setTextColor(0xffe6edf3); title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        root.addView(title);

        metaView = new TextView(this);
        metaView.setTextColor(0xff3fb950); metaView.setTextSize(11.5f); metaView.setTypeface(Typeface.MONOSPACE);
        metaView.setPadding(0, dp(2), 0, dp(12));
        root.addView(metaView);

        input = new EditText(this);
        input.setText("https://github.com/khush-SecondTheCoddee/axiom");
        input.setHint("Enter URL or text (up to 134 bytes)");
        input.setTextColor(Color.WHITE); input.setHintTextColor(0xff8b949e);
        input.setBackground(box(0xff161b22, 0xff30363d, 10));
        input.setPadding(dp(12), dp(10), dp(12), dp(10));
        root.addView(input);

        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setPadding(0, dp(10), 0, dp(14));

        Button gen = btn("Generate QR", 0xff58a6ff, 0xff0d1117);
        gen.setOnClickListener(v -> generate());
        Button cp = btn("Copy", 0xff21262d, 0xffe6edf3);
        cp.setOnClickListener(v -> {
            ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
            if (cm != null) cm.setPrimaryClip(ClipData.newPlainText("QR", input.getText().toString()));
        });
        Button open = btn("Open URL", 0xff21262d, 0xff3fb950);
        open.setOnClickListener(v -> {
            String s = input.getText().toString().trim();
            if (s.startsWith("http://") || s.startsWith("https://")) {
                try { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(s))); } catch (Exception ignored) {}
            }
        });
        row.addView(gen); row.addView(cp); row.addView(open);
        root.addView(row);

        LinearLayout frame = new LinearLayout(this);
        frame.setGravity(Gravity.CENTER);
        frame.setBackground(box(Color.WHITE, ACCENT, 14));
        frame.setPadding(dp(16), dp(16), dp(16), dp(16));
        qrView = new ImageView(this);
        qrView.setScaleType(ImageView.ScaleType.FIT_CENTER);
        int sz = Math.min(dp(300), getResources().getDisplayMetrics().widthPixels - dp(64));
        frame.addView(qrView, new LinearLayout.LayoutParams(sz, sz));
        root.addView(frame);

        setContentView(scroll);
        generate();
    }

    private Button btn(String txt, int fill, int tc) {
        Button b = new Button(this);
        b.setText(txt); b.setAllCaps(false); b.setTextColor(tc);
        b.setBackground(box(fill, 0xff30363d, 9));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(42), 1f);
        lp.setMargins(dp(3), 0, dp(3), 0); b.setLayoutParams(lp);
        return b;
    }

    private void generate() {
        byte[] payload = input.getText().toString().getBytes(StandardCharsets.UTF_8);
        int ver = (int) (nativeReady ? nativeVerForLen(payload.length) : pickVer(payload.length));
        if (ver < 1 || ver > 6) {
            metaView.setTextColor(0xfff85149);
            metaView.setText("Payload too long (" + payload.length + " B > 134 B max for v6 ECC-L)");
            return;
        }
        int mods = (int) (nativeReady ? nativeModules(ver) : (17 + 4 * ver));
        int cap = (int) (nativeReady ? nativeCapBytes(ver) : ECC_L[ver][0] - 2);
        metaView.setTextColor(0xff3fb950);
        metaView.setText((nativeReady ? "ARM64 LIVE (v" + nativeVersion() + ")" : "JAVA")
                + " • QR v" + ver + " • " + mods + "×" + mods + " • " + payload.length + "/" + cap + " B");
        qrView.setImageBitmap(renderQrBitmap(encodeQr(payload, ver, mods), mods, 10));
    }

    private int pickVer(int len) {
        if (len <= 17) return 1; if (len <= 32) return 2; if (len <= 53) return 3;
        if (len <= 78) return 4; if (len <= 106) return 5; if (len <= 134) return 6;
        return 0;
    }

    // ---- Pure GF(256) Reed-Solomon QR Encoder (Versions 1..6, Byte Mode, ECC-L) ----
    private static int gfMul(int x, int y) {
        int z = 0;
        for (int i = 7; i >= 0; i--) {
            z = (z << 1) ^ ((z >>> 7) * 0x11d);
            z ^= ((y >>> i) & 1) * x;
        }
        return z;
    }

    private static int[] rsDivisor(int deg) {
        int[] r = new int[deg];
        r[deg - 1] = 1;
        int root = 1;
        for (int i = 0; i < deg; i++) {
            for (int j = 0; j < deg; j++) {
                r[j] = gfMul(r[j], root);
                if (j + 1 < deg) r[j] ^= r[j + 1];
            }
            root = gfMul(root, 2);
        }
        return r;
    }

    private static int[] rsRemainder(int[] data, int[] div) {
        int[] rem = new int[div.length];
        for (int b : data) {
            int f = b ^ rem[0];
            System.arraycopy(rem, 1, rem, 0, rem.length - 1);
            rem[rem.length - 1] = 0;
            for (int i = 0; i < div.length; i++) rem[i] ^= gfMul(div[i], f);
        }
        return rem;
    }

    private static boolean[][] encodeQr(byte[] payload, int ver, int n) {
        int totalData = ECC_L[ver][0], ecLen = ECC_L[ver][1], blocks = NUM_BLOCKS[ver];
        int[] bits = new int[totalData * 8];
        int bp = 0;
        // Mode 0100 (byte)
        bp = putBits(bits, bp, 0b0100, 4);
        bp = putBits(bits, bp, payload.length, 8);
        for (byte b : payload) bp = putBits(bits, bp, b & 0xff, 8);
        bp = putBits(bits, bp, 0, Math.min(4, bits.length - bp));
        while (bp % 8 != 0) bits[bp++] = 0;
        int[] dataCw = new int[totalData];
        for (int i = 0; i < bp / 8; i++) {
            int v = 0; for (int k = 0; k < 8; k++) v = (v << 1) | bits[i * 8 + k];
            dataCw[i] = v;
        }
        int pad = 0;
        for (int i = bp / 8; i < totalData; i++) dataCw[i] = (pad++ % 2 == 0) ? 0xEC : 0x11;

        int[] div = rsDivisor(ecLen);
        int blkData = totalData / blocks;
        int[][] dBlks = new int[blocks][blkData];
        int[][] eBlks = new int[blocks][ecLen];
        for (int b = 0; b < blocks; b++) {
            System.arraycopy(dataCw, b * blkData, dBlks[b], 0, blkData);
            eBlks[b] = rsRemainder(dBlks[b], div);
        }
        int[] stream = new int[totalData + blocks * ecLen];
        int sp = 0;
        for (int i = 0; i < blkData; i++) for (int b = 0; b < blocks; b++) stream[sp++] = dBlks[b][i];
        for (int i = 0; i < ecLen; i++) for (int b = 0; b < blocks; b++) stream[sp++] = eBlks[b][i];

        boolean[][] m = new boolean[n][n];
        boolean[][] isFunc = new boolean[n][n];
        drawFinder(m, isFunc, 0, 0, n);
        drawFinder(m, isFunc, n - 7, 0, n);
        drawFinder(m, isFunc, 0, n - 7, n);
        if (ver >= 2) drawAlign(m, isFunc, ALIGN_POS[ver], ALIGN_POS[ver]);
        for (int i = 8; i < n - 8; i++) {
            setFunc(m, isFunc, i, 6, i % 2 == 0);
            setFunc(m, isFunc, 6, i, i % 2 == 0);
        }
        setFunc(m, isFunc, 8, n - 8, true); // dark module
        reserveFormat(isFunc, n);

        // Zig-zag place codewords
        int bitIdx = 0, totalBits = stream.length * 8;
        boolean up = true;
        for (int x = n - 1; x >= 1; x -= 2) {
            if (x == 6) x = 5;
            for (int i = 0; i < n; i++) {
                int y = up ? (n - 1 - i) : i;
                for (int dx = 0; dx < 2; dx++) {
                    int cx = x - dx;
                    if (!isFunc[y][cx]) {
                        boolean dark = false;
                        if (bitIdx < totalBits) dark = ((stream[bitIdx >>> 3] >>> (7 - (bitIdx & 7))) & 1) == 1;
                        bitIdx++;
                        // Mask 0: (y + cx) % 2 == 0
                        m[y][cx] = dark ^ (((y + cx) % 2) == 0);
                    }
                }
            }
            up = !up;
        }
        // Format info for ECC-L (01) + Mask 0 (000) -> BCH + XOR mask = 0x77C4
        int fmt = 0x77C4;
        for (int i = 0; i <= 5; i++) setFunc(m, isFunc, 8, i, ((fmt >>> i) & 1) == 1);
        setFunc(m, isFunc, 8, 7, ((fmt >>> 6) & 1) == 1);
        setFunc(m, isFunc, 8, 8, ((fmt >>> 7) & 1) == 1);
        setFunc(m, isFunc, 7, 8, ((fmt >>> 8) & 1) == 1);
        for (int i = 9; i < 15; i++) setFunc(m, isFunc, 14 - i, 8, ((fmt >>> i) & 1) == 1);
        for (int i = 0; i < 8; i++) setFunc(m, isFunc, n - 1 - i, 8, ((fmt >>> i) & 1) == 1);
        for (int i = 8; i < 15; i++) setFunc(m, isFunc, 8, n - 15 + i, ((fmt >>> i) & 1) == 1);
        return m;
    }

    private static int putBits(int[] arr, int pos, int val, int len) {
        for (int i = len - 1; i >= 0; i--) arr[pos++] = (val >>> i) & 1;
        return pos;
    }
    private static void setFunc(boolean[][] m, boolean[][] f, int x, int y, boolean d) {
        m[y][x] = d; f[y][x] = true;
    }
    private static void drawFinder(boolean[][] m, boolean[][] f, int ox, int oy, int n) {
        for (int dy = -1; dy <= 7; dy++) for (int dx = -1; dx <= 7; dx++) {
            int x = ox + dx, y = oy + dy;
            if (x < 0 || y < 0 || x >= n || y >= n) continue;
            boolean in = dx >= 0 && dx <= 6 && dy >= 0 && dy <= 6;
            boolean d = in && (dx == 0 || dx == 6 || dy == 0 || dy == 6 || (dx >= 2 && dx <= 4 && dy >= 2 && dy <= 4));
            setFunc(m, f, x, y, d);
        }
    }
    private static void drawAlign(boolean[][] m, boolean[][] f, int cx, int cy) {
        for (int dy = -2; dy <= 2; dy++) for (int dx = -2; dx <= 2; dx++) {
            boolean d = Math.max(Math.abs(dx), Math.abs(dy)) != 1;
            setFunc(m, f, cx + dx, cy + dy, d);
        }
    }
    private static void reserveFormat(boolean[][] f, int n) {
        for (int i = 0; i <= 8; i++) { f[8][i] = true; f[i][8] = true; }
        for (int i = n - 8; i < n; i++) f[8][i] = true;
        for (int i = n - 7; i < n; i++) f[i][8] = true;
    }

    private static Bitmap renderQrBitmap(boolean[][] mat, int n, int scale) {
        int quiet = 4, side = (n + 2 * quiet) * scale;
        Bitmap bmp = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888);
        int[] px = new int[side * side];
        java.util.Arrays.fill(px, Color.WHITE);
        for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
            if (!mat[y][x]) continue;
            for (int sy = 0; sy < scale; sy++) {
                int row = ((y + quiet) * scale + sy) * side + (x + quiet) * scale;
                for (int sx = 0; sx < scale; sx++) px[row + sx] = Color.BLACK;
            }
        }
        bmp.setPixels(px, 0, side, 0, 0, side, side);
        return bmp;
    }
}
