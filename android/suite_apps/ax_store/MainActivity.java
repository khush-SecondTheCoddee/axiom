package dev.axiom.store;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_store_a64");
            System.loadLibrary("ax_store_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeAction(long installed, long localVer, long remoteVer);
    private native long nativePct(long doneBytes, long totalBytes);
    private native long nativeKb(long bytes);
    private native long nativeCatMatch(long filterId, long appCat);
    private native long nativeTag(long count, long totalKb);

    private static final int ACCENT = 0xff3b82f6;
    private static final String[] CATS = {"All", "Core", "Productivity", "Media", "System", "Security"};
    private static final String DEFAULT_RELEASES_URL = "https://github.com/khush-SecondTheCoddee/axiom/actions";

    private AxiomUi ui;
    private SharedPreferences prefs;
    private EditText search;
    private LinearLayout listBox, chipsBox;
    private TextView summaryTxt;
    private int catFilter = 0;
    private boolean installedOnly = false;
    private JSONArray catalog = new JSONArray();

    private static class AppEntry {
        String id, pkg, name, desc, versionName, sha256, apkFile, downloadUrl, glyph;
        int catId, versionCode, accent;
        long bytes;
        String perms;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        prefs = getSharedPreferences("ax_store", MODE_PRIVATE);
        loadCatalog();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 14, 12, 12);

        String sub = nativeReady ? ("ARM64 v" + nativeVersion() + " • Official Axiom Suite") : "Official Axiom Suite";
        root.addView(ui.header("S", "Axiom Store", sub, nativeReady));

        // Summary / stats banner card
        LinearLayout statCard = ui.card(14);
        LinearLayout statRow = new LinearLayout(this);
        statRow.setOrientation(LinearLayout.HORIZONTAL);
        statRow.setGravity(Gravity.CENTER_VERTICAL);
        summaryTxt = new TextView(this);
        summaryTxt.setTextColor(ui.text);
        summaryTxt.setTextSize(13f);
        summaryTxt.setTypeface(Typeface.MONOSPACE);
        summaryTxt.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button syncBtn = ui.secondaryBtn("Repo / URL", ui.accent);
        syncBtn.setOnClickListener(v -> showSourceDialog());
        statRow.addView(summaryTxt);
        statRow.addView(syncBtn);
        statCard.addView(statRow);
        root.addView(statCard, ui.matchWrap(0, 10));

        // Search input
        LinearLayout sRow = new LinearLayout(this);
        sRow.setOrientation(LinearLayout.HORIZONTAL);
        search = new EditText(this);
        search.setHint("Search 17 Axiom apps...");
        search.setSingleLine(true);
        search.setTextColor(ui.text);
        search.setHintTextColor(ui.textDim);
        search.setTextSize(14.5f);
        search.setBackground(ui.round(ui.surface, ui.border, 12));
        search.setPadding(ui.dp(14), ui.dp(10), ui.dp(14), ui.dp(10));
        search.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        search.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {}
            public void onTextChanged(CharSequence s, int st, int b, int c) { renderList(); }
            public void afterTextChanged(Editable e) {}
        });
        sRow.addView(search);

        Button instToggle = ui.chipBtn("Installed", false);
        LinearLayout.LayoutParams ilp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        ilp.leftMargin = ui.dp(8); ilp.gravity = Gravity.CENTER_VERTICAL;
        instToggle.setLayoutParams(ilp);
        instToggle.setOnClickListener(v -> {
            installedOnly = !installedOnly;
            instToggle.setTextColor(installedOnly ? ui.onAccent : ui.textDim);
            instToggle.setBackground(ui.ripple(installedOnly ? ui.accent : ui.surface, installedOnly ? 0 : ui.border, 99));
            renderList();
        });
        sRow.addView(instToggle);
        root.addView(sRow, ui.matchWrap(0, 10));

        // Category pills
        HorizontalScrollView hs = new HorizontalScrollView(this);
        hs.setHorizontalScrollBarEnabled(false);
        chipsBox = new LinearLayout(this);
        chipsBox.setOrientation(LinearLayout.HORIZONTAL);
        hs.addView(chipsBox);
        root.addView(hs, ui.matchWrap(0, 8));

        // App list
        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this);
        listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox);
        root.addView(scroll);

        setContentView(root);
        renderChips();
        renderList();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (listBox != null) renderList();
    }

    private void loadCatalog() {
        // Prefer user-fetched remote catalog if saved, else bundled assets/catalog.json
        String cached = prefs.getString("remote_catalog", "");
        if (!cached.isEmpty()) {
            try { catalog = new JSONArray(cached); return; } catch (Exception ignored) {}
        }
        try (InputStream is = getAssets().open("catalog.json");
             ByteArrayOutputStream bos = new ByteArrayOutputStream()) {
            byte[] buf = new byte[4096];
            int n;
            while ((n = is.read(buf)) != -1) bos.write(buf, 0, n);
            catalog = new JSONArray(new String(bos.toByteArray(), StandardCharsets.UTF_8));
        } catch (Exception ignored) {
            catalog = new JSONArray();
        }
    }

    private List<AppEntry> parseEntries() {
        List<AppEntry> out = new ArrayList<>();
        for (int i = 0; i < catalog.length(); i++) {
            try {
                JSONObject o = catalog.getJSONObject(i);
                AppEntry e = new AppEntry();
                e.id = o.optString("id");
                e.pkg = o.optString("package");
                e.name = o.optString("name");
                e.desc = o.optString("desc");
                e.catId = o.optInt("catId", 1);
                e.versionCode = o.optInt("versionCode", 1);
                e.versionName = o.optString("versionName", "8.2.0");
                e.bytes = o.optLong("bytes", 304000);
                e.sha256 = o.optString("sha256", "");
                e.apkFile = o.optString("apk", e.id + ".apk");
                e.downloadUrl = o.optString("url", "");
                e.glyph = o.optString("glyph", "A");
                e.perms = o.optString("perms", "None");
                e.accent = Color.parseColor(o.optString("accent", "#58a6ff"));
                out.add(e);
            } catch (Exception ignored) {}
        }
        return out;
    }

    private int getInstalledVersionCode(String pkg) {
        try {
            PackageInfo pi = getPackageManager().getPackageInfo(pkg, 0);
            return Build.VERSION.SDK_INT >= 28 ? (int) pi.getLongVersionCode() : pi.versionCode;
        } catch (PackageManager.NameNotFoundException e) {
            return -1;
        }
    }

    private void renderChips() {
        chipsBox.removeAllViews();
        for (int i = 0; i < CATS.length; i++) {
            final int ci = i;
            Button b = ui.chipBtn(CATS[i], catFilter == i);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            lp.rightMargin = ui.dp(6);
            b.setLayoutParams(lp);
            b.setOnClickListener(v -> { catFilter = ci; renderChips(); renderList(); });
            chipsBox.addView(b);
        }
    }

    private void renderList() {
        String q = search.getText().toString().trim().toLowerCase();
        List<AppEntry> all = parseEntries();
        listBox.removeAllViews();

        int installedCnt = 0, updatesCnt = 0;
        long totalBytes = 0;
        for (AppEntry e : all) {
            totalBytes += e.bytes;
            int lv = getInstalledVersionCode(e.pkg);
            if (lv >= 0) {
                installedCnt++;
                if (e.versionCode > lv) updatesCnt++;
            }
        }
        long totalKb = nativeReady ? nativeKb(totalBytes) : ((totalBytes + 1023) / 1024);
        long tag = nativeReady ? nativeTag(all.size(), totalKb) : 0;
        summaryTxt.setText(all.size() + " apps • " + installedCnt + " installed • " + updatesCnt
                + " updates\n" + (totalKb / 1024.0 > 1 ? String.format("%.1f MB suite", totalKb / 1024.0) : totalKb + " KB")
                + " • tag #" + tag);

        int shown = 0;
        for (AppEntry e : all) {
            boolean catOk = nativeReady ? (nativeCatMatch(catFilter, e.catId) == 1) : (catFilter == 0 || catFilter == e.catId);
            if (!catOk) continue;
            if (!q.isEmpty() && !e.name.toLowerCase().contains(q) && !e.desc.toLowerCase().contains(q) && !e.pkg.toLowerCase().contains(q)) continue;
            int localVer = getInstalledVersionCode(e.pkg);
            boolean isInstalled = localVer >= 0;
            if (installedOnly && !isInstalled) continue;
            shown++;

            long act = nativeReady ? nativeAction(isInstalled ? 1 : 0, Math.max(0, localVer), e.versionCode)
                    : (!isInstalled ? 0 : (e.versionCode > localVer ? 2 : 1));
            String btnText = act == 1 ? "Open" : (act == 2 ? "Update" : "Get");
            int btnFill = act == 1 ? ui.ok : (act == 2 ? ui.warn : ui.accent);

            LinearLayout card = ui.card(12);
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);

            TextView icon = new TextView(this);
            icon.setText(e.glyph);
            icon.setTextColor(e.accent);
            icon.setTextSize(20f);
            icon.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            icon.setGravity(Gravity.CENTER);
            icon.setBackground(ui.round(ui.alpha(e.accent, 34), ui.alpha(e.accent, 110), 13));
            LinearLayout.LayoutParams ilp = new LinearLayout.LayoutParams(ui.dp(48), ui.dp(48));
            ilp.rightMargin = ui.dp(12);
            icon.setLayoutParams(ilp);

            LinearLayout meta = new LinearLayout(this);
            meta.setOrientation(LinearLayout.VERTICAL);
            meta.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            TextView nm = new TextView(this);
            nm.setText(e.name);
            nm.setTextColor(ui.text);
            nm.setTextSize(15.5f);
            nm.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            TextView ds = new TextView(this);
            ds.setText(e.desc);
            ds.setTextColor(ui.textDim);
            ds.setTextSize(12f);
            ds.setMaxLines(2);
            long kb = nativeReady ? nativeKb(e.bytes) : ((e.bytes + 1023) / 1024);
            TextView info = new TextView(this);
            info.setText("v" + e.versionName + " • " + kb + " KB" + (isInstalled ? " • Installed" : ""));
            info.setTextColor(isInstalled ? ui.ok : ui.textDim);
            info.setTextSize(10.5f);
            info.setTypeface(Typeface.MONOSPACE);
            info.setPadding(0, ui.dp(2), 0, 0);
            meta.addView(nm); meta.addView(ds); meta.addView(info);

            Button action = new Button(this);
            action.setText(btnText);
            action.setAllCaps(false);
            action.setTextColor(ui.dark ? 0xff090d16 : Color.WHITE);
            action.setTextSize(13f);
            action.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
            action.setBackground(ui.ripple(btnFill, 0, 99));
            action.setMinWidth(0); action.setMinimumWidth(0);
            action.setPadding(ui.dp(14), ui.dp(6), ui.dp(14), ui.dp(6));
            action.setStateListAnimator(null);
            LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(36));
            blp.leftMargin = ui.dp(8);
            action.setLayoutParams(blp);
            action.setOnClickListener(v -> handleAction(e, act));

            row.addView(icon); row.addView(meta); row.addView(action);
            card.addView(row);
            card.setOnClickListener(v -> showDetail(e, localVer, act));
            listBox.addView(card, ui.matchWrap(0, 8));
        }

        if (shown == 0) {
            LinearLayout emp = ui.card(20);
            TextView tv = new TextView(this);
            tv.setText("No apps match this filter.");
            tv.setTextColor(ui.textDim);
            tv.setGravity(Gravity.CENTER);
            emp.addView(tv);
            listBox.addView(emp, ui.matchWrap(6, 0));
        }
    }

    private void handleAction(AppEntry e, long act) {
        if (act == 1) {
            Intent launch = getPackageManager().getLaunchIntentForPackage(e.pkg);
            if (launch != null) startActivity(launch);
            else ui.toast("Cannot launch " + e.name);
            return;
        }
        String base = prefs.getString("base_url", "").trim();
        String url = !e.downloadUrl.isEmpty() ? e.downloadUrl : (!base.isEmpty() ? (base.endsWith("/") ? base : base + "/") + e.apkFile : "");
        if (!url.isEmpty()) {
            downloadAndInstall(e, url);
        } else {
            try {
                startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(DEFAULT_RELEASES_URL)));
                ui.toast("Set a direct APK base URL in Repo / URL for 1-tap installs");
            } catch (Exception ex) {
                ui.toast("No browser available");
            }
        }
    }

    private void showDetail(AppEntry e, int localVer, long act) {
        long kb = nativeReady ? nativeKb(e.bytes) : ((e.bytes + 1023) / 1024);
        String body = e.desc + "\n\n"
                + "Package: " + e.pkg + "\n"
                + "Version: " + e.versionName + " (code " + e.versionCode + ")\n"
                + "Installed: " + (localVer >= 0 ? ("yes (code " + localVer + ")") : "no") + "\n"
                + "Size: " + kb + " KB (arm64-v8a)\n"
                + "Permissions: " + e.perms + "\n"
                + "SHA-256: " + (e.sha256.length() > 16 ? e.sha256.substring(0, 16) + "…" : e.sha256);
        AlertDialog.Builder b = new AlertDialog.Builder(this,
                ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
                .setTitle(e.name)
                .setMessage(body)
                .setPositiveButton(act == 1 ? "Open" : (act == 2 ? "Update" : "Get APK"), (d, w) -> handleAction(e, act))
                .setNegativeButton("Close", null);
        if (localVer >= 0 && !e.pkg.equals(getPackageName())) {
            b.setNeutralButton("Uninstall", (d, w) -> {
                try {
                    startActivity(new Intent(Intent.ACTION_DELETE, Uri.parse("package:" + e.pkg)));
                } catch (Exception ignored) {}
            });
        }
        b.show();
    }

    private void showSourceDialog() {
        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        form.setPadding(ui.dp(18), ui.dp(12), ui.dp(18), ui.dp(4));

        EditText baseIn = new EditText(this);
        baseIn.setHint("Direct APK Base URL (optional)");
        baseIn.setText(prefs.getString("base_url", ""));
        baseIn.setTextColor(ui.text);
        baseIn.setHintTextColor(ui.textDim);
        form.addView(baseIn);

        EditText catIn = new EditText(this);
        catIn.setHint("Remote catalog.json URL (optional)");
        catIn.setText(prefs.getString("cat_url", ""));
        catIn.setTextColor(ui.text);
        catIn.setHintTextColor(ui.textDim);
        form.addView(catIn);

        new AlertDialog.Builder(this,
                ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
                .setTitle("Store Repository Settings")
                .setView(form)
                .setPositiveButton("Save & Refresh", (d, w) -> {
                    prefs.edit()
                            .putString("base_url", baseIn.getText().toString().trim())
                            .putString("cat_url", catIn.getText().toString().trim())
                            .apply();
                    String cu = catIn.getText().toString().trim();
                    if (!cu.isEmpty()) fetchCatalog(cu);
                    else ui.toast("Saved APK source URL");
                })
                .setNeutralButton("Open GitHub CI", (d, w) -> {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(DEFAULT_RELEASES_URL))); }
                    catch (Exception ignored) {}
                })
                .setNegativeButton("Cancel", null)
                .show();
    }

    private void fetchCatalog(String urlStr) {
        new Thread(() -> {
            try {
                HttpURLConnection con = (HttpURLConnection) new URL(urlStr).openConnection();
                con.setConnectTimeout(8000); con.setReadTimeout(10000);
                try (InputStream is = con.getInputStream(); ByteArrayOutputStream bos = new ByteArrayOutputStream()) {
                    byte[] buf = new byte[4096]; int n;
                    while ((n = is.read(buf)) != -1) bos.write(buf, 0, n);
                    String raw = new String(bos.toByteArray(), StandardCharsets.UTF_8);
                    JSONArray parsed = new JSONArray(raw);
                    prefs.edit().putString("remote_catalog", raw).apply();
                    runOnUiThread(() -> {
                        catalog = parsed;
                        renderList();
                        ui.toast("Updated catalog (" + parsed.length() + " apps)");
                    });
                }
            } catch (Exception e) {
                runOnUiThread(() -> ui.toast("Catalog fetch failed: " + e.getMessage()));
            }
        }).start();
    }

    private void downloadAndInstall(AppEntry e, String urlStr) {
        if (Build.VERSION.SDK_INT >= 26 && !getPackageManager().canRequestPackageInstalls()) {
            ui.toast("Allow 'Install unknown apps' for Axiom Store");
            startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:" + getPackageName())));
            return;
        }
        ProgressBar pb = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        pb.setMax(100);
        TextView msg = new TextView(this);
        msg.setText("Starting download...");
        msg.setPadding(0, 0, 0, ui.dp(8));
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(ui.dp(20), ui.dp(14), ui.dp(20), ui.dp(14));
        box.addView(msg); box.addView(pb);
        AlertDialog dlg = new AlertDialog.Builder(this,
                ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
                .setTitle("Downloading " + e.name).setView(box).setCancelable(false).show();

        new Thread(() -> {
            try {
                File dir = new File(getFilesDir(), "apks");
                if (!dir.exists()) dir.mkdirs();
                File outFile = new File(dir, e.apkFile);
                HttpURLConnection con = (HttpURLConnection) new URL(urlStr).openConnection();
                con.setInstanceFollowRedirects(true);
                con.setConnectTimeout(10000); con.setReadTimeout(20000);
                long total = con.getContentLengthLong();
                if (total <= 0) total = e.bytes;
                MessageDigest md = MessageDigest.getInstance("SHA-256");
                long done = 0;
                try (InputStream is = con.getInputStream(); FileOutputStream fos = new FileOutputStream(outFile)) {
                    byte[] buf = new byte[8192]; int n;
                    while ((n = is.read(buf)) != -1) {
                        fos.write(buf, 0, n);
                        md.update(buf, 0, n);
                        done += n;
                        final int pct = (int) (nativeReady ? nativePct(done, total) : Math.min(100, (done * 100) / Math.max(1, total)));
                        final long dFinal = done;
                        runOnUiThread(() -> { pb.setProgress(pct); msg.setText(pct + "%  (" + (dFinal / 1024) + " KB)"); });
                    }
                }
                StringBuilder hex = new StringBuilder();
                for (byte b : md.digest()) hex.append(String.format("%02x", b & 0xff));
                String gotSha = hex.toString();
                if (!e.sha256.isEmpty() && !gotSha.equalsIgnoreCase(e.sha256)) {
                    outFile.delete();
                    runOnUiThread(() -> { dlg.dismiss(); ui.toast("SHA-256 mismatch! Install aborted."); });
                    return;
                }
                runOnUiThread(() -> {
                    dlg.dismiss();
                    Uri uri = Uri.parse("content://" + ApkProvider.AUTHORITY + "/" + e.apkFile);
                    Intent inst = new Intent(Intent.ACTION_VIEW);
                    inst.setDataAndType(uri, "application/vnd.android.package-archive");
                    inst.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
                    try { startActivity(inst); }
                    catch (Exception ex) { ui.toast("Installer error: " + ex.getMessage()); }
                });
            } catch (Exception ex) {
                runOnUiThread(() -> { dlg.dismiss(); ui.toast("Download failed: " + ex.getMessage()); });
            }
        }).start();
    }
}
