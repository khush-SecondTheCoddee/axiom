package dev.axiom.notes;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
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
    private JSONArray notes = new JSONArray();
    private LinearLayout listBox;
    private EditText searchBox;
    private TextView statsTxt;

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill); d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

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
        loadNotes();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(14), dp(36), dp(14), dp(16));

        LinearLayout hdr = new LinearLayout(this);
        hdr.setOrientation(LinearLayout.HORIZONTAL);
        hdr.setGravity(Gravity.CENTER_VERTICAL);
        TextView title = new TextView(this);
        title.setText("Axiom Notes");
        title.setTextColor(0xffe6edf3);
        title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        title.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button newBtn = new Button(this);
        newBtn.setText("+ New Note");
        newBtn.setAllCaps(false);
        newBtn.setTextColor(0xff0d1117);
        newBtn.setBackground(box(ACCENT, 0, 8));
        newBtn.setOnClickListener(v -> editNote(-1));
        hdr.addView(title); hdr.addView(newBtn);
        root.addView(hdr);

        statsTxt = new TextView(this);
        statsTxt.setTextColor(0xff3fb950);
        statsTxt.setTextSize(11.5f);
        statsTxt.setTypeface(Typeface.MONOSPACE);
        statsTxt.setPadding(0, dp(2), 0, dp(10));
        root.addView(statsTxt);

        searchBox = new EditText(this);
        searchBox.setHint("Search notes...");
        searchBox.setTextColor(0xffe6edf3);
        searchBox.setHintTextColor(0xff8b949e);
        searchBox.setSingleLine(true);
        searchBox.setBackground(box(0xff161b22, 0xff30363d, 10));
        searchBox.setPadding(dp(12), dp(8), dp(12), dp(8));
        searchBox.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {}
            public void onTextChanged(CharSequence s, int st, int b, int c) { render(); }
            public void afterTextChanged(Editable e) {}
        });
        root.addView(searchBox);

        ScrollView scroll = new ScrollView(this);
        LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f);
        slp.topMargin = dp(10);
        scroll.setLayoutParams(slp);
        listBox = new LinearLayout(this);
        listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox);
        root.addView(scroll);

        setContentView(root);
        render();
    }

    private void editNote(final int idx) {
        String initT = "", initB = "";
        if (idx >= 0) {
            try {
                JSONObject o = notes.getJSONObject(idx);
                initT = o.optString("title"); initB = o.optString("body");
            } catch (Exception ignored) {}
        }
        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        form.setPadding(dp(16), dp(12), dp(16), dp(6));
        EditText tIn = new EditText(this); tIn.setHint("Title"); tIn.setText(initT); tIn.setTextColor(Color.WHITE); tIn.setHintTextColor(0xff8b949e);
        EditText bIn = new EditText(this); bIn.setHint("Write note..."); bIn.setText(initB); bIn.setTextColor(Color.WHITE); bIn.setHintTextColor(0xff8b949e);
        bIn.setMinLines(6); bIn.setGravity(Gravity.TOP);
        form.addView(tIn); form.addView(bIn);

        AlertDialog.Builder dlg = new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
                .setTitle(idx < 0 ? "New Note" : "Edit Note")
                .setView(form)
                .setPositiveButton("Save", (d, w) -> {
                    String t = tIn.getText().toString().trim();
                    String b = bIn.getText().toString();
                    if (t.isEmpty() && b.trim().isEmpty()) return;
                    if (t.isEmpty()) t = "Untitled";
                    try {
                        JSONObject o = new JSONObject();
                        o.put("title", t); o.put("body", b); o.put("ts", System.currentTimeMillis());
                        if (idx < 0) notes.put(o); else notes.put(idx, o);
                        saveNotes(); render();
                    } catch (Exception ignored) {}
                })
                .setNegativeButton("Cancel", null);
        if (idx >= 0) {
            dlg.setNeutralButton("Delete", (d, w) -> {
                JSONArray next = new JSONArray();
                for (int i = 0; i < notes.length(); i++) {
                    if (i != idx) { try { next.put(notes.get(i)); } catch (Exception ignored) {} }
                }
                notes = next; saveNotes(); render();
            });
        }
        dlg.show();
    }

    private void render() {
        String q = searchBox.getText().toString().trim().toLowerCase();
        listBox.removeAllViews();
        int shown = 0;
        for (int i = notes.length() - 1; i >= 0; i--) {
            final int idx = i;
            JSONObject o;
            try { o = notes.getJSONObject(i); } catch (Exception e) { continue; }
            String t = o.optString("title"), b = o.optString("body");
            if (!q.isEmpty() && !t.toLowerCase().contains(q) && !b.toLowerCase().contains(q)) continue;
            shown++;
            int chars = b.length();
            int words = b.trim().isEmpty() ? 0 : b.trim().split("\\s+").length;
            int lines = b.isEmpty() ? 0 : b.split("\n", -1).length;
            long rm = nativeReady ? nativeReadMins(words) : ((words + 199) / 200);
            long dig = nativeReady ? nativeDigest(chars, words, lines) : (chars * 31L);

            LinearLayout card = new LinearLayout(this);
            card.setOrientation(LinearLayout.VERTICAL);
            card.setBackground(box(0xff161b22, 0xff30363d, 12));
            card.setPadding(dp(12), dp(10), dp(12), dp(10));
            LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            clp.bottomMargin = dp(8); card.setLayoutParams(clp);
            card.setOnClickListener(v -> editNote(idx));

            TextView tvT = new TextView(this);
            tvT.setText(t); tvT.setTextColor(0xffe6edf3); tvT.setTextSize(16f);
            tvT.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            TextView tvB = new TextView(this);
            tvB.setText(b.length() > 140 ? b.substring(0, 140) + "…" : b);
            tvB.setTextColor(0xffc9d1d9); tvB.setTextSize(13.5f);
            tvB.setPadding(0, dp(3), 0, dp(5));

            LinearLayout foot = new LinearLayout(this);
            foot.setOrientation(LinearLayout.HORIZONTAL);
            foot.setGravity(Gravity.CENTER_VERTICAL);
            TextView meta = new TextView(this);
            meta.setText(words + "w • " + rm + "m read • tag #" + dig);
            meta.setTextColor(0xff8b949e); meta.setTextSize(11f); meta.setTypeface(Typeface.MONOSPACE);
            meta.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            Button share = new Button(this);
            share.setText("Share"); share.setAllCaps(false); share.setTextSize(11f);
            share.setTextColor(ACCENT); share.setBackground(box(0xff21262d, 0xff30363d, 6));
            share.setPadding(dp(8), dp(2), dp(8), dp(2));
            share.setOnClickListener(v -> {
                Intent si = new Intent(Intent.ACTION_SEND);
                si.setType("text/plain");
                si.putExtra(Intent.EXTRA_SUBJECT, t);
                si.putExtra(Intent.EXTRA_TEXT, t + "\n\n" + b);
                startActivity(Intent.createChooser(si, "Share note"));
            });
            foot.addView(meta); foot.addView(share);
            card.addView(tvT); card.addView(tvB); card.addView(foot);
            listBox.addView(card);
        }
        statsTxt.setText((nativeReady ? "ARM64 LIVE (v" + nativeVersion() + ")" : "JAVA FALLBACK")
                + " • " + shown + "/" + notes.length() + " notes • local JSON");
        if (shown == 0) {
            TextView emp = new TextView(this);
            emp.setText("No notes yet. Tap \"+ New Note\" to start writing.");
            emp.setTextColor(0xff8b949e); emp.setTextSize(13.5f);
            emp.setPadding(dp(4), dp(18), dp(4), dp(18));
            listBox.addView(emp);
        }
    }
}
