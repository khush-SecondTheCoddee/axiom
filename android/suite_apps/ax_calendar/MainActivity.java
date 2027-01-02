package dev.axiom.calendar;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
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
    private native long nativeFeatureId();
    private native long nativeDispatch(long op, long arg);
    private native long nativeScale(long width);
    private native long nativeIsLeap(long year);
    private native long nativeDaysInMonth(long year, long month);
    private native long nativeDow(long year, long month, long day);

    private static final String[] MONTHS = {
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    };
    private static final String[] DOWS = {"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"};
    private static final int ACCENT = 0xff58a6ff;

    private SharedPreferences prefs;
    private int curYear, curMonth, selDay;
    private int todayY, todayM, todayD;
    private TextView monthLabel, dayHeader, statusBar;
    private GridLayout grid;
    private LinearLayout eventsList;

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill);
        d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

    private String dateKey(int y, int m, int d) {
        return y + "-" + (m < 10 ? "0" : "") + m + "-" + (d < 10 ? "0" : "") + d;
    }

    private int daysInMonth(int y, int m) {
        if (nativeReady) return (int) nativeDaysInMonth(y, m);
        Calendar c = Calendar.getInstance();
        c.set(y, m - 1, 1);
        return c.getActualMaximum(Calendar.DAY_OF_MONTH);
    }

    private int firstDow(int y, int m) {
        if (nativeReady) return (int) nativeDow(y, m, 1);
        Calendar c = Calendar.getInstance();
        c.set(y, m - 1, 1);
        return c.get(Calendar.DAY_OF_WEEK) - 1;
    }

    private List<String> loadEvents(String key) {
        List<String> out = new ArrayList<>();
        try {
            JSONArray arr = new JSONArray(prefs.getString("ev_" + key, "[]"));
            for (int i = 0; i < arr.length(); i++) out.add(arr.getString(i));
        } catch (Exception ignored) {}
        return out;
    }

    private void saveEvents(String key, List<String> items) {
        JSONArray arr = new JSONArray();
        for (String s : items) arr.put(s);
        prefs.edit().putString("ev_" + key, arr.toString()).apply();
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences("ax_calendar", MODE_PRIVATE);
        Calendar now = Calendar.getInstance();
        todayY = curYear = now.get(Calendar.YEAR);
        todayM = curMonth = now.get(Calendar.MONTH) + 1;
        todayD = selDay = now.get(Calendar.DAY_OF_MONTH);

        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(0xff0d1117);
        scroll.setFillViewport(true);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(14), dp(36), dp(14), dp(24));
        scroll.addView(root);

        // Header
        TextView title = new TextView(this);
        title.setText("Axiom Calendar");
        title.setTextColor(0xffe6edf3);
        title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        root.addView(title);

        statusBar = new TextView(this);
        statusBar.setTextColor(nativeReady ? 0xff3fb950 : 0xff8b949e);
        statusBar.setTextSize(11.5f);
        statusBar.setTypeface(Typeface.MONOSPACE);
        statusBar.setPadding(0, dp(2), 0, dp(10));
        root.addView(statusBar);

        // Month nav
        LinearLayout nav = new LinearLayout(this);
        nav.setOrientation(LinearLayout.HORIZONTAL);
        nav.setGravity(Gravity.CENTER_VERTICAL);
        nav.setBackground(box(0xff161b22, 0xff30363d, 10));
        nav.setPadding(dp(8), dp(6), dp(8), dp(6));

        Button prev = navBtn("<");
        prev.setOnClickListener(v -> {
            curMonth--;
            if (curMonth < 1) { curMonth = 12; curYear--; }
            selDay = Math.min(selDay, daysInMonth(curYear, curMonth));
            render();
        });
        Button todayBtn = navBtn("Today");
        todayBtn.setOnClickListener(v -> {
            curYear = todayY; curMonth = todayM; selDay = todayD; render();
        });
        Button next = navBtn(">");
        next.setOnClickListener(v -> {
            curMonth++;
            if (curMonth > 12) { curMonth = 1; curYear++; }
            selDay = Math.min(selDay, daysInMonth(curYear, curMonth));
            render();
        });

        monthLabel = new TextView(this);
        monthLabel.setTextColor(0xffe6edf3);
        monthLabel.setTextSize(17f);
        monthLabel.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        monthLabel.setGravity(Gravity.CENTER);
        monthLabel.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

        nav.addView(prev);
        nav.addView(monthLabel);
        nav.addView(todayBtn);
        nav.addView(next);
        root.addView(nav);

        // Grid container
        grid = new GridLayout(this);
        grid.setColumnCount(7);
        grid.setBackground(box(0xff161b22, 0xff30363d, 12));
        grid.setPadding(dp(4), dp(8), dp(4), dp(8));
        LinearLayout.LayoutParams glp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        glp.topMargin = dp(10);
        grid.setLayoutParams(glp);
        root.addView(grid);

        // Selected day events card
        LinearLayout evCard = new LinearLayout(this);
        evCard.setOrientation(LinearLayout.VERTICAL);
        evCard.setBackground(box(0xff161b22, 0xff30363d, 12));
        evCard.setPadding(dp(12), dp(12), dp(12), dp(12));
        LinearLayout.LayoutParams elp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        elp.topMargin = dp(12);
        evCard.setLayoutParams(elp);

        LinearLayout evHdr = new LinearLayout(this);
        evHdr.setOrientation(LinearLayout.HORIZONTAL);
        evHdr.setGravity(Gravity.CENTER_VERTICAL);
        dayHeader = new TextView(this);
        dayHeader.setTextColor(0xffe6edf3);
        dayHeader.setTextSize(15f);
        dayHeader.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        dayHeader.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button addBtn = new Button(this);
        addBtn.setText("+ Event");
        addBtn.setAllCaps(false);
        addBtn.setTextColor(0xff0d1117);
        addBtn.setBackground(box(ACCENT, 0, 8));
        addBtn.setPadding(dp(12), dp(6), dp(12), dp(6));
        addBtn.setOnClickListener(v -> showAddEventDialog());
        evHdr.addView(dayHeader);
        evHdr.addView(addBtn);
        evCard.addView(evHdr);

        eventsList = new LinearLayout(this);
        eventsList.setOrientation(LinearLayout.VERTICAL);
        eventsList.setPadding(0, dp(8), 0, 0);
        evCard.addView(eventsList);
        root.addView(evCard);

        setContentView(scroll);
        render();
    }

    private Button navBtn(String text) {
        Button b = new Button(this);
        b.setText(text);
        b.setAllCaps(false);
        b.setTextColor(ACCENT);
        b.setTextSize(13f);
        b.setBackground(box(0xff262c36, 0xff30363d, 8));
        b.setMinWidth(dp(42));
        b.setMinimumWidth(dp(42));
        b.setPadding(dp(10), dp(4), dp(10), dp(4));
        return b;
    }

    private void showAddEventDialog() {
        EditText input = new EditText(this);
        input.setHint("e.g. 14:00 Team standup");
        input.setTextColor(Color.WHITE);
        input.setHintTextColor(0xff8b949e);
        int pad = dp(16);
        LinearLayout wrap = new LinearLayout(this);
        wrap.setPadding(pad, pad, pad, pad);
        wrap.addView(input, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
                .setTitle("Add event — " + dateKey(curYear, curMonth, selDay))
                .setView(wrap)
                .setPositiveButton("Save", (d, w) -> {
                    String txt = input.getText().toString().trim();
                    if (!txt.isEmpty()) {
                        String k = dateKey(curYear, curMonth, selDay);
                        List<String> list = loadEvents(k);
                        list.add(txt);
                        saveEvents(k, list);
                        render();
                    }
                })
                .setNegativeButton("Cancel", null)
                .show();
    }

    private void render() {
        int dim = daysInMonth(curYear, curMonth);
        int startDow = firstDow(curYear, curMonth);
        boolean leap = nativeReady ? (nativeIsLeap(curYear) == 1) : ((curYear % 4 == 0 && curYear % 100 != 0) || curYear % 400 == 0);
        monthLabel.setText(MONTHS[curMonth - 1] + " " + curYear);
        statusBar.setText(
                (nativeReady ? "ARM64 ENGINE LIVE (v" + nativeVersion() + ")" : "JAVA FALLBACK")
                + " • " + dim + " days" + (leap ? " • leap year" : ""));

        grid.removeAllViews();
        int cellW = (getResources().getDisplayMetrics().widthPixels - dp(40)) / 7;

        for (String d : DOWS) {
            TextView tv = new TextView(this);
            tv.setText(d);
            tv.setTextColor(0xff8b949e);
            tv.setTextSize(12f);
            tv.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            tv.setGravity(Gravity.CENTER);
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = cellW;
            lp.height = dp(28);
            tv.setLayoutParams(lp);
            grid.addView(tv);
        }

        for (int i = 0; i < startDow; i++) {
            View sp = new View(this);
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = cellW; lp.height = dp(46);
            sp.setLayoutParams(lp);
            grid.addView(sp);
        }

        for (int day = 1; day <= dim; day++) {
            final int dNum = day;
            boolean isToday = (curYear == todayY && curMonth == todayM && day == todayD);
            boolean isSel = (day == selDay);
            boolean hasEv = !loadEvents(dateKey(curYear, curMonth, day)).isEmpty();

            TextView tv = new TextView(this);
            tv.setText(hasEv ? (day + "\n•") : String.valueOf(day));
            tv.setGravity(Gravity.CENTER);
            tv.setTextSize(13.5f);
            tv.setLineSpacing(-dp(4), 1f);
            if (isSel) {
                tv.setBackground(box(0xff1f3a5f, ACCENT, 8));
                tv.setTextColor(Color.WHITE);
                tv.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            } else if (isToday) {
                tv.setBackground(box(0xff21262d, 0xff3fb950, 8));
                tv.setTextColor(0xff3fb950);
                tv.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            } else {
                tv.setTextColor(0xffe6edf3);
            }
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = cellW;
            lp.height = dp(46);
            lp.setMargins(dp(1), dp(2), dp(1), dp(2));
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
            empty.setTextColor(0xff8b949e);
            empty.setTextSize(13f);
            empty.setPadding(0, dp(6), 0, dp(4));
            eventsList.addView(empty);
        } else {
            for (int i = 0; i < items.size(); i++) {
                final int idx = i;
                LinearLayout row = new LinearLayout(this);
                row.setOrientation(LinearLayout.HORIZONTAL);
                row.setGravity(Gravity.CENTER_VERTICAL);
                row.setBackground(box(0xff21262d, 0xff30363d, 8));
                row.setPadding(dp(10), dp(8), dp(8), dp(8));
                LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                rlp.bottomMargin = dp(6);
                row.setLayoutParams(rlp);

                TextView ev = new TextView(this);
                ev.setText(items.get(i));
                ev.setTextColor(0xffe6edf3);
                ev.setTextSize(14f);
                ev.setEllipsize(TextUtils.TruncateAt.END);
                ev.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

                Button del = new Button(this);
                del.setText("Del");
                del.setAllCaps(false);
                del.setTextColor(0xfff85149);
                del.setTextSize(12f);
                del.setBackground(box(0xff2d1b1b, 0xfff85149, 6));
                del.setPadding(dp(8), dp(4), dp(8), dp(4));
                del.setOnClickListener(v -> {
                    List<String> cur = loadEvents(key);
                    if (idx < cur.size()) cur.remove(idx);
                    saveEvents(key, cur);
                    render();
                });
                row.addView(ev);
                row.addView(del);
                eventsList.addView(row);
            }
        }
    }
}
