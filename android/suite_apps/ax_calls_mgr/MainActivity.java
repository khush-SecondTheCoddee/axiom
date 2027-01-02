package dev.axiom.callsmgr;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.provider.CallLog;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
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
    private AxiomUi ui;
    private SharedPreferences prefs;
    private LinearLayout listBox, tabs;
    private TextView statusTxt;
    private int filterKind = 0;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        prefs = getSharedPreferences("ax_calls_mgr", MODE_PRIVATE);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 14, 12, 12);

        root.addView(ui.header("C", "Axiom Calls",
                nativeReady ? "ARM64 v" + nativeVersion() + " • Call Manager" : "Call Manager", nativeReady));

        LinearLayout stat = ui.card(12);
        statusTxt = new TextView(this); statusTxt.setTextColor(ui.text);
        statusTxt.setTextSize(12.5f); statusTxt.setTypeface(Typeface.MONOSPACE);
        stat.addView(statusTxt);
        root.addView(stat, ui.matchWrap(0, 8));

        tabs = new LinearLayout(this); tabs.setOrientation(LinearLayout.HORIZONTAL);
        root.addView(tabs, ui.matchWrap(0, 8));

        LinearLayout btns = new LinearLayout(this); btns.setOrientation(LinearLayout.HORIZONTAL);
        Button addBtn = ui.primaryBtn("+ Log Call");
        addBtn.setLayoutParams(new LinearLayout.LayoutParams(0, ui.dp(38), 1f));
        addBtn.setOnClickListener(v -> showAddDialog());
        Button impBtn = ui.secondaryBtn("Import Log", ui.accent);
        LinearLayout.LayoutParams ilp = new LinearLayout.LayoutParams(0, ui.dp(38), 1f);
        ilp.leftMargin = ui.dp(6); impBtn.setLayoutParams(ilp);
        impBtn.setOnClickListener(v -> {
            if (checkSelfPermission(Manifest.permission.READ_CALL_LOG) != PackageManager.PERMISSION_GRANTED)
                requestPermissions(new String[]{Manifest.permission.READ_CALL_LOG}, REQ_CALL_LOG);
            else render();
        });
        btns.addView(addBtn); btns.addView(impBtn);
        root.addView(btns, ui.matchWrap(0, 8));

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this); listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox); root.addView(scroll);

        setContentView(root);
        render();
    }

    @Override public void onRequestPermissionsResult(int req, String[] p, int[] r) { super.onRequestPermissionsResult(req, p, r); render(); }

    private static class CallItem {
        String name, number, time; int kind, dur;
        CallItem(String n, String num, int k, int d, String t) { name = n; number = num; kind = k; dur = d; time = t; }
    }

    private List<CallItem> loadAllCalls() {
        List<CallItem> out = new ArrayList<>();
        if (checkSelfPermission(Manifest.permission.READ_CALL_LOG) == PackageManager.PERMISSION_GRANTED) {
            try (Cursor c = getContentResolver().query(CallLog.Calls.CONTENT_URI,
                    new String[]{CallLog.Calls.CACHED_NAME, CallLog.Calls.NUMBER, CallLog.Calls.TYPE, CallLog.Calls.DURATION, CallLog.Calls.DATE},
                    null, null, CallLog.Calls.DATE + " DESC")) {
                SimpleDateFormat sdf = new SimpleDateFormat("MMM d, HH:mm", Locale.getDefault());
                int n = 0;
                while (c != null && c.moveToNext() && n < 50) {
                    String num = c.getString(1); String nm = c.getString(0);
                    if (nm == null || nm.isEmpty()) nm = num;
                    int t = c.getInt(2); int k = (t == CallLog.Calls.MISSED_TYPE) ? 3 : (t == CallLog.Calls.INCOMING_TYPE ? 1 : 2);
                    out.add(new CallItem(nm, num == null ? "" : num, k, c.getInt(3), sdf.format(new Date(c.getLong(4)))));
                    n++;
                }
            } catch (Exception ignored) {}
        }
        try {
            JSONArray arr = new JSONArray(prefs.getString("manual_calls", "[]"));
            for (int i = arr.length() - 1; i >= 0; i--) {
                JSONObject o = arr.getJSONObject(i);
                out.add(new CallItem(o.optString("name"), o.optString("num"), o.optInt("kind", 2), o.optInt("dur", 0), o.optString("time", "manual")));
            }
        } catch (Exception ignored) {}
        return out;
    }

    private void showAddDialog() {
        LinearLayout form = new LinearLayout(this); form.setOrientation(LinearLayout.VERTICAL); form.setPadding(ui.dp(18), ui.dp(12), ui.dp(18), ui.dp(4));
        EditText nm = new EditText(this); nm.setHint("Contact name"); nm.setTextColor(ui.text); nm.setHintTextColor(ui.textDim);
        EditText num = new EditText(this); num.setHint("Phone number"); num.setTextColor(ui.text); num.setHintTextColor(ui.textDim);
        EditText dur = new EditText(this); dur.setHint("Duration seconds (0 = missed)"); dur.setTextColor(ui.text); dur.setHintTextColor(ui.textDim);
        form.addView(nm); form.addView(num); form.addView(dur);
        new AlertDialog.Builder(this,
                ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
                .setTitle("Add Call Log").setView(form)
                .setPositiveButton("Save", (d, w) -> {
                    String sNum = num.getText().toString().trim(); if (sNum.isEmpty()) return;
                    String sName = nm.getText().toString().trim(); if (sName.isEmpty()) sName = sNum;
                    int sDur = 0; try { sDur = Integer.parseInt(dur.getText().toString().trim()); } catch (Exception ignored) {}
                    try {
                        JSONArray arr = new JSONArray(prefs.getString("manual_calls", "[]"));
                        JSONObject o = new JSONObject(); o.put("name", sName); o.put("num", sNum);
                        o.put("kind", sDur == 0 ? 3 : 2); o.put("dur", sDur);
                        o.put("time", new SimpleDateFormat("MMM d, HH:mm", Locale.getDefault()).format(new Date()));
                        arr.put(o); prefs.edit().putString("manual_calls", arr.toString()).apply();
                    } catch (Exception ignored) {}
                    render();
                }).setNegativeButton("Cancel", null).show();
    }

    private void render() {
        tabs.removeAllViews();
        int[] kinds = {0, 3, 1, 2}; String[] labels = {"All", "Missed", "In", "Out"};
        for (int i = 0; i < kinds.length; i++) {
            final int k = kinds[i];
            Button b = ui.chipBtn(labels[i], filterKind == k);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, ui.dp(34), 1f);
            lp.setMargins(ui.dp(2), 0, ui.dp(2), 0); b.setLayoutParams(lp);
            b.setOnClickListener(v -> { filterKind = k; render(); });
            tabs.addView(b);
        }
        List<CallItem> all = loadAllCalls();
        int shown = 0, missed = 0; long totalMins = 0;
        listBox.removeAllViews();
        for (CallItem it : all) {
            if (it.kind == 3) missed++;
            long billed = nativeReady ? nativeBilledMins(it.dur) : ((it.dur + 59) / 60);
            totalMins += billed;
            if (filterKind != 0 && it.kind != filterKind) continue;
            shown++;
            long prio = nativeReady ? nativePriority(it.kind, it.dur) : it.kind;
            String badge = it.kind == 3 ? "MISSED" : (it.kind == 1 ? "IN" : "OUT");
            int col = it.kind == 3 ? ui.danger : (it.kind == 1 ? ui.ok : 0xff58a6ff);

            LinearLayout card = ui.card(12);
            LinearLayout row = new LinearLayout(this); row.setOrientation(LinearLayout.HORIZONTAL); row.setGravity(Gravity.CENTER_VERTICAL);
            LinearLayout meta = new LinearLayout(this); meta.setOrientation(LinearLayout.VERTICAL);
            meta.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            TextView tv1 = new TextView(this); tv1.setText(it.name); tv1.setTextColor(ui.text);
            tv1.setTextSize(15f); tv1.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            TextView tv2 = new TextView(this); tv2.setText(it.number + " • " + it.time + " • " + billed + "m (P" + prio + ")");
            tv2.setTextColor(ui.textDim); tv2.setTextSize(11.5f); tv2.setTypeface(Typeface.MONOSPACE);
            meta.addView(tv1); meta.addView(tv2);
            TextView pill = ui.pill(badge, col);
            LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            plp.rightMargin = ui.dp(6); pill.setLayoutParams(plp);
            Button call = ui.secondaryBtn("Call", ui.ok); call.setPadding(ui.dp(10), ui.dp(4), ui.dp(10), ui.dp(4));
            call.setOnClickListener(v -> { try { startActivity(new Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + it.number))); } catch (Exception ignored) {} });
            row.addView(meta); row.addView(pill); row.addView(call);
            card.addView(row); listBox.addView(card, ui.matchWrap(0, 8));
        }
        statusTxt.setText(all.size() + " total • " + missed + " missed • " + totalMins + " billed min • showing " + shown);
    }
}
