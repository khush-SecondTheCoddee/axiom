package dev.axiom.qr;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
import java.nio.charset.StandardCharsets;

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

    private static final int ACCENT = 0xff38bdf8;
    private static final int[][] ECC_L = {
        {0, 0}, {19, 7}, {34, 10}, {55, 15}, {80, 20}, {108, 26}, {136, 18}
    };
    private static final int[] NUM_BLOCKS = {0, 1, 1, 1, 1, 1, 2};
    private static final int[] ALIGN_POS = {0, 0, 18, 22, 26, 30, 34};

    private AxiomUi ui;
    private EditText input;
    private ImageView qrView;
    private TextView metaView;
    private boolean inverted = false;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);

        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(ui.bg);
        scroll.setFillViewport(true);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        ui.applySafeInsets(root, 14, 12, 16);
        scroll.addView(root);

        root.addView(ui.header("Q", "Axiom QR",
                nativeReady ? "ARM64 v" + nativeVersion() + " • Reed-Solomon v1–v6" : "Reed-Solomon v1–v6", nativeReady));

        // Quick templates
        HorizontalScrollView hs = new HorizontalScrollView(this);
        hs.setHorizontalScrollBarEnabled(false);
        LinearLayout tpl = new LinearLayout(this); tpl.setOrientation(LinearLayout.HORIZONTAL);
        String[][] tpls = {
            {"URL", "https://github.com/khush-SecondTheCoddee/axiom"},
            {"Wi-Fi", "WIFI:T:WPA;S:MyNetwork;P:SecretPass;;"},
            {"Email", "mailto:hello@example.com?subject=Hi"},
            {"Phone", "tel:+919999999999"},
            {"SMS", "smsto:+919999999999:Hello!"}
        };
        for (String[] t : tpls) {
            Button b = ui.chipBtn(t[0], false);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            lp.rightMargin = ui.dp(6); b.setLayoutParams(lp);
            b.setOnClickListener(v -> { input.setText(t[1]); generate(); });
            tpl.addView(b);
        }
        hs.addView(tpl);
        root.addView(hs, ui.matchWrap(0, 10));

        LinearLayout inCard = ui.card(12);
        input = new EditText(this);
        input.setText("https://github.com/khush-SecondTheCoddee/axiom");
        input.setHint("Text, URL, Wi-Fi, or vCard (max 134 bytes)");
        input.setTextColor(ui.text); input.setHintTextColor(ui.textDim);
        input.setMinLines(2);
        input.setBackground(ui.round(ui.surface2, ui.border, 10));
        input.setPadding(ui.dp(12), ui.dp(10), ui.dp(12), ui.dp(10));
        inCard.addView(input);

        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setPadding(0, ui.dp(10), 0, 0);
        Button gen = ui.primaryBtn("Generate");
        gen.setLayoutParams(new LinearLayout.LayoutParams(0, ui.dp(40), 1f));
        gen.setOnClickListener(v -> generate());
        Button inv = ui.secondaryBtn("Invert", ui.text);
        LinearLayout.LayoutParams ilp = new LinearLayout.LayoutParams(0, ui.dp(40), 0.9f);
        ilp.leftMargin = ui.dp(6); inv.setLayoutParams(ilp);
        inv.setOnClickListener(v -> { inverted = !inverted; generate(); });
        Button cp = ui.secondaryBtn("Copy", ui.accent);
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(0, ui.dp(40), 0.8f);
        clp.leftMargin = ui.dp(6); cp.setLayoutParams(clp);
        cp.setOnClickListener(v -> {
            ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
            if (cm != null) { cm.setPrimaryClip(ClipData.newPlainText("QR", input.getText())); ui.toast("Copied payload"); }
        });
        row.addView(gen); row.addView(inv); row.addView(cp);
        inCard.addView(row);
        root.addView(inCard, ui.matchWrap(0, 12));

        LinearLayout frame = ui.card(16);
        frame.setGravity(Gravity.CENTER_HORIZONTAL);
        frame.setBackground(ui.round(inverted ? 0xff0b1020 : Color.WHITE, ui.border, 16));
        qrView = new ImageView(this);
        qrView.setScaleType(ImageView.ScaleType.FIT_CENTER);
        int sz = Math.min(ui.dp(300), getResources().getDisplayMetrics().widthPixels - ui.dp(68));
        frame.addView(qrView, new LinearLayout.LayoutParams(sz, sz));
        root.addView(frame, ui.matchWrap(0, 10));

        metaView = new TextView(this);
        metaView.setTextColor(ui.ok); metaView.setTextSize(12f);
        metaView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        metaView.setGravity(Gravity.CENTER);
        root.addView(metaView);

        Button open = ui.secondaryBtn("Open Link / Share Text", ui.accent);
        open.setOnClickListener(v -> {
            String s = input.getText().toString().trim();
            try {
                if (s.startsWith("http://") || s.startsWith("https://") || s.startsWith("mailto:") || s.startsWith("tel:")) {
                    startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(s)));
                } else {
                    Intent sh = new Intent(Intent.ACTION_SEND);
                    sh.setType("text/plain"); sh.putExtra(Intent.EXTRA_TEXT, s);
                    startActivity(Intent.createChooser(sh, "Share QR text"));
                }
            } catch (Exception ignored) { ui.toast("No handler app found"); }
        });
        root.addView(open, ui.matchWrap(10, 0));

        setContentView(scroll);
        generate();
    }

    private void generate() {
        byte[] payload = input.getText().toString().getBytes(StandardCharsets.UTF_8);
        int ver = (int) (nativeReady ? nativeVerForLen(payload.length) : pickVer(payload.length));
        if (ver < 1 || ver > 6) {
            metaView.setTextColor(ui.danger);
            metaView.setText("Payload too long (" + payload.length + " B > 134 B max)");
            return;
        }
        int mods = (int) (nativeReady ? nativeModules(ver) : (17 + 4 * ver));
        int cap = (int) (nativeReady ? nativeCapBytes(ver) : ECC_L[ver][0] - 2);
        metaView.setTextColor(ui.ok);
        metaView.setText("QR v" + ver + " • " + mods + "×" + mods + " modules • " + payload.length + "/" + cap + " B • ECC-L");
        int fg = inverted ? Color.WHITE : Color.BLACK;
        int bgc = inverted ? 0xff0b1020 : Color.WHITE;
        qrView.setImageBitmap(renderQrBitmap(encodeQr(payload, ver, mods), mods, 10, fg, bgc));
    }

    private int pickVer(int len) {
        if (len <= 17) return 1; if (len <= 32) return 2; if (len <= 53) return 3;
        if (len <= 78) return 4; if (len <= 106) return 5; if (len <= 134) return 6;
        return 0;
    }

    private static int gfMul(int x, int y) {
        int z = 0;
        for (int i = 7; i >= 0; i--) { z = (z << 1) ^ ((z >>> 7) * 0x11d); z ^= ((y >>> i) & 1) * x; }
        return z;
    }
    private static int[] rsDivisor(int deg) {
        int[] r = new int[deg]; r[deg - 1] = 1; int root = 1;
        for (int i = 0; i < deg; i++) {
            for (int j = 0; j < deg; j++) { r[j] = gfMul(r[j], root); if (j + 1 < deg) r[j] ^= r[j + 1]; }
            root = gfMul(root, 2);
        }
        return r;
    }
    private static int[] rsRemainder(int[] data, int[] div) {
        int[] rem = new int[div.length];
        for (int b : data) {
            int f = b ^ rem[0]; System.arraycopy(rem, 1, rem, 0, rem.length - 1); rem[rem.length - 1] = 0;
            for (int i = 0; i < div.length; i++) rem[i] ^= gfMul(div[i], f);
        }
        return rem;
    }
    private static boolean[][] encodeQr(byte[] payload, int ver, int n) {
        int totalData = ECC_L[ver][0], ecLen = ECC_L[ver][1], blocks = NUM_BLOCKS[ver];
        int[] bits = new int[totalData * 8]; int bp = 0;
        bp = putBits(bits, bp, 0b0100, 4); bp = putBits(bits, bp, payload.length, 8);
        for (byte b : payload) bp = putBits(bits, bp, b & 0xff, 8);
        bp = putBits(bits, bp, 0, Math.min(4, bits.length - bp));
        while (bp % 8 != 0) bits[bp++] = 0;
        int[] dataCw = new int[totalData];
        for (int i = 0; i < bp / 8; i++) { int v = 0; for (int k = 0; k < 8; k++) v = (v << 1) | bits[i * 8 + k]; dataCw[i] = v; }
        int pad = 0; for (int i = bp / 8; i < totalData; i++) dataCw[i] = (pad++ % 2 == 0) ? 0xEC : 0x11;
        int[] div = rsDivisor(ecLen); int blkData = totalData / blocks;
        int[][] dBlks = new int[blocks][blkData], eBlks = new int[blocks][ecLen];
        for (int b = 0; b < blocks; b++) { System.arraycopy(dataCw, b * blkData, dBlks[b], 0, blkData); eBlks[b] = rsRemainder(dBlks[b], div); }
        int[] stream = new int[totalData + blocks * ecLen]; int sp = 0;
        for (int i = 0; i < blkData; i++) for (int b = 0; b < blocks; b++) stream[sp++] = dBlks[b][i];
        for (int i = 0; i < ecLen; i++) for (int b = 0; b < blocks; b++) stream[sp++] = eBlks[b][i];
        boolean[][] m = new boolean[n][n], isFunc = new boolean[n][n];
        drawFinder(m, isFunc, 0, 0, n); drawFinder(m, isFunc, n - 7, 0, n); drawFinder(m, isFunc, 0, n - 7, n);
        if (ver >= 2) drawAlign(m, isFunc, ALIGN_POS[ver], ALIGN_POS[ver]);
        for (int i = 8; i < n - 8; i++) { setFunc(m, isFunc, i, 6, i % 2 == 0); setFunc(m, isFunc, 6, i, i % 2 == 0); }
        setFunc(m, isFunc, 8, n - 8, true); reserveFormat(isFunc, n);
        int bitIdx = 0, totalBits = stream.length * 8; boolean up = true;
        for (int x = n - 1; x >= 1; x -= 2) {
            if (x == 6) x = 5;
            for (int i = 0; i < n; i++) {
                int y = up ? (n - 1 - i) : i;
                for (int dx = 0; dx < 2; dx++) {
                    int cx = x - dx;
                    if (!isFunc[y][cx]) {
                        boolean dark = bitIdx < totalBits && ((stream[bitIdx >>> 3] >>> (7 - (bitIdx & 7))) & 1) == 1;
                        bitIdx++; m[y][cx] = dark ^ (((y + cx) % 2) == 0);
                    }
                }
            }
            up = !up;
        }
        int fmt = 0x77C4;
        for (int i = 0; i <= 5; i++) setFunc(m, isFunc, 8, i, ((fmt >>> i) & 1) == 1);
        setFunc(m, isFunc, 8, 7, ((fmt >>> 6) & 1) == 1); setFunc(m, isFunc, 8, 8, ((fmt >>> 7) & 1) == 1);
        setFunc(m, isFunc, 7, 8, ((fmt >>> 8) & 1) == 1);
        for (int i = 9; i < 15; i++) setFunc(m, isFunc, 14 - i, 8, ((fmt >>> i) & 1) == 1);
        for (int i = 0; i < 8; i++) setFunc(m, isFunc, n - 1 - i, 8, ((fmt >>> i) & 1) == 1);
        for (int i = 8; i < 15; i++) setFunc(m, isFunc, 8, n - 15 + i, ((fmt >>> i) & 1) == 1);
        return m;
    }
    private static int putBits(int[] a, int p, int v, int l) { for (int i = l - 1; i >= 0; i--) a[p++] = (v >>> i) & 1; return p; }
    private static void setFunc(boolean[][] m, boolean[][] f, int x, int y, boolean d) { m[y][x] = d; f[y][x] = true; }
    private static void drawFinder(boolean[][] m, boolean[][] f, int ox, int oy, int n) {
        for (int dy = -1; dy <= 7; dy++) for (int dx = -1; dx <= 7; dx++) {
            int x = ox + dx, y = oy + dy; if (x < 0 || y < 0 || x >= n || y >= n) continue;
            boolean in = dx >= 0 && dx <= 6 && dy >= 0 && dy <= 6;
            setFunc(m, f, x, y, in && (dx == 0 || dx == 6 || dy == 0 || dy == 6 || (dx >= 2 && dx <= 4 && dy >= 2 && dy <= 4)));
        }
    }
    private static void drawAlign(boolean[][] m, boolean[][] f, int cx, int cy) {
        for (int dy = -2; dy <= 2; dy++) for (int dx = -2; dx <= 2; dx++) setFunc(m, f, cx + dx, cy + dy, Math.max(Math.abs(dx), Math.abs(dy)) != 1);
    }
    private static void reserveFormat(boolean[][] f, int n) {
        for (int i = 0; i <= 8; i++) { f[8][i] = true; f[i][8] = true; }
        for (int i = n - 8; i < n; i++) f[8][i] = true; for (int i = n - 7; i < n; i++) f[i][8] = true;
    }
    private static Bitmap renderQrBitmap(boolean[][] mat, int n, int scale, int fg, int bgc) {
        int quiet = 4, side = (n + 2 * quiet) * scale;
        Bitmap bmp = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888);
        int[] px = new int[side * side]; java.util.Arrays.fill(px, bgc);
        for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
            if (!mat[y][x]) continue;
            for (int sy = 0; sy < scale; sy++) {
                int row = ((y + quiet) * scale + sy) * side + (x + quiet) * scale;
                for (int sx = 0; sx < scale; sx++) px[row + sx] = fg;
            }
        }
        bmp.setPixels(px, 0, side, 0, 0, side, side);
        return bmp;
    }
}
