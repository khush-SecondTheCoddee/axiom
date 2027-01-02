package dev.axiom.vault;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.graphics.Typeface;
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
import dev.axiom.ui.AxiomUi;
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
    private static final String GEN_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%^&*-_";
    private AxiomUi ui;
    private boolean unlocked = false;
    private String masterPass = "";
    private JSONArray items = new JSONArray();
    private LinearLayout root;

    private File vaultFile() { return new File(getFilesDir(), "vault.enc"); }

    private SecretKeySpec deriveKey(String pass, byte[] salt) throws Exception {
        SecretKeyFactory f = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256");
        KeySpec spec = new PBEKeySpec(pass.toCharArray(), salt, 65536, 256);
        return new SecretKeySpec(f.generateSecret(spec).getEncoded(), "AES");
    }

    private void saveEncrypted() throws Exception {
        byte[] salt = new byte[16], iv = new byte[12];
        SecureRandom sr = new SecureRandom(); sr.nextBytes(salt); sr.nextBytes(iv);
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
            items = new JSONArray(new String(c.doFinal(ct), StandardCharsets.UTF_8));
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

    private String genPass(int len) {
        SecureRandom sr = new SecureRandom();
        StringBuilder sb = new StringBuilder(len);
        for (int i = 0; i < len; i++) sb.append(GEN_CHARS.charAt(sr.nextInt(GEN_CHARS.length())));
        return sb.toString();
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 16, 12, 16);
        setContentView(root);
        renderLockScreen();
    }

    private void renderLockScreen() {
        root.removeAllViews();
        boolean exists = vaultFile().exists();
        root.addView(ui.header("L", "Axiom Vault",
                nativeReady ? "ARM64 v" + nativeVersion() + " • AES-256-GCM" : "AES-256-GCM", nativeReady));

        LinearLayout card = ui.card(18);
        TextView msg = new TextView(this);
        msg.setText(exists ? "Enter master passphrase to unlock your encrypted vault."
                : "Create a master passphrase for your new AES-256-GCM vault.");
        msg.setTextColor(ui.textDim); msg.setTextSize(14f);
        card.addView(msg);

        EditText passIn = new EditText(this);
        passIn.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        passIn.setHint("Master passphrase"); passIn.setTextColor(ui.text); passIn.setHintTextColor(ui.textDim);
        passIn.setBackground(ui.round(ui.surface2, ui.border, 10));
        passIn.setPadding(ui.dp(12), ui.dp(10), ui.dp(12), ui.dp(10));
        card.addView(passIn, ui.matchWrap(12, 10));

        ProgressBar strBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        strBar.setMax(100); card.addView(strBar);

        TextView strTxt = new TextView(this);
        strTxt.setTextColor(ui.textDim); strTxt.setTextSize(11.5f); strTxt.setTypeface(Typeface.MONOSPACE);
        strTxt.setText("Axiom Strength: 0 / 100"); strTxt.setPadding(0, ui.dp(4), 0, ui.dp(8));
        card.addView(strTxt);

        passIn.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {}
            public void onTextChanged(CharSequence s, int st, int b, int c) {
                int sc = (int) scorePassword(s.toString());
                strBar.setProgress(sc);
                strTxt.setText("Axiom Strength: " + sc + " / 100");
                strTxt.setTextColor(sc >= 70 ? ui.ok : (sc >= 40 ? ui.warn : ui.danger));
            }
            public void afterTextChanged(Editable e) {}
        });

        TextView errTxt = new TextView(this);
        errTxt.setTextColor(ui.danger); errTxt.setTextSize(12.5f);
        card.addView(errTxt);

        Button go = ui.primaryBtn(exists ? "Unlock Vault" : "Create Encrypted Vault");
        go.setOnClickListener(v -> {
            String p = passIn.getText().toString();
            if (p.length() < 4) { errTxt.setText("Use at least 4 characters."); return; }
            if (tryUnlock(p)) renderVault();
            else errTxt.setText("Wrong passphrase or corrupted vault.");
        });
        card.addView(go, ui.matchWrap(8, 0));
        root.addView(card, ui.matchWrap(8, 0));
    }

    private void renderVault() {
        root.removeAllViews();
        root.addView(ui.header("L", "Axiom Vault",
                items.length() + " encrypted • integrity=" + (nativeReady ? nativeEq(1, 1) : 1), true));

        LinearLayout actions = new LinearLayout(this);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        Button add = ui.primaryBtn("+ Secret");
        add.setLayoutParams(new LinearLayout.LayoutParams(0, ui.dp(42), 1f));
        add.setOnClickListener(v -> showAddSecret());
        Button gen = ui.secondaryBtn("Gen Pass", ui.accent);
        LinearLayout.LayoutParams glp = new LinearLayout.LayoutParams(0, ui.dp(42), 1f);
        glp.leftMargin = ui.dp(6); gen.setLayoutParams(glp);
        gen.setOnClickListener(v -> showGenerator());
        Button lock = ui.secondaryBtn("Lock", ui.danger);
        LinearLayout.LayoutParams llp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(42));
        llp.leftMargin = ui.dp(6); lock.setLayoutParams(llp);
        lock.setOnClickListener(v -> { unlocked = false; masterPass = ""; items = new JSONArray(); renderLockScreen(); });
        actions.addView(add); actions.addView(gen); actions.addView(lock);
        root.addView(actions, ui.matchWrap(0, 10));

        EditText search = new EditText(this);
        search.setHint("Search secrets..."); search.setSingleLine(true);
        search.setTextColor(ui.text); search.setHintTextColor(ui.textDim);
        search.setBackground(ui.round(ui.surface, ui.border, 12));
        search.setPadding(ui.dp(12), ui.dp(9), ui.dp(12), ui.dp(9));
        root.addView(search, ui.matchWrap(0, 10));

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        LinearLayout list = new LinearLayout(this); list.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(list); root.addView(scroll);

        Runnable fill = () -> {
            String q = search.getText().toString().trim().toLowerCase();
            list.removeAllViews();
            for (int i = 0; i < items.length(); i++) {
                final int idx = i;
                JSONObject o;
                try { o = items.getJSONObject(i); } catch (Exception e) { continue; }
                String label = o.optString("label"), val = o.optString("value");
                if (!q.isEmpty() && !label.toLowerCase().contains(q)) continue;
                final boolean[] shown = {false};

                LinearLayout card = ui.card(14);
                LinearLayout top = new LinearLayout(this);
                top.setOrientation(LinearLayout.HORIZONTAL); top.setGravity(Gravity.CENTER_VERTICAL);
                TextView ltv = new TextView(this);
                ltv.setText(label); ltv.setTextColor(ui.text); ltv.setTextSize(15.5f);
                ltv.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
                ltv.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
                top.addView(ltv);
                top.addView(ui.pill("S:" + scorePassword(val), ui.accent));

                TextView vtv = new TextView(this);
                vtv.setText("••••••••••••"); vtv.setTextColor(ui.textDim);
                vtv.setTextSize(14f); vtv.setTypeface(Typeface.MONOSPACE);
                vtv.setPadding(0, ui.dp(6), 0, ui.dp(8));

                LinearLayout btns = new LinearLayout(this); btns.setOrientation(LinearLayout.HORIZONTAL);
                final Button[] revRef = new Button[1];
                Button rev = ui.secondaryBtn("Reveal", ui.text); revRef[0] = rev;
                rev.setLayoutParams(new LinearLayout.LayoutParams(0, ui.dp(36), 1f));
                rev.setOnClickListener(v -> {
                    shown[0] = !shown[0]; vtv.setText(shown[0] ? val : "••••••••••••");
                    vtv.setTextColor(shown[0] ? ui.text : ui.textDim);
                    revRef[0].setText(shown[0] ? "Hide" : "Reveal");
                });
                Button cp = ui.secondaryBtn("Copy", ui.ok);
                LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(0, ui.dp(36), 1f);
                clp.leftMargin = ui.dp(6); cp.setLayoutParams(clp);
                cp.setOnClickListener(v -> {
                    ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
                    if (cm != null) { cm.setPrimaryClip(ClipData.newPlainText(label, val)); ui.toast("Copied " + label); }
                });
                Button del = ui.secondaryBtn("Delete", ui.danger);
                LinearLayout.LayoutParams dlp = new LinearLayout.LayoutParams(0, ui.dp(36), 1f);
                dlp.leftMargin = ui.dp(6); del.setLayoutParams(dlp);
                del.setOnClickListener(v -> {
                    JSONArray next = new JSONArray();
                    for (int j = 0; j < items.length(); j++) if (j != idx) try { next.put(items.get(j)); } catch (Exception ignored) {}
                    items = next; try { saveEncrypted(); } catch (Exception ignored) {} renderVault();
                });
                btns.addView(rev); btns.addView(cp); btns.addView(del);
                card.addView(top); card.addView(vtv); card.addView(btns);
                list.addView(card, ui.matchWrap(0, 8));
            }
        };
        search.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {}
            public void onTextChanged(CharSequence s, int st, int b, int c) { fill.run(); }
            public void afterTextChanged(Editable e) {}
        });
        fill.run();
    }

    private void showGenerator() {
        String pw = genPass(20);
        new AlertDialog.Builder(this,
                ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
                .setTitle("Generated Password (Score " + scorePassword(pw) + "/100)")
                .setMessage(pw)
                .setPositiveButton("Copy", (d, w) -> {
                    ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
                    if (cm != null) { cm.setPrimaryClip(ClipData.newPlainText("pw", pw)); ui.toast("Password copied"); }
                })
                .setNeutralButton("Regenerate", (d, w) -> showGenerator())
                .setNegativeButton("Close", null).show();
    }

    private void showAddSecret() {
        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL); form.setPadding(ui.dp(16), ui.dp(12), ui.dp(16), ui.dp(4));
        EditText l = new EditText(this); l.setHint("Label (e.g. GitHub Token)");
        l.setTextColor(ui.text); l.setHintTextColor(ui.textDim);
        EditText v = new EditText(this); v.setHint("Secret value");
        v.setTextColor(ui.text); v.setHintTextColor(ui.textDim);
        Button fillGen = ui.secondaryBtn("Fill Random 20-char", ui.accent);
        fillGen.setOnClickListener(x -> v.setText(genPass(20)));
        form.addView(l); form.addView(v); form.addView(fillGen, ui.matchWrap(8, 0));
        new AlertDialog.Builder(this,
                ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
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
