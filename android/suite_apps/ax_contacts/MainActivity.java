package dev.axiom.contacts;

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
import android.provider.ContactsContract;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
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
    private AxiomUi ui;
    private SharedPreferences prefs;
    private JSONArray contacts = new JSONArray();
    private EditText search;
    private LinearLayout listBox, filterBar;
    private TextView stats;
    private int bucketFilter = -1; // -1=All, 0..3 = A-F/G-M/N-S/T-Z

    private void load() { try { contacts = new JSONArray(prefs.getString("contacts", "[]")); } catch (Exception ignored) { contacts = new JSONArray(); } }
    private void save() { prefs.edit().putString("contacts", contacts.toString()).apply(); }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        prefs = getSharedPreferences("ax_contacts", MODE_PRIVATE);
        load();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 14, 12, 12);

        root.addView(ui.header("P", "Axiom Contacts",
                nativeReady ? "ARM64 v" + nativeVersion() + " • vCard Sync" : "vCard Sync", nativeReady));

        LinearLayout top = new LinearLayout(this); top.setOrientation(LinearLayout.HORIZONTAL);
        search = new EditText(this); search.setHint("Search name or phone..."); search.setSingleLine(true);
        search.setTextColor(ui.text); search.setHintTextColor(ui.textDim);
        search.setBackground(ui.round(ui.surface, ui.border, 12));
        search.setPadding(ui.dp(12), ui.dp(9), ui.dp(12), ui.dp(9));
        search.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        search.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {}
            public void onTextChanged(CharSequence s, int st, int b, int c) { render(); }
            public void afterTextChanged(Editable e) {}
        });
        Button addBtn = ui.primaryBtn("+ Add");
        LinearLayout.LayoutParams alp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(42));
        alp.leftMargin = ui.dp(8); addBtn.setLayoutParams(alp);
        addBtn.setOnClickListener(v -> editContact(-1));
        top.addView(search); top.addView(addBtn);
        root.addView(top, ui.matchWrap(0, 8));

        LinearLayout act = new LinearLayout(this); act.setOrientation(LinearLayout.HORIZONTAL);
        Button imp = ui.secondaryBtn("Import Device", ui.accent);
        imp.setLayoutParams(new LinearLayout.LayoutParams(0, ui.dp(36), 1f));
        imp.setOnClickListener(v -> {
            if (checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED)
                requestPermissions(new String[]{Manifest.permission.READ_CONTACTS}, REQ_CONTACTS);
            else importFromDevice();
        });
        Button vcf = ui.secondaryBtn("Export .vcf", ui.ok);
        LinearLayout.LayoutParams vlp = new LinearLayout.LayoutParams(0, ui.dp(36), 1f);
        vlp.leftMargin = ui.dp(6); vcf.setLayoutParams(vlp);
        vcf.setOnClickListener(v -> exportVcard());
        act.addView(imp); act.addView(vcf);
        root.addView(act, ui.matchWrap(0, 8));

        filterBar = new LinearLayout(this); filterBar.setOrientation(LinearLayout.HORIZONTAL);
        root.addView(filterBar, ui.matchWrap(0, 6));

        stats = new TextView(this); stats.setTextColor(ui.textDim); stats.setTextSize(11.5f); stats.setTypeface(Typeface.MONOSPACE);
        root.addView(stats, ui.matchWrap(0, 6));

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this); listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox); root.addView(scroll);

        setContentView(root);
        render();
    }

    private void exportVcard() {
        if (contacts.length() == 0) { ui.toast("No contacts to export"); return; }
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < contacts.length(); i++) {
            try {
                JSONObject o = contacts.getJSONObject(i);
                sb.append("BEGIN:VCARD\nVERSION:3.0\nFN:").append(o.optString("name"))
                        .append("\nTEL:").append(o.optString("phone"));
                String em = o.optString("email");
                if (!em.isEmpty()) sb.append("\nEMAIL:").append(em);
                sb.append("\nEND:VCARD\n");
            } catch (Exception ignored) {}
        }
        Intent s = new Intent(Intent.ACTION_SEND);
        s.setType("text/vcard"); s.putExtra(Intent.EXTRA_TEXT, sb.toString());
        startActivity(Intent.createChooser(s, "Export Contacts (.vcf)"));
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
                JSONObject o = new JSONObject(); o.put("name", nm); o.put("phone", num); o.put("email", "");
                contacts.put(o); added++;
            }
            save(); ui.toast("Imported " + added + " contacts");
        } catch (Exception ignored) {}
        render();
    }

    private void editContact(final int idx) {
        String n0 = "", p0 = "", e0 = "";
        if (idx >= 0) try { JSONObject o = contacts.getJSONObject(idx); n0 = o.optString("name"); p0 = o.optString("phone"); e0 = o.optString("email"); } catch (Exception ignored) {}
        LinearLayout form = new LinearLayout(this); form.setOrientation(LinearLayout.VERTICAL); form.setPadding(ui.dp(18), ui.dp(12), ui.dp(18), ui.dp(4));
        EditText ni = new EditText(this); ni.setHint("Full Name"); ni.setText(n0); ni.setTextColor(ui.text); ni.setHintTextColor(ui.textDim);
        EditText pi = new EditText(this); pi.setHint("Phone"); pi.setText(p0); pi.setTextColor(ui.text); pi.setHintTextColor(ui.textDim);
        EditText ei = new EditText(this); ei.setHint("Email (optional)"); ei.setText(e0); ei.setTextColor(ui.text); ei.setHintTextColor(ui.textDim);
        form.addView(ni); form.addView(pi); form.addView(ei);
        AlertDialog.Builder b = new AlertDialog.Builder(this,
                ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
                .setTitle(idx < 0 ? "Add Contact" : "Edit Contact").setView(form)
                .setPositiveButton("Save", (d, w) -> {
                    String n = ni.getText().toString().trim(), p = pi.getText().toString().trim(), e = ei.getText().toString().trim();
                    if (n.isEmpty() || p.isEmpty()) return;
                    try { JSONObject o = new JSONObject(); o.put("name", n); o.put("phone", p); o.put("email", e); if (idx < 0) contacts.put(o); else contacts.put(idx, o); save(); render(); } catch (Exception ignored) {}
                }).setNegativeButton("Cancel", null);
        if (idx >= 0) b.setNeutralButton("Delete", (d, w) -> {
            JSONArray next = new JSONArray();
            for (int i = 0; i < contacts.length(); i++) if (i != idx) try { next.put(contacts.get(i)); } catch (Exception ignored) {}
            contacts = next; save(); render();
        });
        b.show();
    }

    private void render() {
        filterBar.removeAllViews();
        String[] labels = {"All", "A–F", "G–M", "N–S", "T–Z"};
        for (int i = 0; i < labels.length; i++) {
            final int bf = i - 1;
            Button b = ui.chipBtn(labels[i], bucketFilter == bf);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, ui.dp(32), 1f);
            lp.setMargins(ui.dp(2), 0, ui.dp(2), 0); b.setLayoutParams(lp);
            b.setOnClickListener(v -> { bucketFilter = bf; render(); });
            filterBar.addView(b);
        }
        String q = search.getText().toString().trim().toLowerCase();
        listBox.removeAllViews();
        int shown = 0;
        for (int i = 0; i < contacts.length(); i++) {
            final int idx = i;
            JSONObject o; try { o = contacts.getJSONObject(i); } catch (Exception e) { continue; }
            String nm = o.optString("name"), ph = o.optString("phone"), em = o.optString("email");
            int ch = nm.isEmpty() ? 65 : Character.toUpperCase(nm.charAt(0));
            long bkt = nativeReady ? nativeBucket(ch) : 0;
            if (bucketFilter >= 0 && bkt != bucketFilter) continue;
            if (!q.isEmpty() && !nm.toLowerCase().contains(q) && !ph.toLowerCase().contains(q)) continue;
            shown++;
            String digitsOnly = ph.replaceAll("[^0-9]", "");
            boolean valid = nativeReady ? (nativeValidLen(digitsOnly.length()) == 1) : (digitsOnly.length() >= 7 && digitsOnly.length() <= 15);

            LinearLayout card = ui.card(12);
            LinearLayout row = new LinearLayout(this); row.setOrientation(LinearLayout.HORIZONTAL); row.setGravity(Gravity.CENTER_VERTICAL);
            LinearLayout meta = new LinearLayout(this); meta.setOrientation(LinearLayout.VERTICAL);
            meta.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            TextView tv1 = new TextView(this); tv1.setText(nm); tv1.setTextColor(ui.text); tv1.setTextSize(15.5f); tv1.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            TextView tv2 = new TextView(this); tv2.setText(ph + (valid ? " ✓" : " ?") + (em.isEmpty() ? "" : "\n" + em));
            tv2.setTextColor(valid ? ui.textDim : ui.warn); tv2.setTextSize(12f); tv2.setTypeface(Typeface.MONOSPACE);
            meta.addView(tv1); meta.addView(tv2);
            Button call = ui.secondaryBtn("Call", ui.ok); call.setPadding(ui.dp(10), ui.dp(4), ui.dp(10), ui.dp(4));
            call.setOnClickListener(v -> { try { startActivity(new Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + ph))); } catch (Exception ignored) {} });
            Button sms = ui.secondaryBtn("SMS", ui.accent); sms.setPadding(ui.dp(10), ui.dp(4), ui.dp(10), ui.dp(4));
            LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(34));
            slp.leftMargin = ui.dp(4); sms.setLayoutParams(slp);
            sms.setOnClickListener(v -> { try { startActivity(new Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + ph))); } catch (Exception ignored) {} });
            row.addView(meta); row.addView(call); row.addView(sms);
            card.addView(row); card.setOnClickListener(v -> editContact(idx));
            listBox.addView(card, ui.matchWrap(0, 8));
        }
        stats.setText(shown + " / " + contacts.length() + " contacts");
    }
}
