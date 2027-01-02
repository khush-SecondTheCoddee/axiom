package dev.axiom.contacts;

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
import android.provider.ContactsContract;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_contacts_a64");
            System.loadLibrary("ax_contacts_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeValidLen(long digits);
    private native long nativeBucket(long ch);

    private static final int ACCENT = 0xfff472b6;
    private static final int REQ_CONTACTS = 301;
    private SharedPreferences prefs;
    private JSONArray contacts = new JSONArray();
    private EditText search;
    private LinearLayout listBox;
    private TextView stats;

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill); d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

    private void load() {
        try { contacts = new JSONArray(prefs.getString("contacts", "[]")); }
        catch (Exception ignored) { contacts = new JSONArray(); }
    }
    private void save() { prefs.edit().putString("contacts", contacts.toString()).apply(); }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences("ax_contacts", MODE_PRIVATE);
        load();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(14), dp(36), dp(14), dp(16));

        LinearLayout hdr = new LinearLayout(this);
        hdr.setOrientation(LinearLayout.HORIZONTAL);
        hdr.setGravity(Gravity.CENTER_VERTICAL);
        TextView title = new TextView(this);
        title.setText("Axiom Contacts");
        title.setTextColor(0xffe6edf3); title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        title.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button addBtn = new Button(this);
        addBtn.setText("+ Add"); addBtn.setAllCaps(false); addBtn.setTextColor(0xff0d1117);
        addBtn.setBackground(box(ACCENT, 0, 8));
        addBtn.setOnClickListener(v -> editContact(-1));
        hdr.addView(title); hdr.addView(addBtn);
        root.addView(hdr);

        stats = new TextView(this);
        stats.setTextColor(0xff3fb950); stats.setTextSize(11.5f); stats.setTypeface(Typeface.MONOSPACE);
        stats.setPadding(0, dp(2), 0, dp(8));
        root.addView(stats);

        search = new EditText(this);
        search.setHint("Search name or phone...");
        search.setTextColor(Color.WHITE); search.setHintTextColor(0xff8b949e);
        search.setSingleLine(true);
        search.setBackground(box(0xff161b22, 0xff30363d, 10));
        search.setPadding(dp(12), dp(8), dp(12), dp(8));
        search.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {}
            public void onTextChanged(CharSequence s, int st, int b, int c) { render(); }
            public void afterTextChanged(Editable e) {}
        });
        root.addView(search);

        Button imp = new Button(this);
        imp.setText("Import Phone Contacts"); imp.setAllCaps(false); imp.setTextColor(ACCENT);
        imp.setBackground(box(0xff161b22, ACCENT, 8));
        LinearLayout.LayoutParams ilp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        ilp.topMargin = dp(8); ilp.bottomMargin = dp(8); imp.setLayoutParams(ilp);
        imp.setOnClickListener(v -> {
            if (checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[]{Manifest.permission.READ_CONTACTS}, REQ_CONTACTS);
            } else importFromDevice();
        });
        root.addView(imp);

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this); listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox); root.addView(scroll);

        setContentView(root);
        render();
    }

    @Override
    public void onRequestPermissionsResult(int req, String[] perms, int[] res) {
        super.onRequestPermissionsResult(req, perms, res);
        if (req == REQ_CONTACTS && res.length > 0 && res[0] == PackageManager.PERMISSION_GRANTED) importFromDevice();
    }

    private void importFromDevice() {
        try (Cursor c = getContentResolver().query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                new String[]{ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER},
                null, null, ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME + " ASC")) {
            int added = 0;
            while (c != null && c.moveToNext() && added < 100) {
                String nm = c.getString(0), num = c.getString(1);
                if (nm == null || num == null) continue;
                JSONObject o = new JSONObject();
                o.put("name", nm); o.put("phone", num); o.put("email", "");
                contacts.put(o); added++;
            }
            save();
        } catch (Exception ignored) {}
        render();
    }

    private void editContact(final int idx) {
        String n0 = "", p0 = "", e0 = "";
        if (idx >= 0) try {
            JSONObject o = contacts.getJSONObject(idx);
            n0 = o.optString("name"); p0 = o.optString("phone"); e0 = o.optString("email");
        } catch (Exception ignored) {}
        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL); form.setPadding(dp(16), dp(12), dp(16), dp(4));
        EditText ni = new EditText(this); ni.setHint("Full Name"); ni.setText(n0); ni.setTextColor(Color.WHITE); ni.setHintTextColor(0xff8b949e);
        EditText pi = new EditText(this); pi.setHint("Phone"); pi.setText(p0); pi.setTextColor(Color.WHITE); pi.setHintTextColor(0xff8b949e);
        EditText ei = new EditText(this); ei.setHint("Email (optional)"); ei.setText(e0); ei.setTextColor(Color.WHITE); ei.setHintTextColor(0xff8b949e);
        form.addView(ni); form.addView(pi); form.addView(ei);

        AlertDialog.Builder b = new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
                .setTitle(idx < 0 ? "Add Contact" : "Edit Contact").setView(form)
                .setPositiveButton("Save", (d, w) -> {
                    String n = ni.getText().toString().trim(), p = pi.getText().toString().trim(), e = ei.getText().toString().trim();
                    if (n.isEmpty() || p.isEmpty()) return;
                    try {
                        JSONObject o = new JSONObject(); o.put("name", n); o.put("phone", p); o.put("email", e);
                        if (idx < 0) contacts.put(o); else contacts.put(idx, o);
                        save(); render();
                    } catch (Exception ignored) {}
                }).setNegativeButton("Cancel", null);
        if (idx >= 0) {
            b.setNeutralButton("Delete", (d, w) -> {
                JSONArray next = new JSONArray();
                for (int i = 0; i < contacts.length(); i++) if (i != idx) try { next.put(contacts.get(i)); } catch (Exception ignored) {}
                contacts = next; save(); render();
            });
        }
        b.show();
    }

    private void render() {
        String q = search.getText().toString().trim().toLowerCase();
        listBox.removeAllViews();
        int shown = 0;
        for (int i = 0; i < contacts.length(); i++) {
            final int idx = i;
            JSONObject o;
            try { o = contacts.getJSONObject(i); } catch (Exception e) { continue; }
            String nm = o.optString("name"), ph = o.optString("phone"), em = o.optString("email");
            if (!q.isEmpty() && !nm.toLowerCase().contains(q) && !ph.toLowerCase().contains(q)) continue;
            shown++;
            String digitsOnly = ph.replaceAll("[^0-9]", "");
            boolean valid = nativeReady ? (nativeValidLen(digitsOnly.length()) == 1) : (digitsOnly.length() >= 7 && digitsOnly.length() <= 15);
            int ch = nm.isEmpty() ? 65 : Character.toUpperCase(nm.charAt(0));
            long bkt = nativeReady ? nativeBucket(ch) : 0;

            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL); row.setGravity(Gravity.CENTER_VERTICAL);
            row.setBackground(box(0xff161b22, 0xff30363d, 10));
            row.setPadding(dp(12), dp(10), dp(8), dp(10));
            LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            rlp.bottomMargin = dp(8); row.setLayoutParams(rlp);
            row.setOnClickListener(v -> editContact(idx));

            LinearLayout meta = new LinearLayout(this); meta.setOrientation(LinearLayout.VERTICAL);
            meta.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            TextView tv1 = new TextView(this); tv1.setText(nm); tv1.setTextColor(0xffe6edf3); tv1.setTextSize(15.5f); tv1.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            TextView tv2 = new TextView(this); tv2.setText(ph + (valid ? " ✓" : " ?") + " • G" + bkt + (em.isEmpty() ? "" : " • " + em));
            tv2.setTextColor(valid ? 0xff8b949e : 0xfff59e0b); tv2.setTextSize(12f); tv2.setTypeface(Typeface.MONOSPACE);
            meta.addView(tv1); meta.addView(tv2);

            Button call = mini("Call", ACCENT);
            call.setOnClickListener(v -> { try { startActivity(new Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + ph))); } catch (Exception ignored) {} });
            Button sms = mini("SMS", 0xff58a6ff);
            sms.setOnClickListener(v -> { try { startActivity(new Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + ph))); } catch (Exception ignored) {} });
            row.addView(meta); row.addView(call); row.addView(sms);
            listBox.addView(row);
        }
        stats.setText((nativeReady ? "ARM64 LIVE (v" + nativeVersion() + ")" : "JAVA") + " • " + shown + " contacts");
    }

    private Button mini(String t, int col) {
        Button b = new Button(this);
        b.setText(t); b.setAllCaps(false); b.setTextSize(11.5f); b.setTextColor(0xff0d1117);
        b.setBackground(box(col, 0, 7)); b.setPadding(dp(8), dp(4), dp(8), dp(4));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(34));
        lp.leftMargin = dp(4); b.setLayoutParams(lp);
        return b;
    }
}
