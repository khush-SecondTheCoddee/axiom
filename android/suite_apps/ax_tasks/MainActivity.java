package dev.axiom.tasks;

import android.app.Activity;
import android.content.SharedPreferences;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
import org.json.JSONArray;
import org.json.JSONObject;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_tasks_a64");
            System.loadLibrary("ax_tasks_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativePct(long done, long total);
    private native long nativeWeight(long prio, long overdue);

    private static final int ACCENT = 0xff34d399;
    private AxiomUi ui;
    private SharedPreferences prefs;
    private JSONArray tasks = new JSONArray();
    private LinearLayout listBox, fRow;
    private TextView statsTxt;
    private ProgressBar bar;
    private EditText input;
    private int filter = 0, prioSel = 2;

    private void load() { try { tasks = new JSONArray(prefs.getString("tasks", "[]")); } catch (Exception ignored) { tasks = new JSONArray(); } }
    private void save() { prefs.edit().putString("tasks", tasks.toString()).apply(); }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        prefs = getSharedPreferences("ax_tasks", MODE_PRIVATE);
        load();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 14, 12, 12);

        root.addView(ui.header("K", "Axiom Tasks",
                nativeReady ? "ARM64 v" + nativeVersion() + " • Priorities & Progress" : "Priorities & Progress", nativeReady));

        LinearLayout progCard = ui.card(14);
        statsTxt = new TextView(this);
        statsTxt.setTextColor(ui.text); statsTxt.setTextSize(13.5f); statsTxt.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        progCard.addView(statsTxt);
        bar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        bar.setMax(100);
        progCard.addView(bar, ui.matchWrap(8, 0));
        root.addView(progCard, ui.matchWrap(0, 10));

        LinearLayout addRow = new LinearLayout(this); addRow.setOrientation(LinearLayout.HORIZONTAL);
        input = new EditText(this); input.setHint("Add a new task..."); input.setSingleLine(true);
        input.setTextColor(ui.text); input.setHintTextColor(ui.textDim);
        input.setBackground(ui.round(ui.surface, ui.border, 12));
        input.setPadding(ui.dp(12), ui.dp(9), ui.dp(12), ui.dp(9));
        input.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        final Button[] pRef = new Button[1];
        Button pBtn = ui.secondaryBtn("P2", ui.warn); pRef[0] = pBtn;
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(ui.dp(50), ui.dp(42));
        plp.leftMargin = ui.dp(6); pBtn.setLayoutParams(plp);
        pBtn.setOnClickListener(v -> { prioSel = (prioSel % 3) + 1; pRef[0].setText("P" + prioSel); });
        Button addBtn = ui.primaryBtn("+");
        LinearLayout.LayoutParams alp = new LinearLayout.LayoutParams(ui.dp(48), ui.dp(42));
        alp.leftMargin = ui.dp(6); addBtn.setLayoutParams(alp);
        addBtn.setOnClickListener(v -> {
            String t = input.getText().toString().trim(); if (t.isEmpty()) return;
            try {
                JSONObject o = new JSONObject(); o.put("title", t); o.put("done", false);
                o.put("prio", prioSel); o.put("overdue", false);
                tasks.put(o); save(); input.setText(""); render();
            } catch (Exception ignored) {}
        });
        addRow.addView(input); addRow.addView(pBtn); addRow.addView(addBtn);
        root.addView(addRow, ui.matchWrap(0, 8));

        fRow = new LinearLayout(this); fRow.setOrientation(LinearLayout.HORIZONTAL);
        root.addView(fRow, ui.matchWrap(0, 8));

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this); listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox); root.addView(scroll);

        setContentView(root);
        render();
    }

    private void renderFilters() {
        fRow.removeAllViews();
        String[] fl = {"All", "Active", "Done"};
        for (int i = 0; i < fl.length; i++) {
            final int fi = i;
            Button b = ui.chipBtn(fl[i], filter == i);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            lp.rightMargin = ui.dp(6); b.setLayoutParams(lp);
            b.setOnClickListener(v -> { filter = fi; render(); });
            fRow.addView(b);
        }
        Button clr = ui.secondaryBtn("Clear Done", ui.danger);
        clr.setPadding(ui.dp(10), ui.dp(2), ui.dp(10), ui.dp(2));
        clr.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(34)));
        clr.setOnClickListener(v -> {
            JSONArray next = new JSONArray();
            for (int i = 0; i < tasks.length(); i++) {
                try { if (!tasks.getJSONObject(i).optBoolean("done")) next.put(tasks.getJSONObject(i)); } catch (Exception ignored) {}
            }
            tasks = next; save(); render();
        });
        fRow.addView(clr);
    }

    private void render() {
        renderFilters();
        int total = tasks.length(), done = 0;
        listBox.removeAllViews();
        for (int i = 0; i < total; i++) {
            final int idx = i;
            JSONObject o; try { o = tasks.getJSONObject(i); } catch (Exception e) { continue; }
            boolean isDone = o.optBoolean("done"), ovd = o.optBoolean("overdue", false);
            int prio = o.optInt("prio", 2);
            if (isDone) done++;
            if (filter == 1 && isDone) continue;
            if (filter == 2 && !isDone) continue;
            long wt = nativeReady ? nativeWeight(prio, ovd ? 1 : 0) : (prio * 10L + (ovd ? 25 : 0));

            LinearLayout row = ui.card(10);
            LinearLayout inner = new LinearLayout(this);
            inner.setOrientation(LinearLayout.HORIZONTAL); inner.setGravity(Gravity.CENTER_VERTICAL);
            CheckBox cb = new CheckBox(this); cb.setChecked(isDone);
            cb.setOnCheckedChangeListener((b, ch) -> {
                try { o.put("done", ch); tasks.put(idx, o); save(); render(); } catch (Exception ignored) {}
            });
            TextView tv = new TextView(this);
            tv.setText(o.optString("title"));
            tv.setTextColor(isDone ? ui.textDim : ui.text); tv.setTextSize(14.5f);
            if (isDone) tv.setPaintFlags(tv.getPaintFlags() | Paint.STRIKE_THRU_TEXT_FLAG);
            tv.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            TextView badge = ui.pill("P" + prio + " • " + wt, ovd ? ui.danger : (prio == 3 ? ui.warn : ui.accent));
            badge.setOnClickListener(v -> {
                try { o.put("overdue", !ovd); tasks.put(idx, o); save(); render(); } catch (Exception ignored) {}
            });
            Button del = ui.secondaryBtn("×", ui.danger);
            LinearLayout.LayoutParams dlp = new LinearLayout.LayoutParams(ui.dp(34), ui.dp(34));
            dlp.leftMargin = ui.dp(6); del.setPadding(0, 0, 0, 0); del.setLayoutParams(dlp);
            del.setOnClickListener(v -> {
                JSONArray next = new JSONArray();
                for (int j = 0; j < tasks.length(); j++) if (j != idx) try { next.put(tasks.get(j)); } catch (Exception ignored) {}
                tasks = next; save(); render();
            });
            inner.addView(cb); inner.addView(tv); inner.addView(badge); inner.addView(del);
            row.addView(inner);
            listBox.addView(row, ui.matchWrap(0, 8));
        }
        int pct = (int) (nativeReady ? nativePct(done, total) : (total == 0 ? 0 : (done * 100) / total));
        bar.setProgress(pct);
        statsTxt.setText(done + " / " + total + " completed  (" + pct + "%)");
    }
}
