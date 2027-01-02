package dev.axiom.calc;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.graphics.Typeface;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.Button;
import android.widget.GridLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
import java.util.ArrayList;
import java.util.List;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_calc_a64");
            System.loadLibrary("ax_calc_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeAdd(long a, long b);
    private native long nativeSub(long a, long b);
    private native long nativeMul(long a, long b);
    private native long nativeDiv(long a, long b);
    private native long nativeMod(long a, long b);
    private native long nativeSq(long a);
    private native long nativeCube(long a);
    private native long nativeAbs(long a);

    private static final int ACCENT = 0xffa78bfa;
    private AxiomUi ui;
    private String expr = "";
    private String lastOp = "";
    private double acc = 0, memory = 0;
    private boolean fresh = true;
    private TextView display, subDisp, histView, memPill;
    private final List<String> history = new ArrayList<>();

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 12, 10, 12);

        root.addView(ui.header("=", "Axiom Calc",
                nativeReady ? "ARM64 i64 v" + nativeVersion() + " • Scientific" : "Scientific", nativeReady));

        // History + memory card
        LinearLayout screen = ui.card(14);
        LinearLayout topMeta = new LinearLayout(this);
        topMeta.setOrientation(LinearLayout.HORIZONTAL);
        topMeta.setGravity(Gravity.CENTER_VERTICAL);
        memPill = ui.pill("M: 0", ui.textDim);
        topMeta.addView(memPill);
        Button cpBtn = ui.secondaryBtn("Copy", ui.accent);
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(28));
        clp.leftMargin = ui.dp(8);
        cpBtn.setPadding(ui.dp(10), ui.dp(2), ui.dp(10), ui.dp(2));
        cpBtn.setTextSize(11f);
        cpBtn.setLayoutParams(clp);
        cpBtn.setOnClickListener(v -> {
            ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
            if (cm != null) {
                cm.setPrimaryClip(ClipData.newPlainText("calc", display.getText()));
                ui.toast("Copied " + display.getText());
            }
        });
        topMeta.addView(cpBtn);
        screen.addView(topMeta);

        histView = new TextView(this);
        histView.setTextColor(ui.textDim);
        histView.setTextSize(12f);
        histView.setTypeface(Typeface.MONOSPACE);
        histView.setGravity(Gravity.END);
        histView.setMinLines(2);
        histView.setPadding(0, ui.dp(6), 0, ui.dp(2));
        screen.addView(histView);

        subDisp = new TextView(this);
        subDisp.setTextColor(ui.accent);
        subDisp.setTextSize(14f);
        subDisp.setGravity(Gravity.END);
        subDisp.setTypeface(Typeface.MONOSPACE);
        screen.addView(subDisp);

        display = new TextView(this);
        display.setText("0");
        display.setTextColor(ui.text);
        display.setTextSize(38f);
        display.setGravity(Gravity.END);
        display.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        display.setSingleLine(true);
        screen.addView(display);
        root.addView(screen, ui.matchWrap(0, 10));

        // Memory + scientific strip
        GridLayout grid = new GridLayout(this);
        grid.setColumnCount(4);
        LinearLayout.LayoutParams glp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f);
        grid.setLayoutParams(glp);

        String[] keys = {
            "MC", "MR", "M+", "π",
            "sin","cos","ln", "n!",
            "x²", "x³", "√",  "|x|",
            "C",  "⌫",  "%",  "÷",
            "7",  "8",  "9",  "×",
            "4",  "5",  "6",  "-",
            "1",  "2",  "3",  "+",
            "±",  "0",  ".",  "="
        };
        int cw = (getResources().getDisplayMetrics().widthPixels - ui.dp(32)) / 4;
        for (String k : keys) {
            Button b = new Button(this);
            b.setText(k); b.setAllCaps(false);
            b.setTextSize(k.length() > 2 ? 14f : 18f);
            b.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            b.setStateListAnimator(null);
            int fill = ui.surface, stroke = ui.border, tc = ui.text;
            if (k.equals("=")) { fill = ui.accent; stroke = 0; tc = ui.onAccent; }
            else if ("+-×÷%".contains(k)) { fill = ui.alpha(ui.accent, 34); stroke = ui.alpha(ui.accent, 90); tc = ui.accent; }
            else if (k.equals("C")) { fill = ui.alpha(ui.danger, 28); stroke = ui.alpha(ui.danger, 80); tc = ui.danger; }
            else if (k.startsWith("M") || "sin cos ln n! π x² x³ √ |x|".contains(k)) {
                fill = ui.surface2; tc = ui.textDim; b.setTextSize(14f);
            }
            b.setBackground(ui.ripple(fill, stroke, 12));
            b.setTextColor(tc);
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = cw - ui.dp(4);
            lp.height = ui.dp(50);
            lp.setMargins(ui.dp(2), ui.dp(2), ui.dp(2), ui.dp(2));
            b.setLayoutParams(lp);
            b.setOnClickListener(v -> press(k));
            grid.addView(b);
        }
        root.addView(grid);
        setContentView(root);
    }

    private boolean isInt(double v) {
        return !Double.isNaN(v) && !Double.isInfinite(v) && v == Math.rint(v) && Math.abs(v) < 1e15;
    }

    private String fmt(double v) {
        if (Double.isNaN(v) || Double.isInfinite(v)) return "Error";
        if (isInt(v)) return String.valueOf((long) Math.rint(v));
        String s = String.format(java.util.Locale.US, "%.8f", v);
        while (s.contains(".") && (s.endsWith("0") || s.endsWith("."))) s = s.substring(0, s.length() - 1);
        return s;
    }

    private double currentNum() {
        try { return expr.isEmpty() ? Double.parseDouble(display.getText().toString()) : Double.parseDouble(expr); }
        catch (Exception e) { return 0; }
    }

    private void pushHist(String line) {
        history.add(0, line);
        if (history.size() > 3) history.remove(history.size() - 1);
        StringBuilder sb = new StringBuilder();
        for (int i = history.size() - 1; i >= 0; i--) sb.append(history.get(i)).append('\n');
        histView.setText(sb.toString().trim());
    }

    private void evalPending(double rhs) {
        if (lastOp.isEmpty()) { acc = rhs; return; }
        double out = rhs;
        boolean useNative = nativeReady && isInt(acc) && isInt(rhs);
        long la = (long) Math.rint(acc), lb = (long) Math.rint(rhs);
        switch (lastOp) {
            case "+": out = useNative ? nativeAdd(la, lb) : (acc + rhs); break;
            case "-": out = useNative ? nativeSub(la, lb) : (acc - rhs); break;
            case "×": out = useNative ? nativeMul(la, lb) : (acc * rhs); break;
            case "÷":
                if (rhs == 0) out = Double.NaN;
                else if (useNative && la % lb == 0) out = nativeDiv(la, lb);
                else out = acc / rhs;
                break;
            case "%":
                if (rhs == 0) out = Double.NaN;
                else out = useNative ? nativeMod(la, lb) : (acc % rhs);
                break;
        }
        pushHist(fmt(acc) + " " + lastOp + " " + fmt(rhs) + " = " + fmt(out));
        acc = out;
    }

    private void unary(String label, double v, double r) {
        pushHist(label + "(" + fmt(v) + ") = " + fmt(r));
        expr = fmt(r); fresh = true; display.setText(expr);
    }

    private void press(String k) {
        if ("0123456789".contains(k)) {
            if (fresh) { expr = k; fresh = false; }
            else if (expr.length() < 18) expr = expr.equals("0") ? k : (expr + k);
            display.setText(expr);
        } else if (k.equals(".")) {
            if (fresh) { expr = "0."; fresh = false; }
            else if (!expr.contains(".")) expr += ".";
            display.setText(expr);
        } else if (k.equals("π")) {
            expr = fmt(Math.PI); fresh = false; display.setText(expr);
        } else if (k.equals("MC")) {
            memory = 0; memPill.setText("M: 0"); ui.toast("Memory cleared");
        } else if (k.equals("MR")) {
            expr = fmt(memory); fresh = false; display.setText(expr);
        } else if (k.equals("M+")) {
            memory += currentNum(); memPill.setText("M: " + fmt(memory));
        } else if (k.equals("C")) {
            expr = ""; lastOp = ""; acc = 0; fresh = true; display.setText("0"); subDisp.setText("");
        } else if (k.equals("⌫")) {
            if (!expr.isEmpty()) expr = expr.substring(0, expr.length() - 1);
            display.setText(expr.isEmpty() ? "0" : expr);
        } else if (k.equals("±")) {
            expr = fmt(-currentNum()); fresh = false; display.setText(expr);
        } else if (k.equals("x²")) {
            double v = currentNum();
            unary("sq", v, (nativeReady && isInt(v)) ? nativeSq((long) Math.rint(v)) : v * v);
        } else if (k.equals("x³")) {
            double v = currentNum();
            unary("cb", v, (nativeReady && isInt(v)) ? nativeCube((long) Math.rint(v)) : v * v * v);
        } else if (k.equals("|x|")) {
            double v = currentNum();
            unary("abs", v, (nativeReady && isInt(v)) ? nativeAbs((long) Math.rint(v)) : Math.abs(v));
        } else if (k.equals("√")) {
            double v = currentNum(); unary("√", v, v < 0 ? Double.NaN : Math.sqrt(v));
        } else if (k.equals("sin")) {
            double v = currentNum(); unary("sin", v, Math.sin(Math.toRadians(v)));
        } else if (k.equals("cos")) {
            double v = currentNum(); unary("cos", v, Math.cos(Math.toRadians(v)));
        } else if (k.equals("ln")) {
            double v = currentNum(); unary("ln", v, v <= 0 ? Double.NaN : Math.log(v));
        } else if (k.equals("n!")) {
            double v = currentNum();
            if (!isInt(v) || v < 0 || v > 20) unary("fact", v, Double.NaN);
            else {
                long f = 1; for (long i = 2; i <= (long) v; i++) f = nativeReady ? nativeMul(f, i) : f * i;
                unary("fact", v, f);
            }
        } else if ("+-×÷%".contains(k)) {
            if (!fresh || lastOp.isEmpty()) evalPending(currentNum());
            lastOp = k; fresh = true; expr = "";
            subDisp.setText(fmt(acc) + " " + lastOp); display.setText(fmt(acc));
        } else if (k.equals("=")) {
            evalPending(currentNum());
            lastOp = ""; fresh = true; expr = ""; subDisp.setText(""); display.setText(fmt(acc));
        }
    }
}
