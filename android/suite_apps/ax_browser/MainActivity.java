package dev.axiom.browser;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import java.net.URLEncoder;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_browser_a64");
            System.loadLibrary("ax_browser_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeDefaultPort(long scheme);
    private native long nativeIsTls(long scheme);

    private static final int ACCENT = 0xff38bdf8;
    private static final String HOME_URL = "https://duckduckgo.com";
    private WebView web;
    private EditText urlBar;
    private TextView tlsBadge;
    private ProgressBar progress;
    private SharedPreferences prefs;

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill); d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences("ax_browser", MODE_PRIVATE);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(0, dp(28), 0, 0);

        // Toolbar
        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setBackgroundColor(0xff161b22);
        bar.setPadding(dp(6), dp(6), dp(6), dp(6));

        tlsBadge = new TextView(this);
        tlsBadge.setText("TLS");
        tlsBadge.setTextColor(0xff3fb950);
        tlsBadge.setTextSize(10f);
        tlsBadge.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        tlsBadge.setPadding(dp(6), dp(4), dp(6), dp(4));

        urlBar = new EditText(this);
        urlBar.setSingleLine(true);
        urlBar.setHint("Search or enter URL");
        urlBar.setTextColor(0xffe6edf3);
        urlBar.setHintTextColor(0xff8b949e);
        urlBar.setTextSize(14f);
        urlBar.setImeOptions(EditorInfo.IME_ACTION_GO);
        urlBar.setBackground(box(0xff0d1117, 0xff30363d, 8));
        urlBar.setPadding(dp(10), dp(6), dp(10), dp(6));
        urlBar.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        urlBar.setOnEditorActionListener((v, act, ev) -> {
            if (act == EditorInfo.IME_ACTION_GO || (ev != null && ev.getKeyCode() == KeyEvent.KEYCODE_ENTER)) {
                navigate(urlBar.getText().toString());
                return true;
            }
            return false;
        });

        Button goBtn = miniBtn("Go", ACCENT);
        goBtn.setOnClickListener(v -> navigate(urlBar.getText().toString()));
        bar.addView(tlsBadge);
        bar.addView(urlBar);
        bar.addView(goBtn);
        root.addView(bar);

        progress = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        progress.setMax(100);
        progress.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(3)));
        root.addView(progress);

        web = new WebView(this);
        WebSettings ws = web.getSettings();
        ws.setJavaScriptEnabled(true);
        ws.setDomStorageEnabled(true);
        ws.setLoadWithOverviewMode(true);
        ws.setUseWideViewPort(true);
        ws.setBuiltInZoomControls(true);
        ws.setDisplayZoomControls(false);
        web.setBackgroundColor(0xff0d1117);
        web.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView view, String url) {
                urlBar.setText(url);
                int sch = url.startsWith("https://") ? 2 : (url.startsWith("http://") ? 1 : 0);
                boolean tls = nativeReady ? (nativeIsTls(sch) == 1) : (sch == 2);
                long port = nativeReady ? nativeDefaultPort(sch) : (tls ? 443 : 80);
                tlsBadge.setText(tls ? ("TLS:" + port) : ("HTTP:" + port));
                tlsBadge.setTextColor(tls ? 0xff3fb950 : 0xfff59e0b);
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public void onProgressChanged(WebView view, int p) {
                progress.setProgress(p);
                progress.setVisibility(p < 100 ? View.VISIBLE : View.INVISIBLE);
            }
        });
        web.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        root.addView(web);

        // Bottom nav bar
        LinearLayout nav = new LinearLayout(this);
        nav.setOrientation(LinearLayout.HORIZONTAL);
        nav.setBackgroundColor(0xff161b22);
        nav.setPadding(dp(6), dp(4), dp(6), dp(6));
        Button bBack = navBtn("< Back"); bBack.setOnClickListener(v -> { if (web.canGoBack()) web.goBack(); });
        Button bFwd  = navBtn("Fwd >");  bFwd.setOnClickListener(v -> { if (web.canGoForward()) web.goForward(); });
        Button bRel  = navBtn("Reload"); bRel.setOnClickListener(v -> web.reload());
        Button bHome = navBtn("Home");   bHome.setOnClickListener(v -> web.loadUrl(HOME_URL));
        Button bMark = navBtn("★");      bMark.setOnClickListener(v -> showBookmarks());
        nav.addView(bBack); nav.addView(bFwd); nav.addView(bRel); nav.addView(bHome); nav.addView(bMark);
        root.addView(nav);

        setContentView(root);
        web.loadUrl(HOME_URL);
    }

    private Button miniBtn(String t, int col) {
        Button b = new Button(this);
        b.setText(t); b.setAllCaps(false); b.setTextColor(0xff0d1117);
        b.setBackground(box(col, 0, 8));
        b.setPadding(dp(10), dp(4), dp(10), dp(4));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, dp(36));
        lp.leftMargin = dp(6); b.setLayoutParams(lp);
        return b;
    }

    private Button navBtn(String t) {
        Button b = new Button(this);
        b.setText(t); b.setAllCaps(false); b.setTextColor(0xffe6edf3); b.setTextSize(12f);
        b.setBackground(box(0xff21262d, 0xff30363d, 6));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(38), 1f);
        lp.setMargins(dp(2), 0, dp(2), 0); b.setLayoutParams(lp);
        return b;
    }

    private void navigate(String raw) {
        String s = raw.trim();
        if (s.isEmpty()) return;
        if (s.startsWith("http://") || s.startsWith("https://")) {
            web.loadUrl(s);
        } else if (s.contains(".") && !s.contains(" ")) {
            web.loadUrl("https://" + s);
        } else {
            try {
                web.loadUrl("https://duckduckgo.com/?q=" + URLEncoder.encode(s, "UTF-8"));
            } catch (Exception e) {
                web.loadUrl(HOME_URL);
            }
        }
    }

    private List<String> loadBookmarks() {
        List<String> out = new ArrayList<>();
        try {
            JSONArray a = new JSONArray(prefs.getString("marks", "[\"https://duckduckgo.com\",\"https://github.com/khush-SecondTheCoddee/axiom\"]"));
            for (int i = 0; i < a.length(); i++) out.add(a.getString(i));
        } catch (Exception ignored) {}
        return out;
    }

    private void saveBookmarks(List<String> list) {
        JSONArray a = new JSONArray();
        for (String s : list) a.put(s);
        prefs.edit().putString("marks", a.toString()).apply();
    }

    private void showBookmarks() {
        List<String> marks = loadBookmarks();
        String[] arr = marks.toArray(new String[0]);
        new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
                .setTitle("Bookmarks")
                .setItems(arr, (d, which) -> web.loadUrl(arr[which]))
                .setPositiveButton("+ Add Current", (d, w) -> {
                    String u = web.getUrl();
                    if (u != null && !marks.contains(u)) { marks.add(u); saveBookmarks(marks); }
                })
                .setNegativeButton("Close", null)
                .show();
    }

    @Override
    public void onBackPressed() {
        if (web != null && web.canGoBack()) web.goBack();
        else super.onBackPressed();
    }
}
