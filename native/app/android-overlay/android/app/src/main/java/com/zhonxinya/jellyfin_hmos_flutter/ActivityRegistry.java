package com.zhonxinya.jellyfin_hmos_flutter;

import android.app.Activity;

import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.List;

/**
 * 当前 Activity 的弱引用注册表。
 *
 * <p>为什么需要：native 侧（libjellyfin_native.so）通过 JNI 调用 {@link JfVideoLayer} 的静态方法，
 * 而静态方法拿不到 Activity。由 {@link EntryEntryAbilityActivity} 在生命周期里登记，
 * JfVideoLayer 据此把 SurfaceView 加到正确的 decorView 上。
 */
public final class ActivityRegistry {
    private static final List<WeakReference<Activity>> ACTIVITIES = new ArrayList<>();

    private ActivityRegistry() {
    }

    public static synchronized void register(Activity activity) {
        if (activity == null) {
            return;
        }
        // 去掉已失效的项，顺带避免重复登记
        for (int i = ACTIVITIES.size() - 1; i >= 0; i--) {
            Activity existing = ACTIVITIES.get(i).get();
            if (existing == null || existing == activity) {
                ACTIVITIES.remove(i);
            }
        }
        ACTIVITIES.add(new WeakReference<>(activity));
    }

    public static synchronized void unregister(Activity activity) {
        for (int i = ACTIVITIES.size() - 1; i >= 0; i--) {
            Activity existing = ACTIVITIES.get(i).get();
            if (existing == null || existing == activity) {
                ACTIVITIES.remove(i);
            }
        }
    }

    /** 最近登记且仍在运行的 Activity（后进先出，适配多实例） */
    public static synchronized List<Activity> snapshot() {
        List<Activity> out = new ArrayList<>();
        for (int i = ACTIVITIES.size() - 1; i >= 0; i--) {
            Activity activity = ACTIVITIES.get(i).get();
            if (activity == null) {
                ACTIVITIES.remove(i);
            } else {
                out.add(activity);
            }
        }
        return out;
    }
}
