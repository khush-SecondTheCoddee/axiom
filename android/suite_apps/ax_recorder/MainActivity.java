package dev.axiom.recorder;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.media.MediaPlayer;
import android.media.MediaRecorder;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.File;
import java.text.SimpleDateFormat;
import java.util.Arrays;
import java.util.Date;
import java.util.Locale;

public final class MainActivity extends Activity {
    private static boolean nativeReady = false;
    static {
        try {
            System.loadLibrary("ax_recorder_a64");
            System.loadLibrary("ax_recorder_jni");
            nativeReady = true;
        } catch (Throwable ignored) {}
    }

    private native long nativeVersion();
    private native long nativeBps(long hz, long bits, long ch);
    private native long nativeDurSec(long bytes, long bps);

    private static final int ACCENT = 0xfff87171;
    private static final int REQ_MIC = 401;
    private MediaRecorder recorder;
    private MediaPlayer player;
    private boolean recording = false;
    private long recStart = 0;
    private String playingPath = "";
    private Button recBtn;
    private TextView timerView, infoView;
    private ProgressBar meter;
    private LinearLayout listBox;
    private final Handler handler = new Handler(Looper.getMainLooper());

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
    private GradientDrawable box(int fill, int stroke, int rad) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill); d.setCornerRadius(dp(rad));
        if (stroke != 0) d.setStroke(2, stroke);
        return d;
    }

    private File recDir() {
        File d = new File(getFilesDir(), "recordings");
        if (!d.exists()) d.mkdirs();
        return d;
    }

    private final Runnable poll = new Runnable() {
        @Override
        public void run() {
            if (recording && recorder != null) {
                long sec = (System.currentTimeMillis() - recStart) / 1000;
                timerView.setText(String.format(Locale.US, "REC  %02d:%02d", sec / 60, sec % 60));
                int amp = 0;
                try { amp = Math.min(100, recorder.getMaxAmplitude() / 280); } catch (Exception ignored) {}
                meter.setProgress(amp);
                handler.postDelayed(this, 100);
            }
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff0d1117);
        root.setPadding(dp(14), dp(36), dp(14), dp(16));

        TextView title = new TextView(this);
        title.setText("Axiom Recorder");
        title.setTextColor(0xffe6edf3); title.setTextSize(24f);
        title.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        root.addView(title);

        long bps = nativeReady ? nativeBps(16000, 16, 1) : 32000;
        infoView = new TextView(this);
        infoView.setText((nativeReady ? "ARM64 LIVE (v" + nativeVersion() + ")" : "JAVA") + " • PCM ref " + bps + " B/s • AAC .m4a");
        infoView.setTextColor(0xff3fb950); infoView.setTextSize(11.5f); infoView.setTypeface(Typeface.MONOSPACE);
        infoView.setPadding(0, dp(2), 0, dp(12));
        root.addView(infoView);

        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setGravity(Gravity.CENTER_HORIZONTAL);
        card.setBackground(box(0xff161b22, 0xff30363d, 14));
        card.setPadding(dp(16), dp(18), dp(16), dp(18));

        timerView = new TextView(this);
        timerView.setText("READY  00:00");
        timerView.setTextColor(0xffe6edf3); timerView.setTextSize(32f);
        timerView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        card.addView(timerView);

        meter = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        meter.setMax(100);
        LinearLayout.LayoutParams mlp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(10));
        mlp.topMargin = dp(12); mlp.bottomMargin = dp(14);
        meter.setLayoutParams(mlp);
        card.addView(meter);

        recBtn = new Button(this);
        recBtn.setText("● Start Recording");
        recBtn.setAllCaps(false); recBtn.setTextSize(16f); recBtn.setTextColor(0xff0d1117);
        recBtn.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        recBtn.setBackground(box(ACCENT, 0, 12));
        recBtn.setPadding(dp(20), dp(12), dp(20), dp(12));
        recBtn.setOnClickListener(v -> toggleRec());
        card.addView(recBtn);
        root.addView(card);

        TextView lbl = new TextView(this);
        lbl.setText("RECORDINGS"); lbl.setTextColor(0xff8b949e); lbl.setTextSize(11.5f);
        lbl.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        lbl.setPadding(dp(2), dp(14), dp(2), dp(6));
        root.addView(lbl);

        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this); listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox); root.addView(scroll);

        setContentView(root);
        renderList();
    }

    private void toggleRec() {
        if (recording) { stopRec(); return; }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, REQ_MIC);
            return;
        }
        startRec();
    }

    @Override
    public void onRequestPermissionsResult(int req, String[] perms, int[] res) {
        super.onRequestPermissionsResult(req, perms, res);
        if (req == REQ_MIC && res.length > 0 && res[0] == PackageManager.PERMISSION_GRANTED) startRec();
        else timerView.setText("MIC DENIED");
    }

    private void startRec() {
        stopPlay();
        String name = "rec_" + new SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(new Date()) + ".m4a";
        File out = new File(recDir(), name);
        try {
            recorder = new MediaRecorder();
            recorder.setAudioSource(MediaRecorder.AudioSource.MIC);
            recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4);
            recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC);
            recorder.setAudioSamplingRate(44100);
            recorder.setAudioEncodingBitRate(96000);
            recorder.setOutputFile(out.getAbsolutePath());
            recorder.prepare();
            recorder.start();
            recording = true;
            recStart = System.currentTimeMillis();
            recBtn.setText("■ Stop Recording");
            recBtn.setBackground(box(0xfff59e0b, 0, 12));
            handler.post(poll);
        } catch (Exception e) {
            timerView.setText("REC ERR");
            infoView.setText("Error: " + e.getMessage());
        }
    }

    private void stopRec() {
        recording = false;
        handler.removeCallbacks(poll);
        if (recorder != null) {
            try { recorder.stop(); } catch (Exception ignored) {}
            try { recorder.release(); } catch (Exception ignored) {}
            recorder = null;
        }
        meter.setProgress(0);
        timerView.setText("READY  00:00");
        recBtn.setText("● Start Recording");
        recBtn.setBackground(box(ACCENT, 0, 12));
        renderList();
    }

    private void stopPlay() {
        if (player != null) {
            try { player.stop(); player.release(); } catch (Exception ignored) {}
            player = null;
        }
        playingPath = "";
    }

    private void togglePlay(File f) {
        if (f.getAbsolutePath().equals(playingPath)) { stopPlay(); renderList(); return; }
        stopPlay();
        try {
            player = new MediaPlayer();
            player.setDataSource(f.getAbsolutePath());
            player.prepare();
            player.setOnCompletionListener(mp -> { stopPlay(); renderList(); });
            player.start();
            playingPath = f.getAbsolutePath();
        } catch (Exception ignored) { stopPlay(); }
        renderList();
    }

    private void renderList() {
        listBox.removeAllViews();
        File[] files = recDir().listFiles();
        if (files == null || files.length == 0) {
            TextView e = new TextView(this);
            e.setText("No recordings yet."); e.setTextColor(0xff8b949e); e.setTextSize(13.5f);
            listBox.addView(e); return;
        }
        Arrays.sort(files, (a, b) -> Long.compare(b.lastModified(), a.lastModified()));
        for (File f : files) {
            long kb = f.length() / 1024;
            long est = nativeReady ? nativeDurSec(f.length(), 12000) : (f.length() / 12000);
            boolean isP = f.getAbsolutePath().equals(playingPath);
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL); row.setGravity(Gravity.CENTER_VERTICAL);
            row.setBackground(box(0xff161b22, 0xff30363d, 10));
            row.setPadding(dp(10), dp(8), dp(8), dp(8));
            LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            rlp.bottomMargin = dp(6); row.setLayoutParams(rlp);

            TextView tv = new TextView(this);
            tv.setText(f.getName() + "\n" + kb + " KB • ~" + est + "s");
            tv.setTextColor(0xffe6edf3); tv.setTextSize(12.5f); tv.setTypeface(Typeface.MONOSPACE);
            tv.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

            Button play = new Button(this);
            play.setText(isP ? "Stop" : "Play"); play.setAllCaps(false); play.setTextColor(0xff0d1117);
            play.setBackground(box(isP ? 0xfff59e0b : 0xff3fb950, 0, 7));
            play.setOnClickListener(v -> togglePlay(f));

            Button del = new Button(this);
            del.setText("Del"); del.setAllCaps(false); del.setTextColor(ACCENT);
            del.setBackground(box(0xff2d1b1b, ACCENT, 7));
            LinearLayout.LayoutParams dlp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            dlp.leftMargin = dp(4); del.setLayoutParams(dlp);
            del.setOnClickListener(v -> { if (isP) stopPlay(); f.delete(); renderList(); });

            row.addView(tv); row.addView(play); row.addView(del);
            listBox.addView(row);
        }
    }

    @Override protected void onPause() { if (recording) stopRec(); stopPlay(); super.onPause(); }
}
