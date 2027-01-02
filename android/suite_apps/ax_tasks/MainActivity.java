package dev.axiom.tasks;

import android.app.Activity;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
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
    private SharedPreferences prefs;
    private JSONArray tasks = new JSONArray();
    private LinearLayout listBox;
    private TextView statsTxt;
    private ProgressBar bar;
    private EditText input;
    private int filter = 0; // 0=All, 1=Active, 2=Done
    private int prioSel = 2;

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill); d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

    private void load() {
        try { tasks = new JSONArray(prefs.getString("tasks", "[]")); }
        catch (Exception ignored) { tasks = new JSONArray(); }
    }
    private void save() { prefs.edit().putString("tasks", tasks.toString()).apply(); }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences("ax_tasks", MODE_PRIVATE);
        load();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(14), dp(36), dp(14), dp(16));

        TextView title = new TextView(this);
        title.setText("Axiom Tasks");
        title.setTextColor(0xffe6edf3);
        title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        root.addView(title);

        statsTxt = new TextView(this);
        statsTxt.setTextColor(ACCENT);
        statsTxt.setTextSize(11.5f);
        statsTxt.setTypeface(Typeface.MONOSPACE);
        statsTxt.setPadding(0, dp(2), 0, dp(4));
        root.addView(statsTxt);

        bar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        bar.setMax(100);
        LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(8));
        blp.bottomMargin = dp(10);
        bar.setLayoutParams(blp);
        root.addView(bar);

        // Add row
        LinearLayout addRow = new LinearLayout(this);
        addRow.setOrientation(LinearLayout.HORIZONTAL);
        input = new EditText(this);
        input.setHint("Add a task...");
        input.setSingleLine(true);
        input.setTextColor(Color.WHITE);
        input.setHintTextColor(0xff8b949e);
        input.setBackground(box(0xff161b22, 0xff30363d, 10));
        input.setPadding(dp(10), dp(8), dp(10), dp(8));
        input.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

        final Button[] pBtnRef = new Button[1];
        Button pBtn = new Button(this);
        pBtnRef[0] = pBtn;
        pBtn.setText("P2"); pBtn.setAllCaps(false); pBtn.setTextColor(ACCENT);
        pBtn.setBackground(box(0xff21262d, 0xff30363d, 8));
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(dp(48), LinearLayout.LayoutParams.WRAP_CONTENT);
        plp.leftMargin = dp(4); pBtn.setLayoutParams(plp);
        pBtn.setOnClickListener(v -> { prioSel = (prioSel % 3) + 1; pBtnRef[0].setText("P" + prioSel); });

        Button addBtn = new Button(this);
        addBtn.setText("+"); addBtn.setTextSize(18f); addBtn.setTextColor(0xff0d1117);
        addBtn.setBackground(box(ACCENT, 0, 8));
        LinearLayout.LayoutParams alp = new LinearLayout.LayoutParams(dp(48), LinearLayout.LayoutParams.WRAP_CONTENT);
        alp.leftMargin = dp(4); addBtn.setLayoutParams(alp);
        addBtn.setOnClickListener(v -> {
            String t = input.getText().toString().trim();
            if (t.isEmpty()) return;
            try {
                JSONObject o = new JSONObject();
                o.put("title", t); o.put("done", false); o.put("prio", prioSel);
                tasks.put(o); save(); input.setText(""); render();
            } catch (Exception ignored) {}
        });
        addRow.addView(input); addRow.addView(pBtn); addRow.addView(addBtn);
        root.addView(addRow);

        // Filter row
        LinearLayout fRow = new LinearLayout(this);
        fRow.setOrientation(LinearLayout.HORIZONTAL);
        fRow.setPadding(0, dp(8), 0, dp(8));
        String[] fl = {"All", "Active", "Done"};
        for (int i = 0; i < fl.length; i++) {
            final int fi = i;
            Button b = new Button(this);
            b.setText(fl[i]); b.setAllCaps(false); b.setTextColor(0xffe6edf3); b.setTextSize(12f);
            b.setBackground(box(0xff161b22, 0xff30363d, 8));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(36), 1f);
            lp.setMargins(dp(2), 0, dp(2), 0); b.setLayoutParams(lp);
            b.setOnClickListener(v -> { filter = fi; render(); });
            fRow.addView(b);
        }
        Button clr = new Button(this);
        clr.setText("Clear Done"); clr.setAllCaps(false); clr.setTextColor(0xfff85149); clr.setTextSize(11.5f);
        clr.setBackground(box(0xff161b22, 0xff30363d, 8));
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(0, dp(36), 1.1f);
        clp.setMargins(dp(2), 0, dp(2), 0); clr.setLayoutParams(clp);
        clr.setOnClickListener(v -> {
            JSONArray next = new JSONArray();
            for (int i = 0; i < tasks.length(); i++) {
                try { if (!tasks.getJSONObject(i).optBoolean("done")) next.put(tasks.getJSONObject(i)); }
                catch (Exception ignored) {}
            }
            tasks = next; save(); render();
        });
        fRow.addView(clr);
        root.addView(fRow);

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this);
        listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox);
        root.addView(scroll);

        setContentView(root);
        render();
    }

    private void render() {
        int total = tasks.length(), done = 0;
        listBox.removeAllViews();
        for (int i = 0; i < total; i++) {
            final int idx = i;
            JSONObject o;
            try { o = tasks.getJSONObject(i); } catch (Exception e) { continue; }
            boolean isDone = o.optBoolean("done");
            int prio = o.optInt("prio", 2);
            if (isDone) done++;
            if (filter == 1 && isDone) continue;
            if (filter == 2 && !isDone) continue;

            long wt = nativeReady ? nativeWeight(prio, 0) : (prio * 10L);
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setBackground(box(0xff161b22, 0xff30363d, 10));
            row.setPadding(dp(8), dp(8), dp(8), dp(8));
            LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            rlp.bottomMargin = dp(6); row.setLayoutParams(rlp);

            CheckBox cb = new CheckBox(this);
            cb.setChecked(isDone);
            cb.setOnCheckedChangeListener((b, ch) -> {
                try { o.put("done", ch); tasks.put(idx, o); save(); render(); } catch (Exception ignored) {}
            });

            TextView tv = new TextView(this);
            tv.setText(o.optString("title") + "  [P" + prio + " w" + wt + "]");
            tv.setTextColor(isDone ? 0xff8b949e : 0xffe6edf3);
            tv.setTextSize(14.5f);
            if (isDone) tv.setPaintFlags(tv.getPaintFlags() | Paint.STRIKE_THRU_TEXT_FLAG);
            tv.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

            Button del = new Button(this);
            del.setText("×"); del.setTextColor(0xfff85149);
            del.setBackground(box(0xff2d1b1b, 0xfff85149, 6));
            del.setLayoutParams(new LinearLayout.LayoutParams(dp(38), dp(36)));
            del.setOnClickListener(v -> {
                JSONArray next = new JSONArray();
                for (int j = 0; j < tasks.length(); j++) if (j != idx) try { next.put(tasks.get(j)); } catch (Exception ignored) {}
                tasks = next; save(); render();
            });
            row.addView(cb); row.addView(tv); row.addView(del);
            listBox.addView(row);
        }
        int pct = (int) (nativeReady ? nativePct(done, total) : (total == 0 ? 0 : (done * 100) / total));
        bar.setProgress(pct);
        statsTxt.setText((nativeReady ? "ARM64 LIVE (v" + nativeVersion() + ")" : "JAVA")
                + " • " + done + "/" + total + " completed (" + pct + "%)");
    }
}
