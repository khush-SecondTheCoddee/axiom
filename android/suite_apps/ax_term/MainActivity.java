package dev.axiom.term;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.graphics.Typeface;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.inputmethod.EditorInfo;
import android.widget.Button;
import android.widget.EditText;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
import java.io.BufferedReader;
import java.io.File;
import java.io.InputStreamReader;
import java.util.ArrayList;
import java.util.List;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_term_a64");
            System.loadLibrary("ax_term_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeWrapLines(long len, long cols);
    private native long nativeHistIdx(long idx, long delta, long count);

    private static final int ACCENT = 0xff4ade80;
    private AxiomUi ui;
    private int activeSess = 0;
    private final File[] cwds = new File[2];
    private final StringBuilder[] logs = {new StringBuilder(), new StringBuilder()};
    private final List<String> hist = new ArrayList<>();
    private int histPos = 0;
    private float fontSp = 12.5f;

    private TextView outView, cwdView;
    private EditText cmdIn;
    private ScrollView outScroll;
    private Button s1Btn, s2Btn;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        cwds[0] = getFilesDir(); cwds[1] = getFilesDir();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 10, 8, 10);

        root.addView(ui.header(">", "Axiom Term",
                nativeReady ? "ARM64 v" + nativeVersion() + " • 2× /system/bin/sh" : "2× /system/bin/sh", nativeReady));

        // Session tabs + font size + copy
        LinearLayout topBar = new LinearLayout(this);
        topBar.setOrientation(LinearLayout.HORIZONTAL);
        s1Btn = ui.chipBtn("Shell 1", true); s1Btn.setOnClickListener(v -> switchSess(0));
        s2Btn = ui.chipBtn("Shell 2", false);
        LinearLayout.LayoutParams s2lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        s2lp.leftMargin = ui.dp(6); s2Btn.setLayoutParams(s2lp);
        s2Btn.setOnClickListener(v -> switchSess(1));
        Button zm = ui.chipBtn("A-", false); zm.setLayoutParams(lpLeft(6)); zm.setOnClickListener(v -> { fontSp = Math.max(9.5f, fontSp - 1.5f); outView.setTextSize(fontSp); });
        Button zp = ui.chipBtn("A+", false); zp.setLayoutParams(lpLeft(6)); zp.setOnClickListener(v -> { fontSp = Math.min(20f, fontSp + 1.5f); outView.setTextSize(fontSp); });
        Button cp = ui.chipBtn("Copy", false); cp.setLayoutParams(lpLeft(6));
        cp.setOnClickListener(v -> {
            ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
            if (cm != null) { cm.setPrimaryClip(ClipData.newPlainText("term", logs[activeSess].toString())); ui.toast("Copied console"); }
        });
        topBar.addView(s1Btn); topBar.addView(s2Btn); topBar.addView(zm); topBar.addView(zp); topBar.addView(cp);
        root.addView(topBar, ui.matchWrap(0, 6));

        cwdView = new TextView(this);
        cwdView.setTextColor(ui.accent); cwdView.setTextSize(11.5f); cwdView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        cwdView.setPadding(ui.dp(4), 0, ui.dp(4), ui.dp(4));
        root.addView(cwdView);

        HorizontalScrollView hscroll = new HorizontalScrollView(this);
        hscroll.setHorizontalScrollBarEnabled(false);
        LinearLayout chips = new LinearLayout(this); chips.setOrientation(LinearLayout.HORIZONTAL);
        for (String q : new String[]{"ls -la", "pwd", "uname -a", "id", "df -h", "getprop ro.product.model", "date", "clear"}) {
            Button b = ui.chipBtn(q, false);
            b.setTypeface(Typeface.MONOSPACE); b.setTextSize(11f);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(32));
            lp.rightMargin = ui.dp(6); b.setLayoutParams(lp);
            b.setOnClickListener(v -> execCmd(q));
            chips.addView(b);
        }
        hscroll.addView(chips);
        root.addView(hscroll, ui.matchWrap(0, 8));

        outScroll = new ScrollView(this);
        outScroll.setBackground(ui.round(0xff020617, ui.border, 12));
        outScroll.setPadding(ui.dp(10), ui.dp(8), ui.dp(10), ui.dp(8));
        outScroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        outView = new TextView(this);
        outView.setTextColor(0xffd6e2f5); outView.setTextSize(fontSp);
        outView.setTypeface(Typeface.MONOSPACE); outView.setTextIsSelectable(true);
        outScroll.addView(outView);
        root.addView(outScroll);

        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        Button up = ui.secondaryBtn("↑", ui.accent); up.setLayoutParams(new LinearLayout.LayoutParams(ui.dp(38), ui.dp(42))); up.setOnClickListener(v -> stepHist(-1));
        Button dn = ui.secondaryBtn("↓", ui.accent); dn.setLayoutParams(lpSize(38, 42, 4)); dn.setOnClickListener(v -> stepHist(1));

        cmdIn = new EditText(this);
        cmdIn.setSingleLine(true); cmdIn.setHint("sh command...");
        cmdIn.setTextColor(ui.text); cmdIn.setHintTextColor(ui.textDim);
        cmdIn.setTypeface(Typeface.MONOSPACE); cmdIn.setTextSize(13.5f);
        cmdIn.setImeOptions(EditorInfo.IME_ACTION_GO);
        cmdIn.setBackground(ui.round(ui.surface, ui.border, 10));
        cmdIn.setPadding(ui.dp(10), ui.dp(6), ui.dp(10), ui.dp(6));
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(0, ui.dp(42), 1f);
        clp.leftMargin = ui.dp(4); cmdIn.setLayoutParams(clp);
        cmdIn.setOnEditorActionListener((v, act, ev) -> {
            if (act == EditorInfo.IME_ACTION_GO || (ev != null && ev.getKeyCode() == KeyEvent.KEYCODE_ENTER)) {
                String c = cmdIn.getText().toString(); cmdIn.setText(""); execCmd(c); return true;
            }
            return false;
        });

        Button run = ui.primaryBtn("Run");
        run.setLayoutParams(lpSize(-2, 42, 6));
        run.setOnClickListener(v -> { String c = cmdIn.getText().toString(); cmdIn.setText(""); execCmd(c); });
        bar.addView(up); bar.addView(dn); bar.addView(cmdIn); bar.addView(run);
        root.addView(bar, ui.matchWrap(8, 0));

        setContentView(root);
        logs[0].append("Axiom Term Shell 1 ready.\n");
        logs[1].append("Axiom Term Shell 2 ready.\n");
        outView.setText(logs[0].toString());
        updateCwd();
    }

    private LinearLayout.LayoutParams lpLeft(int dpL) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.leftMargin = ui.dp(dpL); return lp;
    }
    private LinearLayout.LayoutParams lpSize(int w, int h, int dpL) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(w < 0 ? LinearLayout.LayoutParams.WRAP_CONTENT : ui.dp(w), ui.dp(h));
        lp.leftMargin = ui.dp(dpL); return lp;
    }

    private void switchSess(int idx) {
        activeSess = idx;
        s1Btn.setTextColor(idx == 0 ? ui.onAccent : ui.textDim);
        s1Btn.setBackground(ui.ripple(idx == 0 ? ui.accent : ui.surface, idx == 0 ? 0 : ui.border, 99));
        s2Btn.setTextColor(idx == 1 ? ui.onAccent : ui.textDim);
        s2Btn.setBackground(ui.ripple(idx == 1 ? ui.accent : ui.surface, idx == 1 ? 0 : ui.border, 99));
        outView.setText(logs[activeSess].toString());
        updateCwd();
    }

    private void stepHist(int delta) {
        if (hist.isEmpty()) return;
        histPos = (int) (nativeReady ? nativeHistIdx(histPos, delta, hist.size())
                : Math.max(0, Math.min(hist.size() - 1, histPos + delta)));
        cmdIn.setText(hist.get(histPos)); cmdIn.setSelection(cmdIn.getText().length());
    }

    private void updateCwd() {
        long lines = nativeReady ? nativeWrapLines(logs[activeSess].length(), 48) : 1;
        cwdView.setText("sh" + (activeSess + 1) + ":" + cwds[activeSess].getAbsolutePath() + " $  (" + lines + " lines)");
    }

    private void append(int sess, String s) {
        logs[sess].append(s);
        if (logs[sess].length() > 24000) logs[sess].delete(0, logs[sess].length() - 16000);
        if (sess == activeSess) {
            outView.setText(logs[sess].toString());
            outScroll.post(() -> outScroll.fullScroll(ScrollView.FOCUS_DOWN));
            updateCwd();
        }
    }

    private void execCmd(String raw) {
        String cmd = raw.trim();
        if (cmd.isEmpty()) return;
        final int sess = activeSess;
        hist.add(cmd); histPos = hist.size() - 1;
        if (cmd.equals("clear")) { logs[sess].setLength(0); outView.setText(""); updateCwd(); return; }
        append(sess, "$ " + cmd + "\n");
        if (cmd.equals("cd") || cmd.startsWith("cd ")) {
            String target = cmd.length() <= 2 ? getFilesDir().getAbsolutePath() : cmd.substring(3).trim();
            File nf = target.startsWith("/") ? new File(target) : new File(cwds[sess], target);
            try {
                File canon = nf.getCanonicalFile();
                if (canon.isDirectory()) cwds[sess] = canon;
                else append(sess, "cd: not a directory: " + target + "\n");
            } catch (Exception e) { append(sess, "cd: " + e.getMessage() + "\n"); }
            updateCwd(); return;
        }
        new Thread(() -> {
            try {
                ProcessBuilder pb = new ProcessBuilder("/system/bin/sh", "-c", cmd);
                pb.directory(cwds[sess]); pb.redirectErrorStream(true);
                Process p = pb.start();
                StringBuilder out = new StringBuilder();
                try (BufferedReader br = new BufferedReader(new InputStreamReader(p.getInputStream()))) {
                    String line;
                    while ((line = br.readLine()) != null) {
                        out.append(line).append('\n');
                        if (out.length() > 16000) { out.append("...(truncated)\n"); break; }
                    }
                }
                int code = p.waitFor();
                if (code != 0) out.append("[exit ").append(code).append("]\n");
                final String res = out.toString();
                runOnUiThread(() -> append(sess, res));
            } catch (Exception e) {
                runOnUiThread(() -> append(sess, "err: " + e.getMessage() + "\n"));
            }
        }).start();
    }
}
