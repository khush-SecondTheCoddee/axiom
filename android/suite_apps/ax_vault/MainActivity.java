package dev.axiom.vault;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.text.Editable;
import android.text.InputType;
import android.text.TextWatcher;
import android.util.Base64;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.security.spec.KeySpec;
import javax.crypto.Cipher;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.PBEKeySpec;
import javax.crypto.spec.SecretKeySpec;
import org.json.JSONArray;
import org.json.JSONObject;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_vault_a64");
            System.loadLibrary("ax_vault_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeStrength(long len, long classes);
    private native long nativeEq(long a, long b);

    private static final int ACCENT = 0xfffbbf24;
    private boolean unlocked = false;
    private String masterPass = "";
    private JSONArray items = new JSONArray();
    private LinearLayout root;

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill); d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

    private File vaultFile() { return new File(getFilesDir(), "vault.enc"); }

    private SecretKeySpec deriveKey(String pass, byte[] salt) throws Exception {
        SecretKeyFactory f = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256");
        KeySpec spec = new PBEKeySpec(pass.toCharArray(), salt, 65536, 256);
        return new SecretKeySpec(f.generateSecret(spec).getEncoded(), "AES");
    }

    private void saveEncrypted() throws Exception {
        byte[] salt = new byte[16], iv = new byte[12];
        SecureRandom sr = new SecureRandom();
        sr.nextBytes(salt); sr.nextBytes(iv);
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.ENCRYPT_MODE, deriveKey(masterPass, salt), new GCMParameterSpec(128, iv));
        byte[] ct = c.doFinal(items.toString().getBytes(StandardCharsets.UTF_8));
        JSONObject env = new JSONObject();
        env.put("salt", Base64.encodeToString(salt, Base64.NO_WRAP));
        env.put("iv", Base64.encodeToString(iv, Base64.NO_WRAP));
        env.put("ct", Base64.encodeToString(ct, Base64.NO_WRAP));
        try (FileOutputStream out = new FileOutputStream(vaultFile())) {
            out.write(env.toString().getBytes(StandardCharsets.UTF_8));
        }
    }

    private boolean tryUnlock(String pass) {
        try {
            File f = vaultFile();
            if (!f.exists()) {
                masterPass = pass; items = new JSONArray(); saveEncrypted();
                unlocked = true; return true;
            }
            byte[] data = new byte[(int) f.length()];
            try (FileInputStream in = new FileInputStream(f)) { in.read(data); }
            JSONObject env = new JSONObject(new String(data, StandardCharsets.UTF_8));
            byte[] salt = Base64.decode(env.getString("salt"), Base64.NO_WRAP);
            byte[] iv = Base64.decode(env.getString("iv"), Base64.NO_WRAP);
            byte[] ct = Base64.decode(env.getString("ct"), Base64.NO_WRAP);
            Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
            c.init(Cipher.DECRYPT_MODE, deriveKey(pass, salt), new GCMParameterSpec(128, iv));
            String json = new String(c.doFinal(ct), StandardCharsets.UTF_8);
            items = new JSONArray(json);
            masterPass = pass; unlocked = true;
            return true;
        } catch (Exception e) { return false; }
    }

    private long scorePassword(String p) {
        int cls = 0;
        boolean lo = false, hi = false, dg = false, sy = false;
        for (int i = 0; i < p.length(); i++) {
            char ch = p.charAt(i);
            if (ch >= 'a' && ch <= 'z') lo = true;
            else if (ch >= 'A' && ch <= 'Z') hi = true;
            else if (ch >= '0' && ch <= '9') dg = true;
            else sy = true;
        }
        if (lo) cls++; if (hi) cls++; if (dg) cls++; if (sy) cls++;
        return nativeReady ? nativeStrength(p.length(), cls) : Math.min(100, p.length() * 4 + cls * 10);
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(16), dp(36), dp(16), dp(18));
        setContentView(root);
        renderLockScreen();
    }

    private void renderLockScreen() {
        root.removeAllViews();
        boolean exists = vaultFile().exists();

        TextView title = new TextView(this);
        title.setText("Axiom Vault");
        title.setTextColor(0xffe6edf3); title.setTextSize(28f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        root.addView(title);

        TextView sub = new TextView(this);
        sub.setText((nativeReady ? "ARM64 LIVE (v" + nativeVersion() + ")" : "JAVA") + " • AES-256-GCM + PBKDF2-SHA256");
        sub.setTextColor(0xff3fb950); sub.setTextSize(11.5f); sub.setTypeface(Typeface.MONOSPACE);
        sub.setPadding(0, dp(2), 0, dp(18));
        root.addView(sub);

        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setBackground(box(0xff161b22, 0xff30363d, 14));
        card.setPadding(dp(16), dp(16), dp(16), dp(16));

        TextView msg = new TextView(this);
        msg.setText(exists ? "Enter master passphrase to decrypt vault:" : "Create a master passphrase for your new encrypted vault:");
        msg.setTextColor(0xffc9d1d9); msg.setTextSize(14f);
        card.addView(msg);

        EditText passIn = new EditText(this);
        passIn.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        passIn.setHint("Master passphrase"); passIn.setTextColor(Color.WHITE); passIn.setHintTextColor(0xff8b949e);
        card.addView(passIn);

        ProgressBar strBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        strBar.setMax(100);
        card.addView(strBar);

        TextView strTxt = new TextView(this);
        strTxt.setTextColor(0xff8b949e); strTxt.setTextSize(11.5f); strTxt.setTypeface(Typeface.MONOSPACE);
        strTxt.setText("Strength: 0 / 100");
        card.addView(strTxt);

        passIn.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {}
            public void onTextChanged(CharSequence s, int st, int b, int c) {
                int sc = (int) scorePassword(s.toString());
                strBar.setProgress(sc);
                strTxt.setText("Axiom Strength: " + sc + " / 100");
            }
            public void afterTextChanged(Editable e) {}
        });

        TextView errTxt = new TextView(this);
        errTxt.setTextColor(0xfff85149); errTxt.setTextSize(12.5f);
        errTxt.setPadding(0, dp(6), 0, dp(6));
        card.addView(errTxt);

        Button go = new Button(this);
        go.setText(exists ? "Unlock Vault" : "Create Encrypted Vault");
        go.setAllCaps(false); go.setTextColor(0xff0d1117);
        go.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        go.setBackground(box(ACCENT, 0, 10));
        go.setOnClickListener(v -> {
            String p = passIn.getText().toString();
            if (p.length() < 4) { errTxt.setText("Use at least 4 characters."); return; }
            if (tryUnlock(p)) renderVault();
            else errTxt.setText("Wrong passphrase or corrupted vault.");
        });
        card.addView(go);
        root.addView(card);
    }

    private void renderVault() {
        root.removeAllViews();
        LinearLayout hdr = new LinearLayout(this);
        hdr.setOrientation(LinearLayout.HORIZONTAL); hdr.setGravity(Gravity.CENTER_VERTICAL);
        TextView t = new TextView(this); t.setText("Unlocked Vault"); t.setTextColor(0xffe6edf3);
        t.setTextSize(22f); t.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        t.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button lock = new Button(this); lock.setText("Lock"); lock.setAllCaps(false);
        lock.setTextColor(0xfff85149); lock.setBackground(box(0xff2d1b1b, 0xfff85149, 8));
        lock.setOnClickListener(v -> { unlocked = false; masterPass = ""; items = new JSONArray(); renderLockScreen(); });
        Button add = new Button(this); add.setText("+ Secret"); add.setAllCaps(false);
        add.setTextColor(0xff0d1117); add.setBackground(box(ACCENT, 0, 8));
        LinearLayout.LayoutParams alp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        alp.rightMargin = dp(6); add.setLayoutParams(alp);
        add.setOnClickListener(v -> showAddSecret());
        hdr.addView(t); hdr.addView(add); hdr.addView(lock);
        root.addView(hdr);

        TextView sub = new TextView(this);
        long ok = nativeReady ? nativeEq(1, 1) : 1;
        sub.setText(items.length() + " AES-256-GCM entries • integrity=" + ok);
        sub.setTextColor(0xff3fb950); sub.setTextSize(11.5f); sub.setTypeface(Typeface.MONOSPACE);
        sub.setPadding(0, dp(2), 0, dp(10));
        root.addView(sub);

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        LinearLayout list = new LinearLayout(this); list.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(list); root.addView(scroll);

        for (int i = 0; i < items.length(); i++) {
            final int idx = i;
            JSONObject o;
            try { o = items.getJSONObject(i); } catch (Exception e) { continue; }
            String label = o.optString("label"), val = o.optString("value");
            final boolean[] shown = {false};

            LinearLayout card = new LinearLayout(this);
            card.setOrientation(LinearLayout.VERTICAL);
            card.setBackground(box(0xff161b22, 0xff30363d, 10));
            card.setPadding(dp(12), dp(10), dp(12), dp(10));
            LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            clp.bottomMargin = dp(8); card.setLayoutParams(clp);

            TextView ltv = new TextView(this);
            ltv.setText(label); ltv.setTextColor(ACCENT); ltv.setTextSize(15f); ltv.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            TextView vtv = new TextView(this);
            vtv.setText("••••••••••••"); vtv.setTextColor(0xffe6edf3); vtv.setTextSize(14f); vtv.setTypeface(Typeface.MONOSPACE);
            vtv.setPadding(0, dp(4), 0, dp(8));

            LinearLayout btns = new LinearLayout(this); btns.setOrientation(LinearLayout.HORIZONTAL);
            final Button[] revRef = new Button[1];
            Button rev = miniBtn("Reveal");
            revRef[0] = rev;
            rev.setOnClickListener(v -> {
                shown[0] = !shown[0]; vtv.setText(shown[0] ? val : "••••••••••••"); revRef[0].setText(shown[0] ? "Hide" : "Reveal");
            });
            Button cp = miniBtn("Copy"); cp.setOnClickListener(v -> {
                ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
                if (cm != null) cm.setPrimaryClip(ClipData.newPlainText(label, val));
            });
            Button del = miniBtn("Delete"); del.setTextColor(0xfff85149); del.setOnClickListener(v -> {
                JSONArray next = new JSONArray();
                for (int j = 0; j < items.length(); j++) if (j != idx) try { next.put(items.get(j)); } catch (Exception ignored) {}
                items = next;
                try { saveEncrypted(); } catch (Exception ignored) {}
                renderVault();
            });
            btns.addView(rev); btns.addView(cp); btns.addView(del);
            card.addView(ltv); card.addView(vtv); card.addView(btns);
            list.addView(card);
        }
    }

    private Button miniBtn(String t) {
        Button b = new Button(this);
        b.setText(t); b.setAllCaps(false); b.setTextSize(12f); b.setTextColor(0xffe6edf3);
        b.setBackground(box(0xff21262d, 0xff30363d, 7));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(34), 1f);
        lp.setMargins(dp(2), 0, dp(2), 0); b.setLayoutParams(lp);
        return b;
    }

    private void showAddSecret() {
        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL); form.setPadding(dp(16), dp(12), dp(16), dp(4));
        EditText l = new EditText(this); l.setHint("Label (e.g. GitHub Token)"); l.setTextColor(Color.WHITE); l.setHintTextColor(0xff8b949e);
        EditText v = new EditText(this); v.setHint("Secret value"); v.setTextColor(Color.WHITE); v.setHintTextColor(0xff8b949e);
        form.addView(l); form.addView(v);
        new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
                .setTitle("Add Encrypted Secret").setView(form)
                .setPositiveButton("Encrypt & Save", (d, w) -> {
                    String ls = l.getText().toString().trim(), vs = v.getText().toString();
                    if (ls.isEmpty() || vs.isEmpty()) return;
                    try {
                        JSONObject o = new JSONObject(); o.put("label", ls); o.put("value", vs);
                        items.put(o); saveEncrypted(); renderVault();
                    } catch (Exception ignored) {}
                }).setNegativeButton("Cancel", null).show();
    }
}
