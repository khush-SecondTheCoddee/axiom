package dev.axiom.calendar;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Bundle;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.GridLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.List;
import org.json.JSONArray;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_calendar_a64");
            System.loadLibrary("ax_calendar_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeIsLeap(long year);
    private native long nativeDaysInMonth(long year, long month);
    private native long nativeDow(long year, long month, long day);

    private static final String[] MONTHS = {
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    };
    private static final String[] DOWS = {"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"};
    private static final int ACCENT = 0xff58a6ff;

    private AxiomUi ui;
    private SharedPreferences prefs;
    private int curYear, curMonth, selDay, todayY, todayM, todayD;
    private TextView monthLabel, dayHeader, metaPill;
    private GridLayout grid;
    private LinearLayout eventsList;

    private String dateKey(int y, int m, int d) {
        return y + "-" + (m < 10 ? "0" : "") + m + "-" + (d < 10 ? "0" : "") + d;
    }
    private int daysInMonth(int y, int m) {
        if (nativeReady) return (int) nativeDaysInMonth(y, m);
        Calendar c = Calendar.getInstance(); c.set(y, m - 1, 1); return c.getActualMaximum(Calendar.DAY_OF_MONTH);
    }
    private int firstDow(int y, int m) {
        if (nativeReady) return (int) nativeDow(y, m, 1);
        Calendar c = Calendar.getInstance(); c.set(y, m - 1, 1); return c.get(Calendar.DAY_OF_WEEK) - 1;
    }
    private List<String> loadEvents(String key) {
        List<String> out = new ArrayList<>();
        try { JSONArray arr = new JSONArray(prefs.getString("ev_" + key, "[]")); for (int i = 0; i < arr.length(); i++) out.add(arr.getString(i)); }
        catch (Exception ignored) {}
        return out;
    }
    private void saveEvents(String key, List<String> items) {
        JSONArray arr = new JSONArray(); for (String s : items) arr.put(s);
        prefs.edit().putString("ev_" + key, arr.toString()).apply();
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        prefs = getSharedPreferences("ax_calendar", MODE_PRIVATE);
        Calendar now = Calendar.getInstance();
        todayY = curYear = now.get(Calendar.YEAR);
        todayM = curMonth = now.get(Calendar.MONTH) + 1;
        todayD = selDay = now.get(Calendar.DAY_OF_MONTH);

        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(ui.bg); scroll.setFillViewport(true);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        ui.applySafeInsets(root, 14, 12, 16);
        scroll.addView(root);

        root.addView(ui.header("C", "Axiom Calendar",
                nativeReady ? "ARM64 v" + nativeVersion() + " • Schedule" : "Schedule", nativeReady));

        LinearLayout navCard = ui.card(10);
        LinearLayout nav = new LinearLayout(this);
        nav.setOrientation(LinearLayout.HORIZONTAL); nav.setGravity(Gravity.CENTER_VERTICAL);
        Button prev = navBtn("<"); prev.setOnClickListener(v -> { curMonth--; if (curMonth < 1) { curMonth = 12; curYear--; } selDay = Math.min(selDay, daysInMonth(curYear, curMonth)); render(); });
        Button tBtn = navBtn("Today"); tBtn.setOnClickListener(v -> { curYear = todayY; curMonth = todayM; selDay = todayD; render(); });
        Button next = navBtn(">"); next.setOnClickListener(v -> { curMonth++; if (curMonth > 12) { curMonth = 1; curYear++; } selDay = Math.min(selDay, daysInMonth(curYear, curMonth)); render(); });
        monthLabel = new TextView(this); monthLabel.setTextColor(ui.text); monthLabel.setTextSize(17.5f);
        monthLabel.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD); monthLabel.setGravity(Gravity.CENTER);
        monthLabel.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        nav.addView(prev); nav.addView(monthLabel); nav.addView(tBtn); nav.addView(next);
        navCard.addView(nav);
        metaPill = ui.pill("", ui.accent);
        LinearLayout.LayoutParams mlp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        mlp.topMargin = ui.dp(6); mlp.gravity = Gravity.CENTER_HORIZONTAL;
        navCard.addView(metaPill, mlp);
        root.addView(navCard, ui.matchWrap(0, 10));

        LinearLayout gridCard = ui.card(6);
        grid = new GridLayout(this); grid.setColumnCount(7);
        gridCard.addView(grid);
        root.addView(gridCard, ui.matchWrap(0, 10));

        LinearLayout evCard = ui.card(14);
        LinearLayout evHdr = new LinearLayout(this);
        evHdr.setOrientation(LinearLayout.HORIZONTAL); evHdr.setGravity(Gravity.CENTER_VERTICAL);
        dayHeader = new TextView(this); dayHeader.setTextColor(ui.text); dayHeader.setTextSize(15.5f);
        dayHeader.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        dayHeader.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button expBtn = ui.secondaryBtn("Export", ui.textDim);
        expBtn.setPadding(ui.dp(10), ui.dp(4), ui.dp(10), ui.dp(4));
        expBtn.setOnClickListener(v -> exportMonth());
        Button addBtn = ui.primaryBtn("+ Event");
        LinearLayout.LayoutParams alp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(36));
        alp.leftMargin = ui.dp(6); addBtn.setLayoutParams(alp);
        addBtn.setPadding(ui.dp(12), ui.dp(4), ui.dp(12), ui.dp(4));
        addBtn.setOnClickListener(v -> showAddEventDialog());
        evHdr.addView(dayHeader); evHdr.addView(expBtn); evHdr.addView(addBtn);
        evCard.addView(evHdr);
        eventsList = new LinearLayout(this); eventsList.setOrientation(LinearLayout.VERTICAL);
        eventsList.setPadding(0, ui.dp(10), 0, 0);
        evCard.addView(eventsList);
        root.addView(evCard);

        setContentView(scroll);
        render();
    }

    private Button navBtn(String text) {
        Button b = ui.secondaryBtn(text, ui.accent);
        b.setMinWidth(0); b.setMinimumWidth(0);
        b.setPadding(ui.dp(10), ui.dp(4), ui.dp(10), ui.dp(4));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(34));
        lp.leftMargin = ui.dp(4); b.setLayoutParams(lp);
        return b;
    }

    private void exportMonth() {
        StringBuilder sb = new StringBuilder(MONTHS[curMonth - 1]).append(' ').append(curYear).append(" Events:\n");
        int dim = daysInMonth(curYear, curMonth), cnt = 0;
        for (int d = 1; d <= dim; d++) {
            List<String> ls = loadEvents(dateKey(curYear, curMonth, d));
            for (String s : ls) { sb.append("- ").append(dateKey(curYear, curMonth, d)).append(": ").append(s).append('\n'); cnt++; }
        }
        if (cnt == 0) { ui.toast("No events this month"); return; }
        Intent it = new Intent(Intent.ACTION_SEND);
        it.setType("text/plain"); it.putExtra(Intent.EXTRA_TEXT, sb.toString());
        startActivity(Intent.createChooser(it, "Export Month"));
    }

    private void showAddEventDialog() {
        EditText input = new EditText(this);
        input.setHint("e.g. 14:00 Project sync");
        input.setTextColor(ui.text); input.setHintTextColor(ui.textDim);
        LinearLayout wrap = new LinearLayout(this); wrap.setPadding(ui.dp(18), ui.dp(12), ui.dp(18), ui.dp(4));
        wrap.addView(input, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        new AlertDialog.Builder(this,
                ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
                .setTitle("Add event — " + dateKey(curYear, curMonth, selDay)).setView(wrap)
                .setPositiveButton("Save", (d, w) -> {
                    String txt = input.getText().toString().trim();
                    if (!txt.isEmpty()) {
                        String k = dateKey(curYear, curMonth, selDay);
                        List<String> list = loadEvents(k); list.add(txt); saveEvents(k, list); render();
                    }
                }).setNegativeButton("Cancel", null).show();
    }

    private void render() {
        int dim = daysInMonth(curYear, curMonth), startDow = firstDow(curYear, curMonth);
        boolean leap = nativeReady ? (nativeIsLeap(curYear) == 1) : ((curYear % 4 == 0 && curYear % 100 != 0) || curYear % 400 == 0);
        monthLabel.setText(MONTHS[curMonth - 1] + " " + curYear);
        metaPill.setText(dim + " days" + (leap ? " • leap year" : ""));

        grid.removeAllViews();
        int cellW = (getResources().getDisplayMetrics().widthPixels - ui.dp(48)) / 7;
        for (String d : DOWS) {
            TextView tv = new TextView(this);
            tv.setText(d); tv.setTextColor(ui.textDim); tv.setTextSize(11.5f);
            tv.setTypeface(Typeface.MONOSPACE, Typeface.BOLD); tv.setGravity(Gravity.CENTER);
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams(); lp.width = cellW; lp.height = ui.dp(28);
            tv.setLayoutParams(lp); grid.addView(tv);
        }
        for (int i = 0; i < startDow; i++) {
            View sp = new View(this);
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams(); lp.width = cellW; lp.height = ui.dp(46);
            sp.setLayoutParams(lp); grid.addView(sp);
        }
        for (int day = 1; day <= dim; day++) {
            final int dNum = day;
            boolean isToday = (curYear == todayY && curMonth == todayM && day == todayD);
            boolean isSel = (day == selDay);
            boolean hasEv = !loadEvents(dateKey(curYear, curMonth, day)).isEmpty();
            TextView tv = new TextView(this);
            tv.setText(hasEv ? (day + "\n•") : String.valueOf(day));
            tv.setGravity(Gravity.CENTER); tv.setTextSize(13.5f); tv.setLineSpacing(-ui.dp(4), 1f);
            if (isSel) {
                tv.setBackground(ui.round(ui.accent, 0, 10)); tv.setTextColor(ui.onAccent);
                tv.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            } else if (isToday) {
                tv.setBackground(ui.round(ui.alpha(ui.ok, 34), ui.ok, 10)); tv.setTextColor(ui.ok);
                tv.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            } else tv.setTextColor(ui.text);
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = cellW; lp.height = ui.dp(46); lp.setMargins(ui.dp(1), ui.dp(2), ui.dp(1), ui.dp(2));
            tv.setLayoutParams(lp);
            tv.setOnClickListener(v -> { selDay = dNum; render(); });
            grid.addView(tv);
        }
        int dow = nativeReady ? (int) nativeDow(curYear, curMonth, selDay) : 0;
        String key = dateKey(curYear, curMonth, selDay);
        dayHeader.setText(DOWS[Math.max(0, Math.min(6, dow))] + ", " + MONTHS[curMonth - 1] + " " + selDay);

        eventsList.removeAllViews();
        List<String> items = loadEvents(key);
        if (items.isEmpty()) {
            TextView empty = new TextView(this);
            empty.setText("No events scheduled. Tap \"+ Event\" to add one.");
            empty.setTextColor(ui.textDim); empty.setTextSize(13f);
            eventsList.addView(empty);
        } else {
            for (int i = 0; i < items.size(); i++) {
                final int idx = i;
                LinearLayout row = new LinearLayout(this);
                row.setOrientation(LinearLayout.HORIZONTAL); row.setGravity(Gravity.CENTER_VERTICAL);
                row.setBackground(ui.round(ui.surface2, ui.border, 10));
                row.setPadding(ui.dp(12), ui.dp(8), ui.dp(8), ui.dp(8));
                LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                rlp.bottomMargin = ui.dp(6); row.setLayoutParams(rlp);
                TextView ev = new TextView(this); ev.setText(items.get(i)); ev.setTextColor(ui.text); ev.setTextSize(14f);
                ev.setEllipsize(TextUtils.TruncateAt.END);
                ev.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
                Button del = ui.secondaryBtn("Del", ui.danger);
                del.setPadding(ui.dp(10), ui.dp(2), ui.dp(10), ui.dp(2));
                del.setOnClickListener(v -> {
                    List<String> cur = loadEvents(key); if (idx < cur.size()) cur.remove(idx);
                    saveEvents(key, cur); render();
                });
                row.addView(ev); row.addView(del); eventsList.addView(row);
            }
        }
    }
}
