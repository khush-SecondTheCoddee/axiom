package dev.axiom.callsmgr;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.provider.CallLog;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import org.json.JSONArray;
import org.json.JSONObject;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_calls_mgr_a64");
            System.loadLibrary("ax_calls_mgr_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativePriority(long kind, long durSec);
    private native long nativeBilledMins(long durSec);

    private static final int ACCENT = 0xff3fb950;
    private static final int REQ_CALL_LOG = 101;
    private SharedPreferences prefs;
    private LinearLayout listBox;
    private TextView statusTxt;
    private int filterKind = 0; // 0=All, 3=Missed, 1=Incoming, 2=Outgoing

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
        prefs = getSharedPreferences("ax_calls_mgr", MODE_PRIVATE);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(14), dp(36), dp(14), dp(16));

        LinearLayout hdr = new LinearLayout(this);
        hdr.setOrientation(LinearLayout.HORIZONTAL);
        hdr.setGravity(Gravity.CENTER_VERTICAL);
        TextView title = new TextView(this);
        title.setText("Axiom Calls");
        title.setTextColor(0xffe6edf3);
        title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        title.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button addBtn = new Button(this);
        addBtn.setText("+ Log");
        addBtn.setAllCaps(false);
        addBtn.setTextColor(0xff0d1117);
        addBtn.setBackground(box(ACCENT, 0, 8));
        addBtn.setOnClickListener(v -> showAddDialog());
        hdr.addView(title);
        hdr.addView(addBtn);
        root.addView(hdr);

        statusTxt = new TextView(this);
        statusTxt.setTextColor(0xff8b949e);
        statusTxt.setTextSize(11.5f);
        statusTxt.setTypeface(Typeface.MONOSPACE);
        statusTxt.setPadding(0, dp(2), 0, dp(10));
        root.addView(statusTxt);

        // Filter bar
        LinearLayout tabs = new LinearLayout(this);
        tabs.setOrientation(LinearLayout.HORIZONTAL);
        int[] kinds = {0, 3, 1, 2};
        String[] labels = {"All", "Missed", "Incoming", "Outgoing"};
        for (int i = 0; i < kinds.length; i++) {
            final int k = kinds[i];
            Button b = new Button(this);
            b.setText(labels[i]);
            b.setAllCaps(false);
            b.setTextSize(12f);
            b.setTextColor(0xffe6edf3);
            b.setBackground(box(0xff161b22, 0xff30363d, 8));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
            lp.setMargins(dp(2), 0, dp(2), 0);
            b.setLayoutParams(lp);
            b.setOnClickListener(v -> { filterKind = k; render(); });
            tabs.addView(b);
        }
        root.addView(tabs);

        Button permBtn = new Button(this);
        permBtn.setText("Import Device Call Log");
        permBtn.setAllCaps(false);
        permBtn.setTextColor(ACCENT);
        permBtn.setBackground(box(0xff161b22, ACCENT, 8));
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        plp.topMargin = dp(8); plp.bottomMargin = dp(8);
        permBtn.setLayoutParams(plp);
        permBtn.setOnClickListener(v -> {
            if (checkSelfPermission(Manifest.permission.READ_CALL_LOG) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[]{Manifest.permission.READ_CALL_LOG}, REQ_CALL_LOG);
            } else {
                render();
            }
        });
        root.addView(permBtn);

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this);
        listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox);
        root.addView(scroll);

        setContentView(root);
        render();
    }

    @Override
    public void onRequestPermissionsResult(int req, String[] perms, int[] res) {
        super.onRequestPermissionsResult(req, perms, res);
        render();
    }

    private static class CallItem {
        String name, number, time;
        int kind, dur;
        CallItem(String n, String num, int k, int d, String t) {
            name = n; number = num; kind = k; dur = d; time = t;
        }
    }

    private List<CallItem> loadAllCalls() {
        List<CallItem> out = new ArrayList<>();
        // Device call log if permission granted
        if (checkSelfPermission(Manifest.permission.READ_CALL_LOG) == PackageManager.PERMISSION_GRANTED) {
            try (Cursor c = getContentResolver().query(
                    CallLog.Calls.CONTENT_URI,
                    new String[]{CallLog.Calls.CACHED_NAME, CallLog.Calls.NUMBER, CallLog.Calls.TYPE, CallLog.Calls.DURATION, CallLog.Calls.DATE},
                    null, null, CallLog.Calls.DATE + " DESC")) {
                SimpleDateFormat sdf = new SimpleDateFormat("MMM d, HH:mm", Locale.getDefault());
                int n = 0;
                while (c != null && c.moveToNext() && n < 50) {
                    String num = c.getString(1);
                    String nm = c.getString(0);
                    if (nm == null || nm.isEmpty()) nm = num;
                    int t = c.getInt(2);
                    int k = (t == CallLog.Calls.MISSED_TYPE) ? 3 : (t == CallLog.Calls.INCOMING_TYPE ? 1 : 2);
                    int dur = c.getInt(3);
                    long ms = c.getLong(4);
                    out.add(new CallItem(nm, num == null ? "" : num, k, dur, sdf.format(new Date(ms))));
                    n++;
                }
            } catch (Exception ignored) {}
        }
        // Local manual logs
        try {
            JSONArray arr = new JSONArray(prefs.getString("manual_calls", "[]"));
            for (int i = arr.length() - 1; i >= 0; i--) {
                JSONObject o = arr.getJSONObject(i);
                out.add(new CallItem(o.optString("name"), o.optString("num"),
                        o.optInt("kind", 2), o.optInt("dur", 0), o.optString("time", "manual")));
            }
        } catch (Exception ignored) {}
        return out;
    }

    private void showAddDialog() {
        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        form.setPadding(dp(16), dp(12), dp(16), dp(4));
        EditText nm = new EditText(this); nm.setHint("Contact name"); nm.setTextColor(Color.WHITE); nm.setHintTextColor(0xff8b949e);
        EditText num = new EditText(this); num.setHint("Phone number"); num.setTextColor(Color.WHITE); num.setHintTextColor(0xff8b949e);
        EditText dur = new EditText(this); dur.setHint("Duration (seconds, 0 = missed)"); dur.setTextColor(Color.WHITE); dur.setHintTextColor(0xff8b949e);
        form.addView(nm); form.addView(num); form.addView(dur);
        new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
                .setTitle("Add Call Log Entry")
                .setView(form)
                .setPositiveButton("Save", (d, w) -> {
                    String sNum = num.getText().toString().trim();
                    if (sNum.isEmpty()) return;
                    String sName = nm.getText().toString().trim();
                    if (sName.isEmpty()) sName = sNum;
                    int sDur = 0;
                    try { sDur = Integer.parseInt(dur.getText().toString().trim()); } catch (Exception ignored) {}
                    int k = (sDur == 0) ? 3 : 2;
                    try {
                        JSONArray arr = new JSONArray(prefs.getString("manual_calls", "[]"));
                        JSONObject o = new JSONObject();
                        o.put("name", sName); o.put("num", sNum); o.put("kind", k); o.put("dur", sDur);
                        o.put("time", new SimpleDateFormat("MMM d, HH:mm", Locale.getDefault()).format(new Date()));
                        arr.put(o);
                        prefs.edit().putString("manual_calls", arr.toString()).apply();
                    } catch (Exception ignored) {}
                    render();
                })
                .setNegativeButton("Cancel", null)
                .show();
    }

    private void render() {
        List<CallItem> all = loadAllCalls();
        int shown = 0;
        listBox.removeAllViews();
        for (CallItem it : all) {
            if (filterKind != 0 && it.kind != filterKind) continue;
            shown++;
            long prio = nativeReady ? nativePriority(it.kind, it.dur) : it.kind;
            long billed = nativeReady ? nativeBilledMins(it.dur) : ((it.dur + 59) / 60);
            String badge = it.kind == 3 ? "MISSED" : (it.kind == 1 ? "IN" : "OUT");
            int col = it.kind == 3 ? 0xfff85149 : (it.kind == 1 ? ACCENT : 0xff58a6ff);

            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setBackground(box(0xff161b22, 0xff30363d, 10));
            row.setPadding(dp(12), dp(10), dp(10), dp(10));
            LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            rlp.bottomMargin = dp(8);
            row.setLayoutParams(rlp);

            LinearLayout meta = new LinearLayout(this);
            meta.setOrientation(LinearLayout.VERTICAL);
            meta.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            TextView tv1 = new TextView(this);
            tv1.setText(it.name + "  [" + badge + "]");
            tv1.setTextColor(col);
            tv1.setTextSize(15f);
            tv1.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            TextView tv2 = new TextView(this);
            tv2.setText(it.number + " • " + it.time + " • " + it.dur + "s (" + billed + "m, P" + prio + ")");
            tv2.setTextColor(0xff8b949e);
            tv2.setTextSize(12f);
            tv2.setTypeface(Typeface.MONOSPACE);
            meta.addView(tv1); meta.addView(tv2);

            Button callBtn = new Button(this);
            callBtn.setText("Call");
            callBtn.setAllCaps(false);
            callBtn.setTextColor(0xff0d1117);
            callBtn.setBackground(box(ACCENT, 0, 8));
            callBtn.setPadding(dp(12), dp(6), dp(12), dp(6));
            callBtn.setOnClickListener(v -> {
                try {
                    startActivity(new Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + it.number)));
                } catch (Exception ignored) {}
            });
            row.addView(meta);
            row.addView(callBtn);
            listBox.addView(row);
        }
        statusTxt.setText((nativeReady ? "ARM64 ENGINE LIVE (v" + nativeVersion() + ")" : "JAVA FALLBACK")
                + " • " + shown + " call" + (shown == 1 ? "" : "s"));
        if (shown == 0) {
            TextView empty = new TextView(this);
            empty.setText("No calls in this view. Tap \"+ Log\" or \"Import Device Call Log\".");
            empty.setTextColor(0xff8b949e);
            empty.setTextSize(13.5f);
            empty.setPadding(dp(4), dp(16), dp(4), dp(16));
            listBox.addView(empty);
        }
    }
}
