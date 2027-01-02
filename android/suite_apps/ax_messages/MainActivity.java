package dev.axiom.messages;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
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
    private SharedPreferences prefs;
    private JSONArray history = new JSONArray();
    private EditText toBox, msgBox;
    private TextView segCounter;
    private LinearLayout listBox;

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill); d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

    private boolean hasUnicode(String s) {
        for (int i = 0; i < s.length(); i++) if (s.charAt(i) > 127) return true;
        return false;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences("ax_messages", MODE_PRIVATE);
        try { history = new JSONArray(prefs.getString("msgs", "[]")); } catch (Exception ignored) {}

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(14), dp(36), dp(14), dp(16));

        TextView title = new TextView(this);
        title.setText("Axiom Messages");
        title.setTextColor(0xffe6edf3); title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        root.addView(title);

        TextView sub = new TextView(this);
        sub.setText((nativeReady ? "ARM64 LIVE (v" + nativeVersion() + ")" : "JAVA") + " • GSM-7 / UCS-2 SMS Bridge");
        sub.setTextColor(0xff3fb950); sub.setTextSize(11.5f); sub.setTypeface(Typeface.MONOSPACE);
        sub.setPadding(0, dp(2), 0, dp(10));
        root.addView(sub);

        LinearLayout comp = new LinearLayout(this);
        comp.setOrientation(LinearLayout.VERTICAL);
        comp.setBackground(box(0xff161b22, 0xff30363d, 12));
        comp.setPadding(dp(12), dp(12), dp(12), dp(12));

        toBox = new EditText(this);
        toBox.setHint("Recipient phone number");
        toBox.setSingleLine(true); toBox.setTextColor(Color.WHITE); toBox.setHintTextColor(0xff8b949e);
        comp.addView(toBox);

        msgBox = new EditText(this);
        msgBox.setHint("Type your message...");
        msgBox.setMinLines(3); msgBox.setGravity(Gravity.TOP);
        msgBox.setTextColor(Color.WHITE); msgBox.setHintTextColor(0xff8b949e);
        comp.addView(msgBox);

        LinearLayout foot = new LinearLayout(this);
        foot.setOrientation(LinearLayout.HORIZONTAL);
        foot.setGravity(Gravity.CENTER_VERTICAL);
        foot.setPadding(0, dp(8), 0, 0);
        segCounter = new TextView(this);
        segCounter.setTextColor(0xff8b949e); segCounter.setTextSize(11.5f); segCounter.setTypeface(Typeface.MONOSPACE);
        segCounter.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

        Button sendBtn = new Button(this);
        sendBtn.setText("Send SMS"); sendBtn.setAllCaps(false); sendBtn.setTextColor(0xff0d1117);
        sendBtn.setBackground(box(ACCENT, 0, 8));
        sendBtn.setOnClickListener(v -> sendSms());
        foot.addView(segCounter); foot.addView(sendBtn);
        comp.addView(foot);
        root.addView(comp);

        msgBox.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {}
            public void onTextChanged(CharSequence s, int st, int b, int c) { updateCounter(); }
            public void afterTextChanged(Editable e) {}
        });

        TextView lbl = new TextView(this);
        lbl.setText("SENT DRAFTS & HISTORY");
        lbl.setTextColor(0xff8b949e); lbl.setTextSize(11.5f); lbl.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        lbl.setPadding(dp(2), dp(14), dp(2), dp(6));
        root.addView(lbl);

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this); listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox); root.addView(scroll);

        setContentView(root);
        updateCounter();
        renderHistory();
    }

    private void updateCounter() {
        String s = msgBox.getText().toString();
        int u = hasUnicode(s) ? 1 : 0;
        long segs = nativeReady ? nativeSegments(s.length(), u) : (s.isEmpty() ? 0 : 1);
        long rem = nativeReady ? nativeRemaining(s.length(), u) : Math.max(0, (u == 1 ? 70 : 160) - s.length());
        segCounter.setText((u == 1 ? "UCS-2" : "GSM-7") + " • " + s.length() + " ch • " + segs + " seg • " + rem + " left");
    }

    private void sendSms() {
        String to = toBox.getText().toString().trim();
        String body = msgBox.getText().toString().trim();
        if (body.isEmpty()) return;
        try {
            JSONObject o = new JSONObject();
            o.put("to", to.isEmpty() ? "(unspecified)" : to);
            o.put("body", body);
            o.put("time", new SimpleDateFormat("MMM d, HH:mm", Locale.getDefault()).format(new Date()));
            history.put(o);
            prefs.edit().putString("msgs", history.toString()).apply();
            Intent it = new Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + to));
            it.putExtra("sms_body", body);
            startActivity(it);
        } catch (Exception ignored) {}
        msgBox.setText("");
        renderHistory();
    }

    private void renderHistory() {
        listBox.removeAllViews();
        for (int i = history.length() - 1; i >= 0; i--) {
            final int idx = i;
            JSONObject o;
            try { o = history.getJSONObject(i); } catch (Exception e) { continue; }
            LinearLayout card = new LinearLayout(this);
            card.setOrientation(LinearLayout.VERTICAL);
            card.setBackground(box(0xff161b22, 0xff30363d, 10));
            card.setPadding(dp(12), dp(10), dp(12), dp(10));
            LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            clp.bottomMargin = dp(8); card.setLayoutParams(clp);
            TextView tv1 = new TextView(this);
            tv1.setText("To: " + o.optString("to") + "  •  " + o.optString("time"));
            tv1.setTextColor(ACCENT); tv1.setTextSize(12f); tv1.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            TextView tv2 = new TextView(this);
            tv2.setText(o.optString("body")); tv2.setTextColor(0xffe6edf3); tv2.setTextSize(14f);
            tv2.setPadding(0, dp(3), 0, dp(4));
            Button del = new Button(this); del.setText("Delete"); del.setAllCaps(false);
            del.setTextColor(0xfff85149); del.setTextSize(11f); del.setBackground(box(0xff2d1b1b, 0xfff85149, 6));
            del.setOnClickListener(v -> {
                JSONArray n = new JSONArray();
                for (int j = 0; j < history.length(); j++) if (j != idx) try { n.put(history.get(j)); } catch (Exception ignored) {}
                history = n; prefs.edit().putString("msgs", history.toString()).apply(); renderHistory();
            });
            card.addView(tv1); card.addView(tv2); card.addView(del);
            listBox.addView(card);
        }
    }
}
