package dev.axiom.notes;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.graphics.Typeface;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import org.json.JSONArray;
import org.json.JSONObject;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_notes_a64");
            System.loadLibrary("ax_notes_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeReadMins(long words);
    private native long nativeDigest(long chars, long words, long lines);

    private static final int ACCENT = 0xfff59e0b;
    private static final int[] TAG_COLORS = {0xfff59e0b, 0xff58a6ff, 0xff34d399, 0xfff472b6, 0xffa78bfa};
    private AxiomUi ui;
    private JSONArray notes = new JSONArray();
    private LinearLayout listBox;
    private EditText searchBox;
    private TextView statsTxt;
    private boolean pinnedOnly = false;

    private File storeFile() { return new File(getFilesDir(), "notes.json"); }

    private void loadNotes() {
        try {
            File f = storeFile();
            if (!f.exists()) return;
            byte[] data = new byte[(int) f.length()];
            try (FileInputStream in = new FileInputStream(f)) { in.read(data); }
            notes = new JSONArray(new String(data, StandardCharsets.UTF_8));
        } catch (Exception ignored) { notes = new JSONArray(); }
    }

    private void saveNotes() {
        try (FileOutputStream out = new FileOutputStream(storeFile())) {
            out.write(notes.toString().getBytes(StandardCharsets.UTF_8));
        } catch (Exception ignored) {}
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        loadNotes();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 14, 12, 12);

        root.addView(ui.header("N", "Axiom Notes",
                nativeReady ? "ARM64 v" + nativeVersion() + " • Local JSON" : "Local JSON", nativeReady));

        LinearLayout ctrl = new LinearLayout(this);
        ctrl.setOrientation(LinearLayout.HORIZONTAL);
        ctrl.setGravity(Gravity.CENTER_VERTICAL);
        searchBox = new EditText(this);
        searchBox.setHint("Search notes...");
        searchBox.setTextColor(ui.text); searchBox.setHintTextColor(ui.textDim);
        searchBox.setSingleLine(true);
        searchBox.setBackground(ui.round(ui.surface, ui.border, 12));
        searchBox.setPadding(ui.dp(12), ui.dp(9), ui.dp(12), ui.dp(9));
        searchBox.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        searchBox.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {}
            public void onTextChanged(CharSequence s, int st, int b, int c) { render(); }
            public void afterTextChanged(Editable e) {}
        });
        Button newBtn = ui.primaryBtn("+ New");
        LinearLayout.LayoutParams nlp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(42));
        nlp.leftMargin = ui.dp(8); newBtn.setLayoutParams(nlp);
        newBtn.setOnClickListener(v -> editNote(-1));
        ctrl.addView(searchBox); ctrl.addView(newBtn);
        root.addView(ctrl, ui.matchWrap(0, 8));

        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        statsTxt = new TextView(this);
        statsTxt.setTextColor(ui.textDim); statsTxt.setTextSize(11.5f); statsTxt.setTypeface(Typeface.MONOSPACE);
        statsTxt.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button pinTab = ui.chipBtn("★ Pinned", false);
        pinTab.setOnClickListener(v -> {
            pinnedOnly = !pinnedOnly;
            pinTab.setTextColor(pinnedOnly ? ui.onAccent : ui.textDim);
            pinTab.setBackground(ui.ripple(pinnedOnly ? ui.accent : ui.surface, pinnedOnly ? 0 : ui.border, 99));
            render();
        });
        bar.addView(statsTxt); bar.addView(pinTab);
        root.addView(bar, ui.matchWrap(0, 8));

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this); listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox); root.addView(scroll);

        setContentView(root);
        render();
    }

    private void editNote(final int idx) {
        String initT = "", initB = "";
        boolean initPin = false;
        int initCol = 0;
        if (idx >= 0) {
            try {
                JSONObject o = notes.getJSONObject(idx);
                initT = o.optString("title"); initB = o.optString("body");
                initPin = o.optBoolean("pin", false); initCol = o.optInt("col", 0);
            } catch (Exception ignored) {}
        }
        final boolean[] pin = {initPin};
        final int[] col = {initCol};
        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL); form.setPadding(ui.dp(16), ui.dp(12), ui.dp(16), dp(6));
        EditText tIn = new EditText(this); tIn.setHint("Title"); tIn.setText(initT);
        tIn.setTextColor(ui.text); tIn.setHintTextColor(ui.textDim);
        EditText bIn = new EditText(this); bIn.setHint("Write your note..."); bIn.setText(initB);
        bIn.setTextColor(ui.text); bIn.setHintTextColor(ui.textDim);
        bIn.setMinLines(6); bIn.setGravity(Gravity.TOP);

        LinearLayout opts = new LinearLayout(this);
        opts.setOrientation(LinearLayout.HORIZONTAL); opts.setPadding(0, ui.dp(8), 0, 0);
        Button pBtn = ui.chipBtn(pin[0] ? "★ Pinned" : "☆ Pin", pin[0]);
        pBtn.setOnClickListener(v -> {
            pin[0] = !pin[0];
            pBtn.setText(pin[0] ? "★ Pinned" : "☆ Pin");
            pBtn.setTextColor(pin[0] ? ui.onAccent : ui.textDim);
            pBtn.setBackground(ui.ripple(pin[0] ? ui.accent : ui.surface, pin[0] ? 0 : ui.border, 99));
        });
        Button cBtn = ui.chipBtn("Tag Color", false);
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        clp.leftMargin = ui.dp(8); cBtn.setLayoutParams(clp);
        cBtn.setTextColor(TAG_COLORS[col[0] % TAG_COLORS.length]);
        cBtn.setOnClickListener(v -> {
            col[0] = (col[0] + 1) % TAG_COLORS.length;
            cBtn.setTextColor(TAG_COLORS[col[0]]);
        });
        opts.addView(pBtn); opts.addView(cBtn);
        form.addView(tIn); form.addView(bIn); form.addView(opts);

        AlertDialog.Builder dlg = new AlertDialog.Builder(this,
                ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
                .setTitle(idx < 0 ? "New Note" : "Edit Note").setView(form)
                .setPositiveButton("Save", (d, w) -> {
                    String t = tIn.getText().toString().trim(), b = bIn.getText().toString();
                    if (t.isEmpty() && b.trim().isEmpty()) return;
                    if (t.isEmpty()) t = "Untitled";
                    try {
                        JSONObject o = new JSONObject();
                        o.put("title", t); o.put("body", b); o.put("pin", pin[0]);
                        o.put("col", col[0]); o.put("ts", System.currentTimeMillis());
                        if (idx < 0) notes.put(o); else notes.put(idx, o);
                        saveNotes(); render();
                    } catch (Exception ignored) {}
                }).setNegativeButton("Cancel", null);
        if (idx >= 0) {
            dlg.setNeutralButton("Delete", (d, w) -> {
                JSONArray next = new JSONArray();
                for (int i = 0; i < notes.length(); i++) if (i != idx) try { next.put(notes.get(i)); } catch (Exception ignored) {}
                notes = next; saveNotes(); render();
            });
        }
        dlg.show();
    }

    private int dp(int v) { return ui.dp(v); }

    private void addCard(int idx, JSONObject o) {
        String t = o.optString("title"), b = o.optString("body");
        boolean isPin = o.optBoolean("pin", false);
        int tagCol = TAG_COLORS[o.optInt("col", 0) % TAG_COLORS.length];
        int chars = b.length();
        int words = b.trim().isEmpty() ? 0 : b.trim().split("\\s+").length;
        int lines = b.isEmpty() ? 0 : b.split("\n", -1).length;
        long rm = nativeReady ? nativeReadMins(words) : ((words + 199) / 200);
        long dig = nativeReady ? nativeDigest(chars, words, lines) : (chars * 31L);

        LinearLayout card = ui.card(14);
        card.setBackground(ui.round(ui.surface, isPin ? tagCol : ui.border, 16));
        card.setOnClickListener(v -> editNote(idx));

        LinearLayout top = new LinearLayout(this);
        top.setOrientation(LinearLayout.HORIZONTAL); top.setGravity(Gravity.CENTER_VERTICAL);
        TextView tvT = new TextView(this);
        tvT.setText((isPin ? "★ " : "") + t);
        tvT.setTextColor(ui.text); tvT.setTextSize(16f);
        tvT.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        tvT.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        top.addView(tvT);
        top.addView(ui.pill("#" + dig, tagCol));

        TextView tvB = new TextView(this);
        tvB.setText(b.length() > 160 ? b.substring(0, 160) + "…" : b);
        tvB.setTextColor(ui.textDim); tvB.setTextSize(13.5f);
        tvB.setPadding(0, dp(6), 0, dp(8));

        LinearLayout foot = new LinearLayout(this);
        foot.setOrientation(LinearLayout.HORIZONTAL); foot.setGravity(Gravity.CENTER_VERTICAL);
        TextView meta = new TextView(this);
        meta.setText(words + " words • " + lines + " lines • " + rm + "m read");
        meta.setTextColor(ui.textDim); meta.setTextSize(11f); meta.setTypeface(Typeface.MONOSPACE);
        meta.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button cp = ui.secondaryBtn("Copy", ui.text);
        cp.setTextSize(11f); cp.setPadding(dp(10), dp(2), dp(10), dp(2));
        cp.setOnClickListener(v -> {
            ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
            if (cm != null) { cm.setPrimaryClip(ClipData.newPlainText(t, b)); ui.toast("Copied"); }
        });
        Button share = ui.secondaryBtn("Share", tagCol);
        share.setTextSize(11f); share.setPadding(dp(10), dp(2), dp(10), dp(2));
        LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, dp(32));
        slp.leftMargin = dp(6); share.setLayoutParams(slp);
        share.setOnClickListener(v -> {
            Intent si = new Intent(Intent.ACTION_SEND);
            si.setType("text/plain"); si.putExtra(Intent.EXTRA_SUBJECT, t);
            si.putExtra(Intent.EXTRA_TEXT, t + "\n\n" + b);
            startActivity(Intent.createChooser(si, "Share note"));
        });
        foot.addView(meta); foot.addView(cp); foot.addView(share);
        card.addView(top); card.addView(tvB); card.addView(foot);
        listBox.addView(card, ui.matchWrap(0, 8));
    }

    private void render() {
        String q = searchBox.getText().toString().trim().toLowerCase();
        listBox.removeAllViews();
        int shown = 0;
        // Two passes: pinned first, then regular
        for (int pass = 0; pass < 2; pass++) {
            boolean wantPin = (pass == 0);
            if (pinnedOnly && !wantPin) continue;
            for (int i = notes.length() - 1; i >= 0; i--) {
                JSONObject o;
                try { o = notes.getJSONObject(i); } catch (Exception e) { continue; }
                if (o.optBoolean("pin", false) != wantPin) continue;
                String t = o.optString("title"), b = o.optString("body");
                if (!q.isEmpty() && !t.toLowerCase().contains(q) && !b.toLowerCase().contains(q)) continue;
                shown++;
                addCard(i, o);
            }
        }
        statsTxt.setText(shown + " / " + notes.length() + " notes");
        if (shown == 0) {
            LinearLayout emp = ui.card(20);
            TextView tv = new TextView(this);
            tv.setText("No notes yet. Tap \"+ New\" to write one.");
            tv.setTextColor(ui.textDim); tv.setGravity(Gravity.CENTER);
            emp.addView(tv); listBox.addView(emp, ui.matchWrap(6, 0));
        }
    }
}
