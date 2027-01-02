package dev.axiom.clock;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.media.AudioManager;
import android.media.ToneGenerator;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;
import org.json.JSONArray;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_clock_a64");
            System.loadLibrary("ax_clock_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeWrapHour(long hour, long offset);
    private native long nativeMsSec(long ms);
    private native long nativeSecMin(long sec);

    private static final int ACCENT = 0xff60a5fa;
    private AxiomUi ui;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private SharedPreferences prefs;

    private int tab = 0;
    private LinearLayout body, tabsBar;
    private TextView bigClock, worldView, swView, lapView, tmrView;
    private LinearLayout alarmList;
    private boolean swRunning = false;
    private long swStart = 0, swAccum = 0;
    private final List<String> laps = new ArrayList<>();
    private boolean tmrRunning = false, chimePlayed = false;
    private long tmrEndMs = 0, tmrRemainMs = 60_000;

    private final Runnable tick = new Runnable() {
        @Override public void run() { updateLive(); handler.postDelayed(this, 50); }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        prefs = getSharedPreferences("ax_clock", MODE_PRIVATE);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 14, 12, 12);

        root.addView(ui.header("T", "Axiom Clock",
                nativeReady ? "ARM64 v" + nativeVersion() + " • Time Suite" : "Time Suite", nativeReady));

        tabsBar = new LinearLayout(this); tabsBar.setOrientation(LinearLayout.HORIZONTAL);
        root.addView(tabsBar, ui.matchWrap(0, 10));

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        body = new LinearLayout(this); body.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(body); root.addView(scroll);

        setContentView(root);
        buildTab();
    }

    @Override protected void onResume() { super.onResume(); handler.post(tick); }
    @Override protected void onPause() { handler.removeCallbacks(tick); super.onPause(); }

    private void renderTabs() {
        tabsBar.removeAllViews();
        String[] names = {"Clock", "Stopwatch", "Timer", "Alarms"};
        for (int i = 0; i < names.length; i++) {
            final int idx = i;
            Button b = ui.chipBtn(names[i], tab == i);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, ui.dp(36), 1f);
            lp.setMargins(ui.dp(2), 0, ui.dp(2), 0); b.setLayoutParams(lp);
            b.setOnClickListener(v -> { tab = idx; buildTab(); });
            tabsBar.addView(b);
        }
    }

    private void buildTab() {
        renderTabs();
        body.removeAllViews();
        if (tab == 0) {
            LinearLayout cCard = ui.card(20);
            bigClock = new TextView(this); bigClock.setTextSize(46f);
            bigClock.setTypeface(Typeface.MONOSPACE, Typeface.BOLD); bigClock.setTextColor(ui.accent);
            bigClock.setGravity(Gravity.CENTER); cCard.addView(bigClock);
            body.addView(cCard, ui.matchWrap(0, 12));

            body.addView(ui.sectionLabel("World Cities"));
            LinearLayout wCard = ui.card(16);
            worldView = new TextView(this); worldView.setTextColor(ui.text);
            worldView.setTextSize(15f); worldView.setTypeface(Typeface.MONOSPACE);
            worldView.setLineSpacing(ui.dp(6), 1f); wCard.addView(worldView);
            body.addView(wCard);
        } else if (tab == 1) {
            LinearLayout sCard = ui.card(22);
            swView = new TextView(this); swView.setTextSize(40f);
            swView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD); swView.setTextColor(ui.text);
            swView.setGravity(Gravity.CENTER); sCard.addView(swView);
            body.addView(sCard, ui.matchWrap(0, 12));

            LinearLayout row = new LinearLayout(this); row.setOrientation(LinearLayout.HORIZONTAL);
            final Button[] startRef = new Button[1];
            Button start = ui.primaryBtn(swRunning ? "Pause" : "Start"); startRef[0] = start;
            start.setLayoutParams(new LinearLayout.LayoutParams(0, ui.dp(46), 1f));
            start.setOnClickListener(v -> {
                if (swRunning) { swAccum += SystemClock.elapsedRealtime() - swStart; swRunning = false; startRef[0].setText("Start"); }
                else { swStart = SystemClock.elapsedRealtime(); swRunning = true; startRef[0].setText("Pause"); }
            });
            Button lap = ui.secondaryBtn("Lap", ui.text);
            LinearLayout.LayoutParams llp = new LinearLayout.LayoutParams(0, ui.dp(46), 1f); llp.leftMargin = ui.dp(6); lap.setLayoutParams(llp);
            lap.setOnClickListener(v -> {
                long ms = swRunning ? swAccum + (SystemClock.elapsedRealtime() - swStart) : swAccum;
                laps.add(0, "Lap " + (laps.size() + 1) + "  •  " + fmtMs(ms)); renderLaps();
            });
            Button rst = ui.secondaryBtn("Reset", ui.danger);
            LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(0, ui.dp(46), 1f); rlp.leftMargin = ui.dp(6); rst.setLayoutParams(rlp);
            rst.setOnClickListener(v -> { swRunning = false; swAccum = 0; laps.clear(); startRef[0].setText("Start"); renderLaps(); });
            row.addView(start); row.addView(lap); row.addView(rst);
            body.addView(row, ui.matchWrap(0, 10));

            lapView = new TextView(this); lapView.setTextColor(ui.textDim); lapView.setTextSize(14f);
            lapView.setTypeface(Typeface.MONOSPACE); body.addView(lapView); renderLaps();
        } else if (tab == 2) {
            LinearLayout tCard = ui.card(22);
            tmrView = new TextView(this); tmrView.setTextSize(42f);
            tmrView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD); tmrView.setTextColor(ui.text);
            tmrView.setGravity(Gravity.CENTER); tCard.addView(tmrView);
            body.addView(tCard, ui.matchWrap(0, 10));

            LinearLayout pres = new LinearLayout(this); pres.setOrientation(LinearLayout.HORIZONTAL);
            int[] secs = {30, 60, 300, 600}; String[] lbls = {"30s", "1m", "5m", "10m"};
            for (int i = 0; i < secs.length; i++) {
                final long ms = secs[i] * 1000L;
                Button b = ui.chipBtn(lbls[i], false);
                LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, ui.dp(36), 1f);
                lp.setMargins(ui.dp(3), 0, ui.dp(3), 0); b.setLayoutParams(lp);
                b.setOnClickListener(v -> { tmrRunning = false; tmrRemainMs = ms; chimePlayed = false; });
                pres.addView(b);
            }
            body.addView(pres, ui.matchWrap(0, 10));

            LinearLayout row = new LinearLayout(this); row.setOrientation(LinearLayout.HORIZONTAL);
            final Button[] goRef = new Button[1];
            Button go = ui.primaryBtn(tmrRunning ? "Pause" : "Start"); goRef[0] = go;
            go.setLayoutParams(new LinearLayout.LayoutParams(0, ui.dp(46), 1f));
            go.setOnClickListener(v -> {
                if (tmrRunning) { tmrRemainMs = Math.max(0, tmrEndMs - SystemClock.elapsedRealtime()); tmrRunning = false; goRef[0].setText("Start"); }
                else { if (tmrRemainMs <= 0) tmrRemainMs = 60_000; tmrEndMs = SystemClock.elapsedRealtime() + tmrRemainMs; tmrRunning = true; chimePlayed = false; goRef[0].setText("Pause"); }
            });
            Button rst = ui.secondaryBtn("Reset", ui.danger);
            LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(0, ui.dp(46), 1f); rlp.leftMargin = ui.dp(6); rst.setLayoutParams(rlp);
            rst.setOnClickListener(v -> { tmrRunning = false; tmrRemainMs = 60_000; chimePlayed = false; goRef[0].setText("Start"); });
            row.addView(go); row.addView(rst); body.addView(row);
        } else {
            Button add = ui.primaryBtn("+ Add Alarm");
            add.setOnClickListener(v -> {
                EditText in = new EditText(this); in.setHint("HH:MM Label (e.g. 07:30 Wake up)");
                in.setTextColor(ui.text); in.setHintTextColor(ui.textDim);
                LinearLayout wrap = new LinearLayout(this); wrap.setPadding(ui.dp(18), ui.dp(12), ui.dp(18), ui.dp(4));
                wrap.addView(in, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
                new AlertDialog.Builder(this,
                        ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
                        .setTitle("New Alarm").setView(wrap)
                        .setPositiveButton("Save", (d, w) -> {
                            String s = in.getText().toString().trim(); if (s.isEmpty()) return;
                            try { JSONArray a = new JSONArray(prefs.getString("alarms", "[]")); a.put(s); prefs.edit().putString("alarms", a.toString()).apply(); }
                            catch (Exception ignored) {} renderAlarms();
                        }).setNegativeButton("Cancel", null).show();
            });
            body.addView(add, ui.matchWrap(0, 10));
            alarmList = new LinearLayout(this); alarmList.setOrientation(LinearLayout.VERTICAL);
            body.addView(alarmList); renderAlarms();
        }
        updateLive();
    }

    private void renderAlarms() {
        if (alarmList == null) return;
        alarmList.removeAllViews();
        try {
            JSONArray a = new JSONArray(prefs.getString("alarms", "[]"));
            if (a.length() == 0) {
                LinearLayout c = ui.card(16);
                TextView e = new TextView(this); e.setText("No alarms set."); e.setTextColor(ui.textDim);
                e.setGravity(Gravity.CENTER); c.addView(e); alarmList.addView(c); return;
            }
            for (int i = 0; i < a.length(); i++) {
                final int idx = i;
                LinearLayout card = ui.card(12);
                LinearLayout row = new LinearLayout(this);
                row.setOrientation(LinearLayout.HORIZONTAL); row.setGravity(Gravity.CENTER_VERTICAL);
                TextView tv = new TextView(this); tv.setText(a.getString(i)); tv.setTextColor(ui.text);
                tv.setTextSize(16f); tv.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
                tv.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
                Button del = ui.secondaryBtn("Del", ui.danger);
                del.setOnClickListener(v -> {
                    JSONArray next = new JSONArray();
                    for (int j = 0; j < a.length(); j++) if (j != idx) try { next.put(a.getString(j)); } catch (Exception ignored) {}
                    prefs.edit().putString("alarms", next.toString()).apply(); renderAlarms();
                });
                row.addView(tv); row.addView(del); card.addView(row);
                alarmList.addView(card, ui.matchWrap(0, 8));
            }
        } catch (Exception ignored) {}
    }

    private void renderLaps() {
        if (lapView == null) return;
        StringBuilder sb = new StringBuilder();
        for (String l : laps) sb.append(l).append('\n');
        lapView.setText(sb.toString());
    }

    private String fmtMs(long ms) {
        long totSec = nativeReady ? nativeMsSec(ms) : (ms / 1000);
        long m = nativeReady ? nativeSecMin(totSec) : ((totSec / 60) % 60);
        long s = totSec % 60, cs = (ms % 1000) / 10;
        return String.format(Locale.US, "%02d:%02d.%02d", m, s, cs);
    }

    private void updateLive() {
        if (tab == 0 && bigClock != null) {
            Calendar c = Calendar.getInstance();
            bigClock.setText(String.format(Locale.US, "%02d:%02d:%02d",
                    c.get(Calendar.HOUR_OF_DAY), c.get(Calendar.MINUTE), c.get(Calendar.SECOND)));
            Calendar utc = Calendar.getInstance(TimeZone.getTimeZone("UTC"));
            int uh = utc.get(Calendar.HOUR_OF_DAY), um = utc.get(Calendar.MINUTE);
            long ny = nativeReady ? nativeWrapHour(uh, -5) : ((uh + 19) % 24);
            long tok = nativeReady ? nativeWrapHour(uh, 9) : ((uh + 9) % 24);
            long sfo = nativeReady ? nativeWrapHour(uh, -8) : ((uh + 16) % 24);
            long ist = nativeReady ? nativeWrapHour(uh, 5) : ((uh + 5) % 24);
            int istMin = (um + 30) % 60;
            if (um + 30 >= 60) ist = nativeReady ? nativeWrapHour(ist, 1) : ((ist + 1) % 24);
            worldView.setText(String.format(Locale.US,
                    "UTC         %02d:%02d\nSan Fran    %02d:%02d\nNew York    %02d:%02d\nIndia IST   %02d:%02d\nTokyo       %02d:%02d",
                    uh, um, sfo, um, ny, um, ist, istMin, tok, um));
        } else if (tab == 1 && swView != null) {
            swView.setText(fmtMs(swRunning ? swAccum + (SystemClock.elapsedRealtime() - swStart) : swAccum));
        } else if (tab == 2 && tmrView != null) {
            long rem = tmrRunning ? Math.max(0, tmrEndMs - SystemClock.elapsedRealtime()) : tmrRemainMs;
            if (tmrRunning && rem == 0) {
                tmrRunning = false; tmrRemainMs = 0;
                if (!chimePlayed) {
                    chimePlayed = true;
                    try { new ToneGenerator(AudioManager.STREAM_ALARM, 90).startTone(ToneGenerator.TONE_PROP_BEEP2, 600); }
                    catch (Exception ignored) {}
                }
            }
            tmrView.setText(fmtMs(rem));
        }
    }
}
