package dev.axiom.callclient;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.widget.Button;
import android.widget.GridLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_call_client_a64");
            System.loadLibrary("ax_call_client_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeKbps(long hz, long bits, long ch);
    private native long nativeFrameBytes(long hz, long bits, long ch);

    private static final int ACCENT = 0xff2ea043;
    private static final int REQ_MIC = 201;
    private String digits = "";
    private boolean monitoring = false;
    private boolean muted = false;
    private long startMs = 0;
    private Thread audioThread;
    private TextView numView, metricsView, timerView;
    private ProgressBar vuBar;
    private Button micBtn;
    private final Handler handler = new Handler(Looper.getMainLooper());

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

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(18), dp(36), dp(18), dp(20));

        TextView title = new TextView(this);
        title.setText("Axiom VoIP Dialer");
        title.setTextColor(0xffe6edf3);
        title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        root.addView(title);

        long kbps = nativeReady ? nativeKbps(16000, 16, 1) : 256;
        long fbytes = nativeReady ? nativeFrameBytes(16000, 16, 1) : 640;
        metricsView = new TextView(this);
        metricsView.setText((nativeReady ? "ARM64 LIVE (v" + nativeVersion() + ")" : "JAVA FALLBACK")
                + " • PCM 16kHz • " + kbps + " kbps • " + fbytes + " B/20ms");
        metricsView.setTextColor(0xff3fb950);
        metricsView.setTextSize(11.5f);
        metricsView.setTypeface(Typeface.MONOSPACE);
        metricsView.setPadding(0, dp(2), 0, dp(12));
        root.addView(metricsView);

        // Display box
        LinearLayout disp = new LinearLayout(this);
        disp.setOrientation(LinearLayout.VERTICAL);
        disp.setBackground(box(0xff161b22, 0xff30363d, 14));
        disp.setPadding(dp(14), dp(14), dp(14), dp(14));
        numView = new TextView(this);
        numView.setText("Enter number");
        numView.setTextColor(0xffe6edf3);
        numView.setTextSize(28f);
        numView.setGravity(Gravity.CENTER);
        numView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        disp.addView(numView);

        timerView = new TextView(this);
        timerView.setText("Idle");
        timerView.setTextColor(0xff8b949e);
        timerView.setGravity(Gravity.CENTER);
        timerView.setTextSize(12.5f);
        timerView.setTypeface(Typeface.MONOSPACE);
        timerView.setPadding(0, dp(6), 0, dp(6));
        disp.addView(timerView);

        vuBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        vuBar.setMax(100);
        vuBar.setProgress(0);
        disp.addView(vuBar);
        root.addView(disp);

        // Keypad
        GridLayout pad = new GridLayout(this);
        pad.setColumnCount(3);
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f);
        plp.topMargin = dp(12);
        pad.setLayoutParams(plp);
        String[] keys = {"1","2","3","4","5","6","7","8","9","*","0","#"};
        int kw = (getResources().getDisplayMetrics().widthPixels - dp(60)) / 3;
        for (String k : keys) {
            Button b = new Button(this);
            b.setText(k);
            b.setTextColor(0xffe6edf3);
            b.setTextSize(24f);
            b.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            b.setBackground(box(0xff161b22, 0xff30363d, 12));
            GridLayout.LayoutParams klp = new GridLayout.LayoutParams();
            klp.width = kw; klp.height = dp(64);
            klp.setMargins(dp(4), dp(4), dp(4), dp(4));
            b.setLayoutParams(klp);
            b.setOnClickListener(v -> {
                if (digits.length() < 20) digits += k;
                numView.setText(digits);
            });
            pad.addView(b);
        }
        root.addView(pad);

        // Controls
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setPadding(0, dp(8), 0, 0);

        micBtn = actionBtn("Mic Test", 0xff262c36, 0xff58a6ff);
        micBtn.setOnClickListener(v -> toggleMicTest());

        final Button[] muteRef = new Button[1];
        Button muteBtn = actionBtn("Mute", 0xff262c36, 0xff8b949e);
        muteRef[0] = muteBtn;
        muteBtn.setOnClickListener(v -> {
            muted = !muted;
            muteRef[0].setText(muted ? "Unmute" : "Mute");
            muteRef[0].setTextColor(muted ? 0xfff85149 : 0xffe6edf3);
        });

        Button delBtn = actionBtn("Del", 0xff262c36, 0xff8b949e);
        delBtn.setOnClickListener(v -> {
            if (!digits.isEmpty()) digits = digits.substring(0, digits.length() - 1);
            numView.setText(digits.isEmpty() ? "Enter number" : digits);
        });
        row.addView(micBtn); row.addView(muteBtn); row.addView(delBtn);
        root.addView(row);

        Button callBtn = new Button(this);
        callBtn.setText("Place Call");
        callBtn.setAllCaps(false);
        callBtn.setTextColor(Color.WHITE);
        callBtn.setTextSize(17f);
        callBtn.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        callBtn.setBackground(box(ACCENT, 0, 12));
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(52));
        clp.topMargin = dp(10);
        callBtn.setLayoutParams(clp);
        callBtn.setOnClickListener(v -> {
            String target = digits.trim();
            if (target.isEmpty()) { timerView.setText("Enter a number first"); return; }
            try {
                startActivity(new Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + target)));
            } catch (Exception e) {
                timerView.setText("No dialer available: " + e.getMessage());
            }
        });
        root.addView(callBtn);

        setContentView(root);
    }

    private Button actionBtn(String txt, int fill, int stroke) {
        Button b = new Button(this);
        b.setText(txt); b.setAllCaps(false); b.setTextColor(0xffe6edf3);
        b.setBackground(box(fill, stroke, 10));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(46), 1f);
        lp.setMargins(dp(4), 0, dp(4), 0);
        b.setLayoutParams(lp);
        return b;
    }

    private void toggleMicTest() {
        if (monitoring) { stopMic(); return; }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, REQ_MIC);
            return;
        }
        startMic();
    }

    @Override
    public void onRequestPermissionsResult(int req, String[] perms, int[] res) {
        super.onRequestPermissionsResult(req, perms, res);
        if (req == REQ_MIC && res.length > 0 && res[0] == PackageManager.PERMISSION_GRANTED) startMic();
        else timerView.setText("Microphone permission denied");
    }

    private void startMic() {
        monitoring = true;
        startMs = System.currentTimeMillis();
        micBtn.setText("Stop Mic");
        audioThread = new Thread(() -> {
            int rate = 16000;
            int minBuf = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
            if (minBuf <= 0) minBuf = 3200;
            AudioRecord rec = null;
            try {
                rec = new AudioRecord(MediaRecorder.AudioSource.MIC, rate,
                        AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, minBuf);
                short[] buf = new short[320];
                rec.startRecording();
                while (monitoring) {
                    int n = rec.read(buf, 0, buf.length);
                    double sum = 0;
                    for (int i = 0; i < n; i++) sum += buf[i] * (double) buf[i];
                    final int level = muted || n <= 0 ? 0 : Math.min(100, (int) (Math.sqrt(sum / n) / 160.0));
                    final long sec = (System.currentTimeMillis() - startMs) / 1000;
                    handler.post(() -> {
                        vuBar.setProgress(level);
                        timerView.setText(String.format("Mic active • %02d:%02d • level %d%%", sec / 60, sec % 60, level));
                    });
                }
            } catch (Exception e) {
                handler.post(() -> timerView.setText("Mic error: " + e.getMessage()));
            } finally {
                if (rec != null) { try { rec.stop(); rec.release(); } catch (Exception ignored) {} }
            }
        });
        audioThread.start();
    }

    private void stopMic() {
        monitoring = false;
        micBtn.setText("Mic Test");
        vuBar.setProgress(0);
        timerView.setText("Idle");
    }

    @Override
    protected void onPause() {
        stopMic();
        super.onPause();
    }
}
