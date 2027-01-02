package dev.axiom.ui;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Build;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

/**
 * Shared modern OLED Dark / Clean Light design system for all Axiom Android apps.
 * Zero external dependencies — pure Android framework drawables, ripples, elevation,
 * safe system-bar insets, and persisted theme preference.
 */
public final class AxiomUi {
    public final Activity ctx;
    public final int accent;
    public final boolean dark;
    private final SharedPreferences prefs;

    // Palette
    public final int bg;
    public final int surface;
    public final int surface2;
    public final int border;
    public final int text;
    public final int textDim;
    public final int ok;
    public final int warn;
    public final int danger;
    public final int onAccent;

    public AxiomUi(Activity ctx, int accent) {
        this.ctx = ctx;
        this.accent = accent;
        this.prefs = ctx.getSharedPreferences("axiom_ui_theme", Context.MODE_PRIVATE);
        this.dark = prefs.getBoolean("dark_mode", true);

        if (dark) {
            bg       = 0xff090d16;
            surface  = 0xff121826;
            surface2 = 0xff1b2335;
            border   = 0xff263148;
            text     = 0xfff0f4fc;
            textDim  = 0xff8b98b2;
            ok       = 0xff34d399;
            warn     = 0xfffbbf24;
            danger   = 0xfff87171;
        } else {
            bg       = 0xfff3f6fb;
            surface  = 0xffffffff;
            surface2 = 0xffeef2f8;
            border   = 0xffd5dde9;
            text     = 0xff0f172a;
            textDim  = 0xff526076;
            ok       = 0xff059669;
            warn     = 0xffd97706;
            danger   = 0xffdc2626;
        }
        double lum = (0.299 * Color.red(accent) + 0.587 * Color.green(accent) + 0.114 * Color.blue(accent));
        onAccent = lum > 155 ? 0xff0b1020 : 0xffffffff;

        styleWindow();
    }

    public void toggleThemeAndRecreate() {
        prefs.edit().putBoolean("dark_mode", !dark).apply();
        ctx.recreate();
    }

    @SuppressWarnings("deprecation")
    private void styleWindow() {
        Window w = ctx.getWindow();
        if (w == null) return;
        w.setStatusBarColor(bg);
        w.setNavigationBarColor(bg);
        int flags = w.getDecorView().getSystemUiVisibility();
        if (!dark) {
            flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            if (Build.VERSION.SDK_INT >= 26) flags |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
        } else {
            flags &= ~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            if (Build.VERSION.SDK_INT >= 26) flags &= ~View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
        }
        w.getDecorView().setSystemUiVisibility(flags);
    }

    public int dp(int v) {
        return Math.round(v * ctx.getResources().getDisplayMetrics().density);
    }

    public int alpha(int color, int a) {
        return Color.argb(a, Color.red(color), Color.green(color), Color.blue(color));
    }

    public GradientDrawable round(int fill, int stroke, int radDp) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill);
        d.setCornerRadius(dp(radDp));
        if (stroke != 0) d.setStroke(Math.max(1, dp(1)), stroke);
        return d;
    }

    public Drawable ripple(int fill, int stroke, int radDp) {
        GradientDrawable base = round(fill, stroke, radDp);
        GradientDrawable mask = round(Color.WHITE, 0, radDp);
        int rip = alpha(dark ? Color.WHITE : accent, dark ? 38 : 30);
        return new RippleDrawable(ColorStateList.valueOf(rip), base, mask);
    }

    public void applySafeInsets(final View root, final int hPadDp, final int topExtraDp, final int botExtraDp) {
        root.setPadding(dp(hPadDp), dp(topExtraDp + 24), dp(hPadDp), dp(botExtraDp + 12));
        root.setOnApplyWindowInsetsListener((v, insets) -> {
            int t = insets.getSystemWindowInsetTop();
            int b = insets.getSystemWindowInsetBottom();
            v.setPadding(dp(hPadDp), t + dp(topExtraDp), dp(hPadDp), b + dp(botExtraDp));
            return insets;
        });
    }

    public LinearLayout card(int padDp) {
        LinearLayout c = new LinearLayout(ctx);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setBackground(round(surface, border, 16));
        c.setPadding(dp(padDp), dp(padDp), dp(padDp), dp(padDp));
        c.setElevation(dp(dark ? 1 : 2));
        return c;
    }

    public LinearLayout header(String glyph, String titleText, String subtitleText, boolean engineLive) {
        LinearLayout wrap = new LinearLayout(ctx);
        wrap.setOrientation(LinearLayout.HORIZONTAL);
        wrap.setGravity(Gravity.CENTER_VERTICAL);
        wrap.setPadding(0, 0, 0, dp(12));

        // Glowing glyph badge
        TextView badge = new TextView(ctx);
        badge.setText(glyph);
        badge.setTextColor(accent);
        badge.setTextSize(19f);
        badge.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        badge.setGravity(Gravity.CENTER);
        badge.setBackground(round(alpha(accent, 34), alpha(accent, 110), 13));
        LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(dp(44), dp(44));
        blp.rightMargin = dp(12);
        badge.setLayoutParams(blp);
        wrap.addView(badge);

        // Title & status pill
        LinearLayout col = new LinearLayout(ctx);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

        TextView t = new TextView(ctx);
        t.setText(titleText);
        t.setTextColor(text);
        t.setTextSize(21f);
        t.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        col.addView(t);

        TextView s = new TextView(ctx);
        s.setText((engineLive ? "● " : "○ ") + subtitleText);
        s.setTextColor(engineLive ? ok : textDim);
        s.setTextSize(11.5f);
        s.setTypeface(Typeface.MONOSPACE);
        col.addView(s);
        wrap.addView(col);

        // Theme toggle pill button
        Button thm = new Button(ctx);
        thm.setText(dark ? "☀" : "☾");
        thm.setTextSize(16f);
        thm.setTextColor(text);
        thm.setAllCaps(false);
        thm.setBackground(ripple(surface, border, 12));
        thm.setMinWidth(0); thm.setMinimumWidth(0);
        thm.setPadding(dp(11), dp(6), dp(11), dp(6));
        thm.setLayoutParams(new LinearLayout.LayoutParams(dp(42), dp(42)));
        thm.setOnClickListener(v -> toggleThemeAndRecreate());
        wrap.addView(thm);
        return wrap;
    }

    public TextView pill(String label, int fgColor) {
        TextView tv = new TextView(ctx);
        tv.setText(label);
        tv.setTextColor(fgColor);
        tv.setTextSize(11f);
        tv.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        tv.setBackground(round(alpha(fgColor, 32), alpha(fgColor, 90), 99));
        tv.setPadding(dp(10), dp(4), dp(10), dp(4));
        return tv;
    }

    public Button primaryBtn(String label) {
        Button b = new Button(ctx);
        b.setText(label);
        b.setAllCaps(false);
        b.setTextSize(14f);
        b.setTextColor(onAccent);
        b.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        b.setBackground(ripple(accent, 0, 12));
        b.setMinHeight(dp(42));
        b.setPadding(dp(16), dp(8), dp(16), dp(8));
        b.setStateListAnimator(null);
        return b;
    }

    public Button secondaryBtn(String label, int fgColor) {
        Button b = new Button(ctx);
        b.setText(label);
        b.setAllCaps(false);
        b.setTextSize(13f);
        b.setTextColor(fgColor);
        b.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        b.setBackground(ripple(surface2, border, 10));
        b.setMinHeight(dp(38));
        b.setPadding(dp(12), dp(6), dp(12), dp(6));
        b.setStateListAnimator(null);
        return b;
    }

    public Button chipBtn(String label, boolean active) {
        Button b = new Button(ctx);
        b.setText(label);
        b.setAllCaps(false);
        b.setTextSize(12.5f);
        b.setTextColor(active ? onAccent : textDim);
        b.setTypeface(Typeface.SANS_SERIF, active ? Typeface.BOLD : Typeface.NORMAL);
        b.setBackground(ripple(active ? accent : surface, active ? 0 : border, 99));
        b.setMinWidth(0); b.setMinimumWidth(0);
        b.setMinHeight(dp(34)); b.setMinimumHeight(dp(34));
        b.setPadding(dp(14), dp(4), dp(14), dp(4));
        b.setStateListAnimator(null);
        return b;
    }

    public TextView sectionLabel(String label) {
        TextView tv = new TextView(ctx);
        tv.setText(label.toUpperCase());
        tv.setTextColor(textDim);
        tv.setTextSize(11f);
        tv.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        tv.setLetterSpacing(0.08f);
        tv.setPadding(dp(4), dp(12), dp(4), dp(6));
        return tv;
    }

    public void toast(String msg) {
        Toast.makeText(ctx, msg, Toast.LENGTH_SHORT).show();
    }

    public LinearLayout.LayoutParams matchWrap(int topDp, int botDp) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(topDp);
        lp.bottomMargin = dp(botDp);
        return lp;
    }
}
