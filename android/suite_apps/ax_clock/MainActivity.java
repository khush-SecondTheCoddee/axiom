package dev.axiom.clock;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.media.AudioManager;
import android.media.ToneGenerator;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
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
    private final Handler handler = new Handler(Looper.getMainLooper());
    private SharedPreferences prefs;

    private int tab = 0; // 0=Clock, 1=Stopwatch, 2=Timer, 3=Alarms
    private LinearLayout body;
    private TextView bigClock, worldView, swView, lapView, tmrView;
    private LinearLayout alarmList;

    private boolean swRunning = false;
    private long swStart = 0, swAccum = 0;
    private final List<String> laps = new ArrayList<>();

    private boolean tmrRunning = false;
    private long tmrEndMs = 0, tmrRemainMs = 60_000;
    private boolean chimePlayed = false;

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill); d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            updateLive();
            handler.postDelayed(this, 50);
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences("ax_clock", MODE_PRIVATE);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(14), dp(36), dp(14), dp(16));

        TextView title = new TextView(this);
        title.setText("Axiom Clock");
        title.setTextColor(0xffe6edf3);
        title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        root.addView(title);

        TextView sub = new TextView(this);
        sub.setText(nativeReady ? "ARM64 LIVE (v" + nativeVersion() + ") • World / Stopwatch / Timer / Alarms" : "World / Stopwatch / Timer / Alarms");
        sub.setTextColor(0xff3fb950);
        sub.setTextSize(11.5f);
        sub.setTypeface(Typeface.MONOSPACE);
        sub.setPadding(0, dp(2), 0, dp(10));
        root.addView(sub);

        LinearLayout tabs = new LinearLayout(this);
        tabs.setOrientation(LinearLayout.HORIZONTAL);
        String[] names = {"Clock", "Stopwatch", "Timer", "Alarms"};
        for (int i = 0; i < names.length; i++) {
            final int idx = i;
            Button b = new Button(this);
            b.setText(names[i]); b.setAllCaps(false); b.setTextSize(12.5f);
            b.setTextColor(0xffe6edf3);
            b.setBackground(box(0xff161b22, 0xff30363d, 8));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
            lp.setMargins(dp(2), 0, dp(2), 0);
            b.setLayoutParams(lp);
            b.setOnClickListener(v -> { tab = idx; buildTab(); });
            tabs.addView(b);
        }
        root.addView(tabs);

        ScrollView scroll = new ScrollView(this);
        LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f);
        slp.topMargin = dp(12);
        scroll.setLayoutParams(slp);
        body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(body);
        root.addView(scroll);

        setContentView(root);
        buildTab();
    }

    @Override protected void onResume() { super.onResume(); handler.post(tick); }
    @Override protected void onPause() { handler.removeCallbacks(tick); super.onPause(); }

    private Button btn(String label, int fill, int tc) {
        Button b = new Button(this);
        b.setText(label); b.setAllCaps(false); b.setTextColor(tc);
        b.setBackground(box(fill, 0xff30363d, 10));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(46), 1f);
        lp.setMargins(dp(4), 0, dp(4), 0);
        b.setLayoutParams(lp);
        return b;
    }

    private void buildTab() {
        body.removeAllViews();
        if (tab == 0) {
            bigClock = new TextView(this);
            bigClock.setTextSize(46f);
            bigClock.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            bigClock.setTextColor(ACCENT);
            bigClock.setGravity(Gravity.CENTER);
            bigClock.setBackground(box(0xff161b22, 0xff30363d, 14));
            bigClock.setPadding(dp(16), dp(26), dp(16), dp(26));
            body.addView(bigClock);

            worldView = new TextView(this);
            worldView.setTextColor(0xffe6edf3);
            worldView.setTextSize(15f);
            worldView.setTypeface(Typeface.MONOSPACE);
            worldView.setBackground(box(0xff161b22, 0xff30363d, 14));
            worldView.setPadding(dp(16), dp(14), dp(16), dp(14));
            LinearLayout.LayoutParams wlp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            wlp.topMargin = dp(12);
            worldView.setLayoutParams(wlp);
            body.addView(worldView);
        } else if (tab == 1) {
            swView = new TextView(this);
            swView.setTextSize(40f);
            swView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            swView.setTextColor(0xffe6edf3);
            swView.setGravity(Gravity.CENTER);
            swView.setBackground(box(0xff161b22, 0xff30363d, 14));
            swView.setPadding(dp(14), dp(26), dp(14), dp(26));
            body.addView(swView);

            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setPadding(0, dp(12), 0, dp(10));
            final Button[] startRef = new Button[1];
            Button start = btn(swRunning ? "Pause" : "Start", ACCENT, 0xff0d1117);
            startRef[0] = start;
            start.setOnClickListener(v -> {
                if (swRunning) { swAccum += SystemClock.elapsedRealtime() - swStart; swRunning = false; startRef[0].setText("Start"); }
                else { swStart = SystemClock.elapsedRealtime(); swRunning = true; startRef[0].setText("Pause"); }
            });
            Button lap = btn("Lap", 0xff262c36, 0xffe6edf3);
            lap.setOnClickListener(v -> {
                long ms = swRunning ? swAccum + (SystemClock.elapsedRealtime() - swStart) : swAccum;
                laps.add(0, "Lap " + (laps.size() + 1) + "  •  " + fmtMs(ms));
                renderLaps();
            });
            Button rst = btn("Reset", 0xff262c36, 0xfff85149);
            rst.setOnClickListener(v -> { swRunning = false; swAccum = 0; laps.clear(); startRef[0].setText("Start"); renderLaps(); });
            row.addView(start); row.addView(lap); row.addView(rst);
            body.addView(row);

            lapView = new TextView(this);
            lapView.setTextColor(0xffc9d1d9); lapView.setTextSize(14f); lapView.setTypeface(Typeface.MONOSPACE);
            body.addView(lapView);
            renderLaps();
        } else if (tab == 2) {
            tmrView = new TextView(this);
            tmrView.setTextSize(42f);
            tmrView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            tmrView.setTextColor(0xffe6edf3);
            tmrView.setGravity(Gravity.CENTER);
            tmrView.setBackground(box(0xff161b22, 0xff30363d, 14));
            tmrView.setPadding(dp(14), dp(26), dp(14), dp(26));
            body.addView(tmrView);

            LinearLayout pres = new LinearLayout(this);
            pres.setOrientation(LinearLayout.HORIZONTAL);
            pres.setPadding(0, dp(10), 0, dp(6));
            int[] secs = {30, 60, 300, 600};
            String[] lbls = {"30s", "1m", "5m", "10m"};
            for (int i = 0; i < secs.length; i++) {
                final long ms = secs[i] * 1000L;
                Button b = btn(lbls[i], 0xff161b22, ACCENT);
                b.setOnClickListener(v -> { tmrRunning = false; tmrRemainMs = ms; chimePlayed = false; });
                pres.addView(b);
            }
            body.addView(pres);

            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setPadding(0, dp(6), 0, 0);
            final Button[] goRef = new Button[1];
            Button go = btn(tmrRunning ? "Pause" : "Start", ACCENT, 0xff0d1117);
            goRef[0] = go;
            go.setOnClickListener(v -> {
                if (tmrRunning) {
                    tmrRemainMs = Math.max(0, tmrEndMs - SystemClock.elapsedRealtime());
                    tmrRunning = false; goRef[0].setText("Start");
                } else {
                    if (tmrRemainMs <= 0) tmrRemainMs = 60_000;
                    tmrEndMs = SystemClock.elapsedRealtime() + tmrRemainMs;
                    tmrRunning = true; chimePlayed = false; goRef[0].setText("Pause");
                }
            });
            Button rst = btn("Reset", 0xff262c36, 0xfff85149);
            rst.setOnClickListener(v -> { tmrRunning = false; tmrRemainMs = 60_000; chimePlayed = false; goRef[0].setText("Start"); });
            row.addView(go); row.addView(rst);
            body.addView(row);
        } else {
            Button add = new Button(this);
            add.setText("+ Add Alarm"); add.setAllCaps(false);
            add.setTextColor(0xff0d1117); add.setBackground(box(ACCENT, 0, 10));
            add.setOnClickListener(v -> {
                EditText in = new EditText(this);
                in.setHint("HH:MM Label (e.g. 07:30 Wake up)");
                in.setTextColor(Color.WHITE); in.setHintTextColor(0xff8b949e);
                LinearLayout wrap = new LinearLayout(this); wrap.setPadding(dp(16), dp(12), dp(16), dp(4));
                wrap.addView(in, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
                new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
                        .setTitle("New Alarm").setView(wrap)
                        .setPositiveButton("Save", (d, w) -> {
                            String s = in.getText().toString().trim();
                            if (s.isEmpty()) return;
                            try {
                                JSONArray a = new JSONArray(prefs.getString("alarms", "[]"));
                                a.put(s);
                                prefs.edit().putString("alarms", a.toString()).apply();
                            } catch (Exception ignored) {}
                            renderAlarms();
                        }).setNegativeButton("Cancel", null).show();
            });
            body.addView(add);
            alarmList = new LinearLayout(this);
            alarmList.setOrientation(LinearLayout.VERTICAL);
            alarmList.setPadding(0, dp(10), 0, 0);
            body.addView(alarmList);
            renderAlarms();
        }
        updateLive();
    }

    private void renderAlarms() {
        if (alarmList == null) return;
        alarmList.removeAllViews();
        try {
            JSONArray a = new JSONArray(prefs.getString("alarms", "[]"));
            if (a.length() == 0) {
                TextView e = new TextView(this);
                e.setText("No alarms set."); e.setTextColor(0xff8b949e); e.setTextSize(13.5f);
                alarmList.addView(e); return;
            }
            for (int i = 0; i < a.length(); i++) {
                final int idx = i;
                String s = a.getString(i);
                LinearLayout row = new LinearLayout(this);
                row.setOrientation(LinearLayout.HORIZONTAL);
                row.setGravity(Gravity.CENTER_VERTICAL);
                row.setBackground(box(0xff161b22, 0xff30363d, 10));
                row.setPadding(dp(12), dp(10), dp(10), dp(10));
                LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                rlp.bottomMargin = dp(8); row.setLayoutParams(rlp);
                TextView tv = new TextView(this);
                tv.setText(s); tv.setTextColor(0xffe6edf3); tv.setTextSize(16f); tv.setTypeface(Typeface.MONOSPACE);
                tv.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
                Button del = new Button(this); del.setText("Del"); del.setAllCaps(false);
                del.setTextColor(0xfff85149); del.setBackground(box(0xff2d1b1b, 0xfff85149, 6));
                del.setOnClickListener(v -> {
                    JSONArray next = new JSONArray();
                    for (int j = 0; j < a.length(); j++) if (j != idx) try { next.put(a.getString(j)); } catch (Exception ignored) {}
                    prefs.edit().putString("alarms", next.toString()).apply();
                    renderAlarms();
                });
                row.addView(tv); row.addView(del); alarmList.addView(row);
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
        long s = totSec % 60;
        long cs = (ms % 1000) / 10;
        return String.format(Locale.US, "%02d:%02d.%02d", m, s, cs);
    }

    private void updateLive() {
        if (tab == 0 && bigClock != null) {
            Calendar c = Calendar.getInstance();
            int hh = c.get(Calendar.HOUR_OF_DAY), mm = c.get(Calendar.MINUTE), ss = c.get(Calendar.SECOND);
            bigClock.setText(String.format(Locale.US, "%02d:%02d:%02d", hh, mm, ss));
            Calendar utc = Calendar.getInstance(TimeZone.getTimeZone("UTC"));
            int uh = utc.get(Calendar.HOUR_OF_DAY), um = utc.get(Calendar.MINUTE);
            long ny = nativeReady ? nativeWrapHour(uh, -5) : ((uh + 19) % 24);
            long lon = nativeReady ? nativeWrapHour(uh, 0) : uh;
            long tok = nativeReady ? nativeWrapHour(uh, 9) : ((uh + 9) % 24);
            long ist = nativeReady ? nativeWrapHour(uh, 5) : ((uh + 5) % 24);
            int istMin = (um + 30) % 60;
            if (um + 30 >= 60) ist = nativeReady ? nativeWrapHour(ist, 1) : ((ist + 1) % 24);
            worldView.setText(String.format(Locale.US,
                    "UTC       %02d:%02d\n" +
                    "London    %02d:%02d\n" +
                    "New York  %02d:%02d\n" +
                    "India IST %02d:%02d\n" +
                    "Tokyo     %02d:%02d",
                    uh, um, lon, um, ny, um, ist, istMin, tok, um));
        } else if (tab == 1 && swView != null) {
            long ms = swRunning ? swAccum + (SystemClock.elapsedRealtime() - swStart) : swAccum;
            swView.setText(fmtMs(ms));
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
