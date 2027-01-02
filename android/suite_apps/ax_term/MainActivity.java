package dev.axiom.term;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.inputmethod.EditorInfo;
import android.widget.Button;
import android.widget.EditText;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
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
    private File cwd;
    private TextView outView, cwdView;
    private EditText cmdIn;
    private ScrollView outScroll;
    private final StringBuilder log = new StringBuilder();
    private final List<String> hist = new ArrayList<>();
    private int histPos = 0;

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
        cwd = getFilesDir();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(10), dp(34), dp(10), dp(10));

        cwdView = new TextView(this);
        cwdView.setTextColor(ACCENT);
        cwdView.setTextSize(12f);
        cwdView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        cwdView.setPadding(dp(4), 0, dp(4), dp(6));
        root.addView(cwdView);

        // Quick command chips
        HorizontalScrollView hscroll = new HorizontalScrollView(this);
        LinearLayout chips = new LinearLayout(this);
        chips.setOrientation(LinearLayout.HORIZONTAL);
        String[] quick = {"ls -la", "pwd", "uname -a", "id", "df -h", "date", "clear"};
        for (String q : quick) {
            Button b = new Button(this);
            b.setText(q); b.setAllCaps(false); b.setTextSize(11.5f); b.setTextColor(ACCENT);
            b.setTypeface(Typeface.MONOSPACE);
            b.setBackground(box(0xff161b22, 0xff30363d, 8));
            b.setPadding(dp(10), dp(2), dp(10), dp(2));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, dp(32));
            lp.rightMargin = dp(6); b.setLayoutParams(lp);
            b.setOnClickListener(v -> execCmd(q));
            chips.addView(b);
        }
        hscroll.addView(chips);
        root.addView(hscroll);

        // Output console
        outScroll = new ScrollView(this);
        outScroll.setBackground(box(0xff010409, 0xff30363d, 10));
        outScroll.setPadding(dp(10), dp(8), dp(10), dp(8));
        LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f);
        slp.topMargin = dp(8); slp.bottomMargin = dp(8);
        outScroll.setLayoutParams(slp);
        outView = new TextView(this);
        outView.setTextColor(0xffc9d1d9);
        outView.setTextSize(12.5f);
        outView.setTypeface(Typeface.MONOSPACE);
        outView.setTextIsSelectable(true);
        outScroll.addView(outView);
        root.addView(outScroll);

        // Input bar
        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        Button up = smallBtn("↑"); up.setOnClickListener(v -> stepHist(-1));
        Button dn = smallBtn("↓"); dn.setOnClickListener(v -> stepHist(1));

        cmdIn = new EditText(this);
        cmdIn.setSingleLine(true);
        cmdIn.setHint("sh command...");
        cmdIn.setTextColor(Color.WHITE); cmdIn.setHintTextColor(0xff8b949e);
        cmdIn.setTypeface(Typeface.MONOSPACE);
        cmdIn.setTextSize(13.5f);
        cmdIn.setImeOptions(EditorInfo.IME_ACTION_GO);
        cmdIn.setBackground(box(0xff161b22, 0xff30363d, 8));
        cmdIn.setPadding(dp(10), dp(6), dp(10), dp(6));
        cmdIn.setLayoutParams(new LinearLayout.LayoutParams(0, dp(42), 1f));
        cmdIn.setOnEditorActionListener((v, act, ev) -> {
            if (act == EditorInfo.IME_ACTION_GO || (ev != null && ev.getKeyCode() == KeyEvent.KEYCODE_ENTER)) {
                String c = cmdIn.getText().toString();
                cmdIn.setText("");
                execCmd(c);
                return true;
            }
            return false;
        });

        Button run = new Button(this);
        run.setText("Run"); run.setAllCaps(false); run.setTextColor(0xff0d1117);
        run.setBackground(box(ACCENT, 0, 8));
        LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(42));
        rlp.leftMargin = dp(4); run.setLayoutParams(rlp);
        run.setOnClickListener(v -> { String c = cmdIn.getText().toString(); cmdIn.setText(""); execCmd(c); });

        bar.addView(up); bar.addView(dn); bar.addView(cmdIn); bar.addView(run);
        root.addView(bar);

        setContentView(root);
        append("Axiom Term " + (nativeReady ? "(ARM64 v" + nativeVersion() + ")" : "") + " — /system/bin/sh\n");
        updateCwd();
    }

    private Button smallBtn(String t) {
        Button b = new Button(this);
        b.setText(t); b.setTextColor(ACCENT);
        b.setBackground(box(0xff161b22, 0xff30363d, 8));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(dp(36), dp(42));
        lp.rightMargin = dp(4); b.setLayoutParams(lp);
        return b;
    }

    private void stepHist(int delta) {
        if (hist.isEmpty()) return;
        histPos = (int) (nativeReady ? nativeHistIdx(histPos, delta, hist.size())
                : Math.max(0, Math.min(hist.size() - 1, histPos + delta)));
        cmdIn.setText(hist.get(histPos));
        cmdIn.setSelection(cmdIn.getText().length());
    }

    private void updateCwd() {
        long lines = nativeReady ? nativeWrapLines(log.length(), 48) : 1;
        cwdView.setText("axiom:" + cwd.getAbsolutePath() + " $  (" + lines + " lines)");
    }

    private void append(String s) {
        log.append(s);
        if (log.length() > 24000) log.delete(0, log.length() - 16000);
        outView.setText(log.toString());
        outScroll.post(() -> outScroll.fullScroll(ScrollView.FOCUS_DOWN));
        updateCwd();
    }

    private void execCmd(String raw) {
        String cmd = raw.trim();
        if (cmd.isEmpty()) return;
        hist.add(cmd); histPos = hist.size() - 1;
        if (cmd.equals("clear")) { log.setLength(0); outView.setText(""); updateCwd(); return; }
        append("$ " + cmd + "\n");
        if (cmd.equals("cd") || cmd.startsWith("cd ")) {
            String target = cmd.length() <= 2 ? getFilesDir().getAbsolutePath() : cmd.substring(3).trim();
            File nf = target.startsWith("/") ? new File(target) : new File(cwd, target);
            try {
                File canon = nf.getCanonicalFile();
                if (canon.isDirectory()) cwd = canon;
                else append("cd: not a directory: " + target + "\n");
            } catch (Exception e) { append("cd: " + e.getMessage() + "\n"); }
            updateCwd();
            return;
        }
        new Thread(() -> {
            try {
                ProcessBuilder pb = new ProcessBuilder("/system/bin/sh", "-c", cmd);
                pb.directory(cwd);
                pb.redirectErrorStream(true);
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
                runOnUiThread(() -> append(res));
            } catch (Exception e) {
                runOnUiThread(() -> append("err: " + e.getMessage() + "\n"));
            }
        }).start();
    }
}
