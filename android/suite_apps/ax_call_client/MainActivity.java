package dev.axiom.callclient;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Typeface;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.media.ToneGenerator;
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
import dev.axiom.ui.AxiomUi;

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
    private AxiomUi ui;
    private String digits = "";
    private boolean monitoring = false, muted = false;
    private long startMs = 0;
    private ToneGenerator dtmf;
    private TextView numView, timerView;
    private ProgressBar vuBar;
    private Button micBtn;
    private final Handler handler = new Handler(Looper.getMainLooper());

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);
        try { dtmf = new ToneGenerator(AudioManager.STREAM_DTMF, 65); } catch (Exception ignored) {}

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 16, 12, 16);

        long kbps = nativeReady ? nativeKbps(16000, 16, 1) : 256;
        long fbytes = nativeReady ? nativeFrameBytes(16000, 16, 1) : 640;
        root.addView(ui.header("V", "Axiom VoIP",
                kbps + " kbps • " + fbytes + " B/20ms", nativeReady));

        LinearLayout disp = ui.card(16);
        numView = new TextView(this); numView.setText("Enter number");
        numView.setTextColor(ui.text); numView.setTextSize(28f);
        numView.setGravity(Gravity.CENTER); numView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        disp.addView(numView);
        timerView = new TextView(this); timerView.setText("Ready • DTMF enabled");
        timerView.setTextColor(ui.textDim); timerView.setGravity(Gravity.CENTER);
        timerView.setTextSize(12f); timerView.setTypeface(Typeface.MONOSPACE);
        timerView.setPadding(0, ui.dp(6), 0, ui.dp(6));
        disp.addView(timerView);
        vuBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        vuBar.setMax(100); disp.addView(vuBar);
        root.addView(disp, ui.matchWrap(0, 12));

        GridLayout pad = new GridLayout(this); pad.setColumnCount(3);
        pad.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        String[] keys = {"1","2","3","4","5","6","7","8","9","*","0","#"};
        int[] tones = {
            ToneGenerator.TONE_DTMF_1, ToneGenerator.TONE_DTMF_2, ToneGenerator.TONE_DTMF_3,
            ToneGenerator.TONE_DTMF_4, ToneGenerator.TONE_DTMF_5, ToneGenerator.TONE_DTMF_6,
            ToneGenerator.TONE_DTMF_7, ToneGenerator.TONE_DTMF_8, ToneGenerator.TONE_DTMF_9,
            ToneGenerator.TONE_DTMF_S, ToneGenerator.TONE_DTMF_0, ToneGenerator.TONE_DTMF_P
        };
        int kw = (getResources().getDisplayMetrics().widthPixels - ui.dp(56)) / 3;
        for (int i = 0; i < keys.length; i++) {
            final String k = keys[i]; final int tone = tones[i];
            Button b = new Button(this); b.setText(k); b.setTextColor(ui.text);
            b.setTextSize(24f); b.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
            b.setBackground(ui.ripple(ui.surface, ui.border, 14)); b.setStateListAnimator(null);
            GridLayout.LayoutParams klp = new GridLayout.LayoutParams();
            klp.width = kw; klp.height = ui.dp(62); klp.setMargins(ui.dp(4), ui.dp(4), ui.dp(4), ui.dp(4));
            b.setLayoutParams(klp);
            b.setOnClickListener(v -> {
                if (digits.length() < 20) digits += k;
                numView.setText(digits);
                if (dtmf != null) try { dtmf.startTone(tone, 90); } catch (Exception ignored) {}
            });
            pad.addView(b);
        }
        root.addView(pad);

        LinearLayout row = new LinearLayout(this); row.setOrientation(LinearLayout.HORIZONTAL);
        micBtn = ui.secondaryBtn("Mic Test", ui.accent);
        micBtn.setLayoutParams(new LinearLayout.LayoutParams(0, ui.dp(44), 1f));
        micBtn.setOnClickListener(v -> toggleMicTest());
        final Button[] mRef = new Button[1];
        Button mute = ui.secondaryBtn("Mute", ui.textDim); mRef[0] = mute;
        LinearLayout.LayoutParams mlp = new LinearLayout.LayoutParams(0, ui.dp(44), 1f);
        mlp.leftMargin = ui.dp(6); mute.setLayoutParams(mlp);
        mute.setOnClickListener(v -> { muted = !muted; mRef[0].setText(muted ? "Unmute" : "Mute"); mRef[0].setTextColor(muted ? ui.danger : ui.textDim); });
        Button del = ui.secondaryBtn("⌫", ui.text);
        LinearLayout.LayoutParams dlp = new LinearLayout.LayoutParams(ui.dp(56), ui.dp(44));
        dlp.leftMargin = ui.dp(6); del.setLayoutParams(dlp);
        del.setOnClickListener(v -> { if (!digits.isEmpty()) digits = digits.substring(0, digits.length() - 1); numView.setText(digits.isEmpty() ? "Enter number" : digits); });
        row.addView(micBtn); row.addView(mute); row.addView(del);
        root.addView(row, ui.matchWrap(8, 10));

        Button callBtn = ui.primaryBtn("Place Call");
        callBtn.setOnClickListener(v -> {
            String target = digits.trim();
            if (target.isEmpty()) { ui.toast("Enter a number first"); return; }
            try { startActivity(new Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + target))); }
            catch (Exception e) { ui.toast("No dialer available"); }
        });
        root.addView(callBtn, ui.matchWrap(0, 0));
        setContentView(root);
    }

    private void toggleMicTest() {
        if (monitoring) { stopMic(); return; }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, REQ_MIC); return;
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
        monitoring = true; startMs = System.currentTimeMillis(); micBtn.setText("Stop Mic");
        new Thread(() -> {
            int rate = 16000;
            int minBuf = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
            if (minBuf <= 0) minBuf = 3200;
            AudioRecord rec = null;
            try {
                rec = new AudioRecord(MediaRecorder.AudioSource.MIC, rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, minBuf);
                short[] buf = new short[320]; rec.startRecording();
                while (monitoring) {
                    int n = rec.read(buf, 0, buf.length); double sum = 0;
                    for (int i = 0; i < n; i++) sum += buf[i] * (double) buf[i];
                    final int level = muted || n <= 0 ? 0 : Math.min(100, (int) (Math.sqrt(sum / n) / 160.0));
                    final long sec = (System.currentTimeMillis() - startMs) / 1000;
                    handler.post(() -> { vuBar.setProgress(level); timerView.setText(String.format("Mic • %02d:%02d • %d%%", sec / 60, sec % 60, level)); });
                }
            } catch (Exception e) { handler.post(() -> timerView.setText("Mic error: " + e.getMessage())); }
            finally { if (rec != null) try { rec.stop(); rec.release(); } catch (Exception ignored) {} }
        }).start();
    }
    private void stopMic() { monitoring = false; micBtn.setText("Mic Test"); vuBar.setProgress(0); timerView.setText("Ready • DTMF enabled"); }
    @Override protected void onPause() { stopMic(); super.onPause(); }
}
