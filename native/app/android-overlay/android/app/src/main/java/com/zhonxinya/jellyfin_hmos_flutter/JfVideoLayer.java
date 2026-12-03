package com.zhonxinya.jellyfin_hmos_flutter;

import android.app.Activity;
import android.graphics.PixelFormat;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.util.Log;
import android.view.Gravity;
import android.view.Surface;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.FrameLayout;

/**
 * Android 端视频播放层（ArkUI-X 上没有可用的原生渲染通路，见 native/feature/player 的说明）。
 *
 * <p>实现方式：在 Activity 的 decorView 里加一个独立 {@link SurfaceView}（尺寸/位置由 ArkTS 按
 * XComponent 的屏幕矩形传入），播放交给系统 {@link MediaPlayer}（TCL 这类设备有硬件 H.264/HEVC
 * 解码器，1080p 播放几乎不占 CPU）。native 侧（libjellyfin_native.so）通过 JNI 调本类的静态方法。
 *
 * <p>为什么不用 XComponent + EGL：ArkUI-X 的 OHNativeWindow 在其 Android 后端不是标准
 * ANativeWindow，系统 eglCreateWindowSurface 直接返回 0x12241（实测），软解帧无法上屏。
 *
 * <p>图层顺序：SurfaceView 用 setZOrderMediaOverlay(true) 叠在 ArkUI 内容视图之上 —— 因此
 * ArkUI 的控制条会被视频层遮住。调用方需要把控制条放在视频区域之外（PlayerPage 的 Android 布局）。
 */
public final class JfVideoLayer {
    private static final String TAG = "JfVideoLayer";
    private static JfVideoLayer sInstance;

    private final Activity activity;
    private SurfaceView surfaceView;
    private MediaPlayer player;
    private String lastError = "";
    private boolean prepared = false;
    private boolean released = false;
    /** 待播放的地址：Surface 尚未创建时先存着，surfaceCreated 回调里再起播 */
    private String pendingUrl;
    private boolean pendingRequested = false;

    private JfVideoLayer(Activity activity) {
        this.activity = activity;
    }

    // ---------------------------------------------------------------- 对外静态 API

    /** 打开视频：url 必须已带鉴权参数（Jellyfin 的 api_key 在查询串里） */
    public static synchronized String open(String url, int x, int y, int w, int h) {
        try {
            JfVideoLayer layer = obtain();
            if (layer == null) {
                return "no-activity";
            }
            layer.openInternal(url, x, y, w, h);
            return "";
        } catch (Throwable t) {
            Log.e(TAG, "open failed", t);
            return String.valueOf(t.getMessage());
        }
    }

    public static synchronized void play() {
        JfVideoLayer layer = obtain();
        if (layer != null && layer.player != null && layer.prepared) {
            try {
                layer.player.start();
            } catch (Throwable t) {
                Log.e(TAG, "play failed", t);
            }
        }
    }

    public static synchronized void pause() {
        JfVideoLayer layer = obtain();
        if (layer != null && layer.player != null && layer.prepared) {
            try {
                layer.player.pause();
            } catch (Throwable t) {
                Log.e(TAG, "pause failed", t);
            }
        }
    }

    public static synchronized void seekTo(int positionMs) {
        JfVideoLayer layer = obtain();
        if (layer != null && layer.player != null && layer.prepared) {
            try {
                layer.player.seekTo(positionMs);
            } catch (Throwable t) {
                Log.e(TAG, "seek failed", t);
            }
        }
    }

    public static synchronized void setRect(int x, int y, int w, int h) {
        JfVideoLayer layer = obtain();
        if (layer != null) {
            layer.applyLayout(x, y, w, h);
        }
    }

    public static synchronized void close() {
        JfVideoLayer layer = sInstance;
        if (layer == null) {
            return;
        }
        layer.releaseInternal();
        sInstance = null;
    }

    /** 状态查询（JSON 片段，由 native 侧包成统一结果信封） */
    public static synchronized String state() {
        JfVideoLayer layer = sInstance;
        if (layer == null) {
            return "{\"opened\":false}";
        }
        int position = 0;
        int duration = 0;
        boolean playing = false;
        try {
            if (layer.player != null && layer.prepared) {
                position = layer.player.getCurrentPosition();
                duration = layer.player.getDuration();
                playing = layer.player.isPlaying();
            }
        } catch (Throwable ignored) {
        }
        return "{\"opened\":" + (layer.player != null) + ",\"prepared\":" + layer.prepared
                + ",\"playing\":" + playing + ",\"positionMs\":" + position
                + ",\"durationMs\":" + duration + ",\"error\":\"" + escape(layer.lastError) + "\"}";
    }

    // ---------------------------------------------------------------- 内部实现

    private static JfVideoLayer obtain() {
        Activity activity = currentActivity();
        if (activity == null) {
            return null;
        }
        if (sInstance != null && sInstance.activity == activity) {
            return sInstance;
        }
        // Activity 变了（页面重建/配置变更）：旧的播放层必须整体丢弃，否则 Surface 悬空
        if (sInstance != null) {
            sInstance.releaseInternal();
        }
        sInstance = new JfVideoLayer(activity);
        return sInstance;
    }

    private static Activity currentActivity() {
        for (Activity activity : ActivityRegistry.snapshot()) {
            if (!activity.isFinishing()) {
                return activity;
            }
        }
        return null;
    }

    private void openInternal(String url, int x, int y, int w, int h) {
        lastError = "";
        prepared = false;
        released = false;
        pendingUrl = null;
        pendingRequested = false;
        releasePlayer();
        ensureSurfaceView();
        applyLayout(x, y, w, h);
        // SurfaceView 的 Surface 是异步创建的：刚 addView 时 holder.getSurface() 往往还是
        // null，直接 setDisplay 会抛 "The surface has been released"。因此这里只在 Surface
        // 已就绪时起播，否则挂起，等 surfaceCreated 回调再播。
        pendingUrl = url;
        pendingRequested = true;
        startIfSurfaceReady();
    }

    /** Surface 就绪则真正起播；否则等待 surfaceCreated 回调 */
    private void startIfSurfaceReady() {
        if (!pendingRequested || pendingUrl == null) {
            return;
        }
        if (surfaceView == null) {
            return;
        }
        SurfaceHolder holder = surfaceView.getHolder();
        Surface surface = holder.getSurface();
        if (surface == null || !surface.isValid()) {
            return;
        }
        String url = pendingUrl;
        pendingUrl = null;
        pendingRequested = false;
        startPlayer(url, holder);
    }

    private void startPlayer(String url, SurfaceHolder holder) {
        try {
            player = new MediaPlayer();
            player.setAudioStreamType(AudioManager.STREAM_MUSIC);
            player.setDisplay(holder);
            player.setDataSource(url);
            player.setOnPreparedListener(new MediaPlayer.OnPreparedListener() {
                @Override
                public void onPrepared(MediaPlayer mp) {
                    prepared = true;
                    try {
                        mp.start();
                    } catch (Throwable t) {
                        lastError = "start failed: " + t.getMessage();
                        Log.e(TAG, lastError, t);
                    }
                }
            });
            player.setOnErrorListener(new MediaPlayer.OnErrorListener() {
                @Override
                public boolean onError(MediaPlayer mp, int what, int extra) {
                    lastError = "MediaPlayer error what=" + what + " extra=" + extra;
                    Log.e(TAG, lastError);
                    return true;
                }
            });
            player.setOnCompletionListener(new MediaPlayer.OnCompletionListener() {
                @Override
                public void onCompletion(MediaPlayer mp) {
                    Log.i(TAG, "playback completed");
                }
            });
            player.prepareAsync();
        } catch (Throwable t) {
            lastError = "open failed: " + t.getMessage();
            Log.e(TAG, lastError, t);
        }
    }

    private void ensureSurfaceView() {
        if (surfaceView != null) {
            return;
        }
        surfaceView = new SurfaceView(activity);
        surfaceView.getHolder().setFormat(PixelFormat.RGBA_8888);
        surfaceView.setZOrderMediaOverlay(true);
        // Surface 生命周期回调：只有 surfaceCreated 之后才能把 Surface 交给 MediaPlayer
        surfaceView.getHolder().addCallback(new SurfaceHolder.Callback() {
            @Override
            public void surfaceCreated(SurfaceHolder holder) {
                Log.i(TAG, "surface created");
                startIfSurfaceReady();
            }

            @Override
            public void surfaceChanged(SurfaceHolder holder, int format, int width, int height) {
                Log.i(TAG, "surface changed " + width + "x" + height);
            }

            @Override
            public void surfaceDestroyed(SurfaceHolder holder) {
                Log.i(TAG, "surface destroyed");
                releasePlayer();
            }
        });
        ViewGroup decor = (ViewGroup) activity.getWindow().getDecorView();
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
        params.gravity = Gravity.TOP | Gravity.LEFT;
        decor.addView(surfaceView, params);
    }

    private void applyLayout(int x, int y, int w, int h) {
        if (surfaceView == null) {
            return;
        }
        ViewGroup.LayoutParams raw = surfaceView.getLayoutParams();
        FrameLayout.LayoutParams params;
        if (raw instanceof FrameLayout.LayoutParams) {
            params = (FrameLayout.LayoutParams) raw;
        } else {
            params = new FrameLayout.LayoutParams(w, h);
        }
        params.gravity = Gravity.TOP | Gravity.LEFT;
        params.leftMargin = Math.max(0, x);
        params.topMargin = Math.max(0, y);
        params.width = Math.max(1, w);
        params.height = Math.max(1, h);
        surfaceView.setLayoutParams(params);
    }

    private void releasePlayer() {
        if (player != null) {
            try {
                player.reset();
                player.release();
            } catch (Throwable ignored) {
            }
            player = null;
        }
        prepared = false;
    }

    private void releaseInternal() {
        if (released) {
            return;
        }
        released = true;
        pendingUrl = null;
        pendingRequested = false;
        releasePlayer();
        if (surfaceView != null) {
            try {
                ViewGroup parent = (ViewGroup) surfaceView.getParent();
                if (parent != null) {
                    parent.removeView(surfaceView);
                }
            } catch (Throwable ignored) {
            }
            surfaceView = null;
        }
    }

    private static String escape(String s) {
        if (s == null) {
            return "";
        }
        return s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", " ");
    }
}
