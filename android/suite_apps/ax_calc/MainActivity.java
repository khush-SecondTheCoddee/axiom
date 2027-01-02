package dev.axiom.calc;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.Button;
import android.widget.GridLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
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
    private String expr = "";
    private String lastOp = "";
    private double acc = 0;
    private boolean fresh = true;
    private TextView display, subDisp, histView;
    private final List<String> history = new ArrayList<>();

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

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(12), dp(36), dp(12), dp(14));

        TextView hdr = new TextView(this);
        hdr.setText("Axiom Calc  •  " + (nativeReady ? "ARM64 i64 LIVE (v" + nativeVersion() + ")" : "JAVA"));
        hdr.setTextColor(nativeReady ? 0xff3fb950 : 0xff8b949e);
        hdr.setTextSize(11.5f);
        hdr.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        root.addView(hdr);

        histView = new TextView(this);
        histView.setTextColor(0xff8b949e);
        histView.setTextSize(12f);
        histView.setTypeface(Typeface.MONOSPACE);
        histView.setGravity(Gravity.END);
        histView.setPadding(dp(6), dp(6), dp(6), dp(2));
        root.addView(histView);

        LinearLayout screen = new LinearLayout(this);
        screen.setOrientation(LinearLayout.VERTICAL);
        screen.setBackground(box(0xff161b22, 0xff30363d, 14));
        screen.setPadding(dp(14), dp(12), dp(14), dp(12));
        subDisp = new TextView(this);
        subDisp.setText("");
        subDisp.setTextColor(0xff8b949e);
        subDisp.setTextSize(15f);
        subDisp.setGravity(Gravity.END);
        subDisp.setTypeface(Typeface.MONOSPACE);
        display = new TextView(this);
        display.setText("0");
        display.setTextColor(0xffe6edf3);
        display.setTextSize(38f);
        display.setGravity(Gravity.END);
        display.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        display.setSingleLine(true);
        screen.addView(subDisp);
        screen.addView(display);
        root.addView(screen);

        GridLayout grid = new GridLayout(this);
        grid.setColumnCount(4);
        LinearLayout.LayoutParams glp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f);
        glp.topMargin = dp(10);
        grid.setLayoutParams(glp);

        String[] keys = {
            "x²", "x³", "√",  "|x|",
            "C",  "⌫",  "%",  "÷",
            "7",  "8",  "9",  "×",
            "4",  "5",  "6",  "-",
            "1",  "2",  "3",  "+",
            "±",  "0",  ".",  "="
        };
        int cw = (getResources().getDisplayMetrics().widthPixels - dp(40)) / 4;
        for (String k : keys) {
            Button b = new Button(this);
            b.setText(k);
            b.setAllCaps(false);
            b.setTextSize(20f);
            b.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            int fill = 0xff161b22, stroke = 0xff30363d, tc = 0xffe6edf3;
            if (k.equals("=")) { fill = ACCENT; stroke = 0; tc = 0xff0d1117; }
            else if ("+-×÷%".contains(k)) { fill = 0xff1f2430; tc = ACCENT; }
            else if (k.equals("C")) { tc = 0xfff85149; }
            b.setBackground(box(fill, stroke, 12));
            b.setTextColor(tc);
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = cw - dp(4);
            lp.height = dp(60);
            lp.setMargins(dp(2), dp(3), dp(2), dp(3));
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

    private void press(String k) {
        if ("0123456789".contains(k)) {
            if (fresh) { expr = k; fresh = false; }
            else if (expr.length() < 18) expr = expr.equals("0") ? k : (expr + k);
            display.setText(expr);
        } else if (k.equals(".")) {
            if (fresh) { expr = "0."; fresh = false; }
            else if (!expr.contains(".")) expr += ".";
            display.setText(expr);
        } else if (k.equals("C")) {
            expr = ""; lastOp = ""; acc = 0; fresh = true;
            display.setText("0"); subDisp.setText("");
        } else if (k.equals("⌫")) {
            if (!expr.isEmpty()) expr = expr.substring(0, expr.length() - 1);
            display.setText(expr.isEmpty() ? "0" : expr);
        } else if (k.equals("±")) {
            double v = -currentNum();
            expr = fmt(v); fresh = false; display.setText(expr);
        } else if (k.equals("x²")) {
            double v = currentNum();
            double r = (nativeReady && isInt(v)) ? nativeSq((long) Math.rint(v)) : (v * v);
            pushHist(fmt(v) + "² = " + fmt(r)); expr = fmt(r); fresh = true; display.setText(expr);
        } else if (k.equals("x³")) {
            double v = currentNum();
            double r = (nativeReady && isInt(v)) ? nativeCube((long) Math.rint(v)) : (v * v * v);
            pushHist(fmt(v) + "³ = " + fmt(r)); expr = fmt(r); fresh = true; display.setText(expr);
        } else if (k.equals("|x|")) {
            double v = currentNum();
            double r = (nativeReady && isInt(v)) ? nativeAbs((long) Math.rint(v)) : Math.abs(v);
            pushHist("|" + fmt(v) + "| = " + fmt(r)); expr = fmt(r); fresh = true; display.setText(expr);
        } else if (k.equals("√")) {
            double v = currentNum();
            double r = v < 0 ? Double.NaN : Math.sqrt(v);
            pushHist("√" + fmt(v) + " = " + fmt(r)); expr = fmt(r); fresh = true; display.setText(expr);
        } else if ("+-×÷%".contains(k)) {
            if (!fresh || lastOp.isEmpty()) evalPending(currentNum());
            lastOp = k; fresh = true; expr = "";
            subDisp.setText(fmt(acc) + " " + lastOp);
            display.setText(fmt(acc));
        } else if (k.equals("=")) {
            evalPending(currentNum());
            lastOp = ""; fresh = true; expr = "";
            subDisp.setText("");
            display.setText(fmt(acc));
        }
    }
}
