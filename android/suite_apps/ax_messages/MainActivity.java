package dev.axiom.messages;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import org.json.JSONArray;
import org.json.JSONObject;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_messages_a64");
            System.loadLibrary("ax_messages_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeSegments(long chars, long isUnicode);
    private native long nativeRemaining(long chars, long isUnicode);

    private static final int ACCENT = 0xff22d3ee;
    private AxiomUi ui;
    private SharedPreferences prefs;
    private JSONArray history = new JSONArray();
    private EditText toBox, msgBox;
    private TextView segCounter;
    private LinearLayout listBox;

    private boolean hasUnicode(String s) {
        for (int i = 0; i < s.length(); i++) if (s.charAt(i) > 127) return true;
        return false;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        prefs = getSharedPreferences("ax_messages", MODE_PRIVATE);
        try { history = new JSONArray(prefs.getString("msgs", "[]")); } catch (Exception ignored) {}

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 14, 12, 12);

        root.addView(ui.header("M", "Axiom Messages",
                nativeReady ? "ARM64 v" + nativeVersion() + " • GSM-7 / UCS-2" : "GSM-7 / UCS-2", nativeReady));

        LinearLayout comp = ui.card(14);
        toBox = new EditText(this); toBox.setHint("Recipient phone number"); toBox.setSingleLine(true);
        toBox.setTextColor(ui.text); toBox.setHintTextColor(ui.textDim);
        toBox.setBackground(ui.round(ui.surface2, ui.border, 10));
        toBox.setPadding(ui.dp(12), ui.dp(8), ui.dp(12), ui.dp(8));
        comp.addView(toBox, ui.matchWrap(0, 8));

        msgBox = new EditText(this); msgBox.setHint("Type your message...");
        msgBox.setMinLines(3); msgBox.setGravity(Gravity.TOP);
        msgBox.setTextColor(ui.text); msgBox.setHintTextColor(ui.textDim);
        msgBox.setBackground(ui.round(ui.surface2, ui.border, 10));
        msgBox.setPadding(ui.dp(12), ui.dp(8), ui.dp(12), ui.dp(8));
        comp.addView(msgBox);

        HorizontalScrollView qhs = new HorizontalScrollView(this);
        qhs.setHorizontalScrollBarEnabled(false);
        LinearLayout qRow = new LinearLayout(this); qRow.setOrientation(LinearLayout.HORIZONTAL);
        for (String tpl : new String[]{"On my way!", "Call me later?", "Thanks!", "Reached safely."}) {
            Button b = ui.chipBtn(tpl, false);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(30));
            lp.rightMargin = ui.dp(6); b.setLayoutParams(lp);
            b.setOnClickListener(v -> msgBox.setText(tpl));
            qRow.addView(b);
        }
        qhs.addView(qRow);
        comp.addView(qhs, ui.matchWrap(8, 6));

        LinearLayout foot = new LinearLayout(this);
        foot.setOrientation(LinearLayout.HORIZONTAL); foot.setGravity(Gravity.CENTER_VERTICAL);
        segCounter = new TextView(this); segCounter.setTextColor(ui.textDim);
        segCounter.setTextSize(11f); segCounter.setTypeface(Typeface.MONOSPACE);
        segCounter.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button sendBtn = ui.primaryBtn("Send SMS");
        sendBtn.setOnClickListener(v -> sendSms());
        foot.addView(segCounter); foot.addView(sendBtn);
        comp.addView(foot);
        root.addView(comp, ui.matchWrap(0, 8));

        msgBox.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {}
            public void onTextChanged(CharSequence s, int st, int b, int c) { updateCounter(); }
            public void afterTextChanged(Editable e) {}
        });

        root.addView(ui.sectionLabel("History & Drafts"));
        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this); listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox); root.addView(scroll);

        setContentView(root);
        updateCounter(); renderHistory();
    }

    private void updateCounter() {
        String s = msgBox.getText().toString(); int u = hasUnicode(s) ? 1 : 0;
        long segs = nativeReady ? nativeSegments(s.length(), u) : (s.isEmpty() ? 0 : 1);
        long rem = nativeReady ? nativeRemaining(s.length(), u) : Math.max(0, (u == 1 ? 70 : 160) - s.length());
        segCounter.setText((u == 1 ? "UCS-2" : "GSM-7") + " • " + s.length() + "ch • " + segs + " seg • " + rem + " left");
    }

    private void sendSms() {
        String to = toBox.getText().toString().trim(), body = msgBox.getText().toString().trim();
        if (body.isEmpty()) return;
        try {
            JSONObject o = new JSONObject();
            o.put("to", to.isEmpty() ? "(unspecified)" : to); o.put("body", body);
            o.put("time", new SimpleDateFormat("MMM d, HH:mm", Locale.getDefault()).format(new Date()));
            history.put(o); prefs.edit().putString("msgs", history.toString()).apply();
            Intent it = new Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + to));
            it.putExtra("sms_body", body); startActivity(it);
        } catch (Exception ignored) {}
        msgBox.setText(""); renderHistory();
    }

    private void renderHistory() {
        listBox.removeAllViews();
        for (int i = history.length() - 1; i >= 0; i--) {
            final int idx = i;
            JSONObject o; try { o = history.getJSONObject(i); } catch (Exception e) { continue; }
            String body = o.optString("body");
            LinearLayout card = ui.card(12);
            TextView tv1 = new TextView(this); tv1.setText("To: " + o.optString("to") + "  •  " + o.optString("time"));
            tv1.setTextColor(ui.accent); tv1.setTextSize(12f); tv1.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            TextView tv2 = new TextView(this); tv2.setText(body); tv2.setTextColor(ui.text);
            tv2.setTextSize(14f); tv2.setPadding(0, ui.dp(4), 0, ui.dp(8));
            LinearLayout btns = new LinearLayout(this); btns.setOrientation(LinearLayout.HORIZONTAL);
            Button cp = ui.secondaryBtn("Copy", ui.text);
            cp.setOnClickListener(v -> { ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE); if (cm != null) { cm.setPrimaryClip(ClipData.newPlainText("sms", body)); ui.toast("Copied"); } });
            Button del = ui.secondaryBtn("Delete", ui.danger);
            LinearLayout.LayoutParams dlp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(34));
            dlp.leftMargin = ui.dp(6); del.setLayoutParams(dlp);
            del.setOnClickListener(v -> {
                JSONArray n = new JSONArray();
                for (int j = 0; j < history.length(); j++) if (j != idx) try { n.put(history.get(j)); } catch (Exception ignored) {}
                history = n; prefs.edit().putString("msgs", history.toString()).apply(); renderHistory();
            });
            btns.addView(cp); btns.addView(del);
            card.addView(tv1); card.addView(tv2); card.addView(btns);
            listBox.addView(card, ui.matchWrap(0, 8));
        }
    }
}
