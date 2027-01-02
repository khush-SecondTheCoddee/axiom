package dev.axiom.browser;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Typeface;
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
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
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
    private AxiomUi ui;
    private SharedPreferences prefs;
    private final List<WebView> tabs = new ArrayList<>();
    private int curTab = 0;
    private boolean desktopUa = false;

    private FrameLayout webHost;
    private EditText urlBar;
    private TextView tlsBadge;
    private Button tabBtn;
    private ProgressBar progress;

    private WebView activeWeb() { return tabs.get(curTab); }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        prefs = getSharedPreferences("ax_browser", MODE_PRIVATE);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 0, 6, 4);

        // Top address bar
        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setBackgroundColor(ui.surface);
        bar.setPadding(ui.dp(8), ui.dp(6), ui.dp(8), ui.dp(6));

        tlsBadge = ui.pill("TLS", ui.ok);
        bar.addView(tlsBadge);

        urlBar = new EditText(this);
        urlBar.setSingleLine(true); urlBar.setHint("Search or enter URL");
        urlBar.setTextColor(ui.text); urlBar.setHintTextColor(ui.textDim);
        urlBar.setTextSize(13.5f); urlBar.setImeOptions(EditorInfo.IME_ACTION_GO);
        urlBar.setBackground(ui.round(ui.surface2, ui.border, 10));
        urlBar.setPadding(ui.dp(10), ui.dp(7), ui.dp(10), ui.dp(7));
        LinearLayout.LayoutParams ulp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        ulp.leftMargin = ui.dp(6); ulp.rightMargin = ui.dp(6); urlBar.setLayoutParams(ulp);
        urlBar.setOnEditorActionListener((v, act, ev) -> {
            if (act == EditorInfo.IME_ACTION_GO || (ev != null && ev.getKeyCode() == KeyEvent.KEYCODE_ENTER)) {
                navigate(urlBar.getText().toString()); return true;
            }
            return false;
        });
        bar.addView(urlBar);

        Button go = ui.primaryBtn("Go");
        go.setPadding(ui.dp(12), ui.dp(4), ui.dp(12), ui.dp(4));
        go.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(36)));
        go.setOnClickListener(v -> navigate(urlBar.getText().toString()));
        bar.addView(go);
        root.addView(bar);

        progress = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        progress.setMax(100);
        root.addView(progress, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, ui.dp(3)));

        webHost = new FrameLayout(this);
        webHost.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        root.addView(webHost);

        // Bottom toolbar
        LinearLayout nav = new LinearLayout(this);
        nav.setOrientation(LinearLayout.HORIZONTAL);
        nav.setBackgroundColor(ui.surface);
        nav.setPadding(ui.dp(6), ui.dp(6), ui.dp(6), ui.dp(6));
        Button bBack = navBtn("<"); bBack.setOnClickListener(v -> { if (activeWeb().canGoBack()) activeWeb().goBack(); });
        Button bFwd  = navBtn(">"); bFwd.setOnClickListener(v -> { if (activeWeb().canGoForward()) activeWeb().goForward(); });
        Button bRel  = navBtn("↻"); bRel.setOnClickListener(v -> activeWeb().reload());
        tabBtn = navBtn("1"); tabBtn.setOnClickListener(v -> showTabs());
        Button bMark = navBtn("★"); bMark.setOnClickListener(v -> showBookmarks());
        Button bMenu = navBtn("⋮"); bMenu.setOnClickListener(v -> showMenu());
        nav.addView(bBack); nav.addView(bFwd); nav.addView(bRel);
        nav.addView(tabBtn); nav.addView(bMark); nav.addView(bMenu);
        root.addView(nav);

        setContentView(root);
        addTab(HOME_URL);
    }

    private Button navBtn(String t) {
        Button b = new Button(this);
        b.setText(t); b.setAllCaps(false); b.setTextColor(ui.text); b.setTextSize(15f);
        b.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        b.setBackground(ui.ripple(ui.surface2, ui.border, 10));
        b.setMinWidth(0); b.setMinimumWidth(0); b.setStateListAnimator(null);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, ui.dp(40), 1f);
        lp.setMargins(ui.dp(2), 0, ui.dp(2), 0); b.setLayoutParams(lp);
        return b;
    }

    private WebView makeWeb() {
        WebView w = new WebView(this);
        WebSettings ws = w.getSettings();
        ws.setJavaScriptEnabled(true); ws.setDomStorageEnabled(true);
        ws.setLoadWithOverviewMode(true); ws.setUseWideViewPort(true);
        ws.setBuiltInZoomControls(true); ws.setDisplayZoomControls(false);
        if (desktopUa) ws.setUserAgentString("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/126.0 Safari/537.36");
        w.setBackgroundColor(ui.bg);
        w.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView view, String url) {
                if (view != activeWeb()) return;
                urlBar.setText(url);
                int sch = url.startsWith("https://") ? 2 : (url.startsWith("http://") ? 1 : 0);
                boolean tls = nativeReady ? (nativeIsTls(sch) == 1) : (sch == 2);
                long port = nativeReady ? nativeDefaultPort(sch) : (tls ? 443 : 80);
                tlsBadge.setText(tls ? ("TLS:" + port) : ("HTTP:" + port));
                tlsBadge.setTextColor(tls ? ui.ok : ui.warn);
                tlsBadge.setBackground(ui.round(ui.alpha(tls ? ui.ok : ui.warn, 32), ui.alpha(tls ? ui.ok : ui.warn, 90), 99));
            }
        });
        w.setWebChromeClient(new WebChromeClient() {
            @Override
            public void onProgressChanged(WebView view, int p) {
                if (view != activeWeb()) return;
                progress.setProgress(p);
                progress.setVisibility(p < 100 ? View.VISIBLE : View.INVISIBLE);
            }
        });
        return w;
    }

    private void addTab(String url) {
        WebView w = makeWeb();
        tabs.add(w);
        curTab = tabs.size() - 1;
        showActiveTab();
        w.loadUrl(url);
    }

    private void showActiveTab() {
        webHost.removeAllViews();
        webHost.addView(activeWeb(), new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        tabBtn.setText(String.valueOf(tabs.size()));
        String u = activeWeb().getUrl();
        if (u != null) urlBar.setText(u);
    }

    private void navigate(String raw) {
        String s = raw.trim(); if (s.isEmpty()) return;
        if (s.startsWith("http://") || s.startsWith("https://")) activeWeb().loadUrl(s);
        else if (s.contains(".") && !s.contains(" ")) activeWeb().loadUrl("https://" + s);
        else {
            try { activeWeb().loadUrl("https://duckduckgo.com/?q=" + URLEncoder.encode(s, "UTF-8")); }
            catch (Exception e) { activeWeb().loadUrl(HOME_URL); }
        }
    }

    private int dlgTheme() {
        return ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert;
    }

    private void showTabs() {
        String[] names = new String[tabs.size()];
        for (int i = 0; i < tabs.size(); i++) {
            String t = tabs.get(i).getTitle();
            names[i] = (i == curTab ? "● " : "○ ") + (t == null || t.isEmpty() ? ("Tab " + (i + 1)) : t);
        }
        new AlertDialog.Builder(this, dlgTheme())
                .setTitle("Tabs (" + tabs.size() + ")")
                .setItems(names, (d, which) -> { curTab = which; showActiveTab(); })
                .setPositiveButton("+ New Tab", (d, w) -> addTab(HOME_URL))
                .setNeutralButton("Close Tab", (d, w) -> {
                    if (tabs.size() > 1) { tabs.remove(curTab); curTab = Math.max(0, curTab - 1); showActiveTab(); }
                }).setNegativeButton("Done", null).show();
    }

    private void showMenu() {
        String[] items = {
            "Home (DuckDuckGo)",
            desktopUa ? "Switch to Mobile UA" : "Switch to Desktop UA",
            "Share Current URL",
            "Clear Cache",
            ui.dark ? "Switch to Light Theme" : "Switch to Dark Theme"
        };
        new AlertDialog.Builder(this, dlgTheme())
                .setTitle("Axiom Browser" + (nativeReady ? " • ARM64 v" + nativeVersion() : ""))
                .setItems(items, (d, w) -> {
                    if (w == 0) activeWeb().loadUrl(HOME_URL);
                    else if (w == 1) {
                        desktopUa = !desktopUa;
                        activeWeb().getSettings().setUserAgentString(desktopUa
                                ? "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/126.0 Safari/537.36" : null);
                        activeWeb().reload();
                    } else if (w == 2) {
                        String u = activeWeb().getUrl();
                        if (u != null) {
                            Intent s = new Intent(Intent.ACTION_SEND);
                            s.setType("text/plain"); s.putExtra(Intent.EXTRA_TEXT, u);
                            startActivity(Intent.createChooser(s, "Share URL"));
                        }
                    } else if (w == 3) { activeWeb().clearCache(true); ui.toast("Cache cleared"); }
                    else if (w == 4) ui.toggleThemeAndRecreate();
                }).show();
    }

    private List<String> loadBookmarks() {
        List<String> out = new ArrayList<>();
        try {
            JSONArray a = new JSONArray(prefs.getString("marks",
                    "[\"https://duckduckgo.com\",\"https://github.com/khush-SecondTheCoddee/axiom\"]"));
            for (int i = 0; i < a.length(); i++) out.add(a.getString(i));
        } catch (Exception ignored) {}
        return out;
    }

    private void showBookmarks() {
        List<String> marks = loadBookmarks();
        String[] arr = marks.toArray(new String[0]);
        new AlertDialog.Builder(this, dlgTheme())
                .setTitle("Bookmarks").setItems(arr, (d, which) -> activeWeb().loadUrl(arr[which]))
                .setPositiveButton("+ Add Current", (d, w) -> {
                    String u = activeWeb().getUrl();
                    if (u != null && !marks.contains(u)) {
                        marks.add(u); JSONArray a = new JSONArray(); for (String s : marks) a.put(s);
                        prefs.edit().putString("marks", a.toString()).apply(); ui.toast("Bookmarked");
                    }
                }).setNegativeButton("Close", null).show();
    }

    @Override
    public void onBackPressed() {
        if (!tabs.isEmpty() && activeWeb().canGoBack()) activeWeb().goBack();
        else super.onBackPressed();
    }
}
