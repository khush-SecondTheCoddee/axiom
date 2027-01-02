package dev.axiom.recorder;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.pm.PackageManager;
import android.graphics.Typeface;
import android.media.MediaPlayer;
import android.media.MediaRecorder;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.axiom.ui.AxiomUi;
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
    private static final int[] BITRATES = {64000, 96000, 128000};
    private static final String[] QLABELS = {"64k Voice", "96k Std", "128k HQ"};
    private AxiomUi ui;
    private int qualityIdx = 1;
    private MediaRecorder recorder;
    private MediaPlayer player;
    private boolean recording = false;
    private long recStart = 0;
    private String playingPath = "";
    private Button recBtn;
    private TextView timerView;
    private ProgressBar meter;
    private LinearLayout listBox, qBar;
    private final Handler handler = new Handler(Looper.getMainLooper());

    private File recDir() { File d = new File(getFilesDir(), "recordings"); if (!d.exists()) d.mkdirs(); return d; }

    private final Runnable poll = new Runnable() {
        @Override public void run() {
            if (recording && recorder != null) {
                long sec = (System.currentTimeMillis() - recStart) / 1000;
                timerView.setText(String.format(Locale.US, "REC  %02d:%02d", sec / 60, sec % 60));
                int amp = 0; try { amp = Math.min(100, recorder.getMaxAmplitude() / 280); } catch (Exception ignored) {}
                meter.setProgress(amp); handler.postDelayed(this, 100);
            }
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ui = new AxiomUi(this, ACCENT);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(ui.bg);
        ui.applySafeInsets(root, 14, 12, 12);

        long bps = nativeReady ? nativeBps(16000, 16, 1) : 32000;
        root.addView(ui.header("R", "Axiom Recorder",
                "AAC .m4a • PCM ref " + bps + " B/s", nativeReady));

        qBar = new LinearLayout(this); qBar.setOrientation(LinearLayout.HORIZONTAL);
        root.addView(qBar, ui.matchWrap(0, 10));

        LinearLayout card = ui.card(18);
        card.setGravity(Gravity.CENTER_HORIZONTAL);
        timerView = new TextView(this); timerView.setText("READY  00:00");
        timerView.setTextColor(ui.text); timerView.setTextSize(34f);
        timerView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        card.addView(timerView);

        meter = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        meter.setMax(100); card.addView(meter, ui.matchWrap(12, 14));

        recBtn = ui.primaryBtn("● Start Recording");
        recBtn.setOnClickListener(v -> toggleRec());
        card.addView(recBtn, ui.matchWrap(0, 0));
        root.addView(card, ui.matchWrap(0, 8));

        root.addView(ui.sectionLabel("Recordings"));
        ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        listBox = new LinearLayout(this); listBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(listBox); root.addView(scroll);

        setContentView(root);
        renderQuality(); renderList();
    }

    private void renderQuality() {
        qBar.removeAllViews();
        for (int i = 0; i < QLABELS.length; i++) {
            final int qi = i;
            Button b = ui.chipBtn(QLABELS[i], qualityIdx == i);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, ui.dp(34), 1f);
            lp.setMargins(ui.dp(3), 0, ui.dp(3), 0); b.setLayoutParams(lp);
            b.setOnClickListener(v -> { qualityIdx = qi; renderQuality(); });
            qBar.addView(b);
        }
    }

    private void toggleRec() {
        if (recording) { stopRec(); return; }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, REQ_MIC); return;
        }
        startRec();
    }

    @Override public void onRequestPermissionsResult(int req, String[] p, int[] r) {
        super.onRequestPermissionsResult(req, p, r);
        if (req == REQ_MIC && r.length > 0 && r[0] == PackageManager.PERMISSION_GRANTED) startRec();
        else ui.toast("Microphone permission denied");
    }

    private void startRec() {
        stopPlay();
        File out = new File(recDir(), "rec_" + new SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(new Date()) + ".m4a");
        try {
            recorder = new MediaRecorder();
            recorder.setAudioSource(MediaRecorder.AudioSource.MIC);
            recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4);
            recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC);
            recorder.setAudioSamplingRate(44100);
            recorder.setAudioEncodingBitRate(BITRATES[qualityIdx]);
            recorder.setOutputFile(out.getAbsolutePath());
            recorder.prepare(); recorder.start();
            recording = true; recStart = System.currentTimeMillis();
            recBtn.setText("■ Stop Recording"); handler.post(poll);
        } catch (Exception e) { ui.toast("Rec error: " + e.getMessage()); }
    }

    private void stopRec() {
        recording = false; handler.removeCallbacks(poll);
        if (recorder != null) { try { recorder.stop(); } catch (Exception ignored) {} try { recorder.release(); } catch (Exception ignored) {} recorder = null; }
        meter.setProgress(0); timerView.setText("READY  00:00");
        recBtn.setText("● Start Recording"); renderList();
    }

    private void stopPlay() {
        if (player != null) { try { player.stop(); player.release(); } catch (Exception ignored) {} player = null; }
        playingPath = "";
    }

    private void togglePlay(File f) {
        if (f.getAbsolutePath().equals(playingPath)) { stopPlay(); renderList(); return; }
        stopPlay();
        try {
            player = new MediaPlayer(); player.setDataSource(f.getAbsolutePath()); player.prepare();
            player.setOnCompletionListener(mp -> { stopPlay(); renderList(); });
            player.start(); playingPath = f.getAbsolutePath();
        } catch (Exception ignored) { stopPlay(); }
        renderList();
    }

    private void renameFile(File f) {
        EditText in = new EditText(this); in.setText(f.getName().replace(".m4a", ""));
        in.setTextColor(ui.text);
        LinearLayout w = new LinearLayout(this); w.setPadding(ui.dp(18), ui.dp(10), ui.dp(18), ui.dp(4));
        w.addView(in, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        new AlertDialog.Builder(this,
                ui.dark ? android.R.style.Theme_Material_Dialog_Alert : android.R.style.Theme_Material_Light_Dialog_Alert)
                .setTitle("Rename Recording").setView(w)
                .setPositiveButton("Rename", (d, wh) -> {
                    String n = in.getText().toString().trim().replaceAll("[^a-zA-Z0-9._-]", "_");
                    if (!n.isEmpty()) { f.renameTo(new File(recDir(), n + ".m4a")); renderList(); }
                }).setNegativeButton("Cancel", null).show();
    }

    private void renderList() {
        listBox.removeAllViews();
        File[] files = recDir().listFiles();
        if (files == null || files.length == 0) {
            LinearLayout c = ui.card(16);
            TextView e = new TextView(this); e.setText("No recordings yet.");
            e.setTextColor(ui.textDim); e.setGravity(Gravity.CENTER); c.addView(e); listBox.addView(c); return;
        }
        Arrays.sort(files, (a, b) -> Long.compare(b.lastModified(), a.lastModified()));
        for (File f : files) {
            long kb = f.length() / 1024;
            long est = nativeReady ? nativeDurSec(f.length(), BITRATES[qualityIdx] / 8) : (f.length() / 12000);
            boolean isP = f.getAbsolutePath().equals(playingPath);
            LinearLayout card = ui.card(12);
            LinearLayout row = new LinearLayout(this); row.setOrientation(LinearLayout.HORIZONTAL); row.setGravity(Gravity.CENTER_VERTICAL);
            TextView tv = new TextView(this); tv.setText(f.getName() + "\n" + kb + " KB • ~" + est + "s");
            tv.setTextColor(ui.text); tv.setTextSize(12.5f); tv.setTypeface(Typeface.MONOSPACE);
            tv.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            tv.setOnClickListener(v -> renameFile(f));
            Button play = ui.secondaryBtn(isP ? "Stop" : "Play", isP ? ui.warn : ui.ok);
            play.setOnClickListener(v -> togglePlay(f));
            Button del = ui.secondaryBtn("Del", ui.danger);
            LinearLayout.LayoutParams dlp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, ui.dp(34));
            dlp.leftMargin = ui.dp(4); del.setLayoutParams(dlp);
            del.setOnClickListener(v -> { if (isP) stopPlay(); f.delete(); renderList(); });
            row.addView(tv); row.addView(play); row.addView(del);
            card.addView(row); listBox.addView(card, ui.matchWrap(0, 8));
        }
    }
    @Override protected void onPause() { if (recording) stopRec(); stopPlay(); super.onPause(); }
}
