package com.zhonxinya.jellyfin_hmos_flutter;

import android.os.Bundle;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;

import ohos.stage.ability.adapter.StageActivity;


/**
 * Example ace activity class, which will load ArkUI-X ability instance.
 * StageActivity is provided by ArkUI-X
 * @see <a href=
 * "https://gitee.com/arkui-crossplatform/doc/blob/master/contribute/tutorial/how-to-build-Android-app.md">
 * to build android library</a>
 *
 * <p>适配 Android TV 遥控器：ArkUI-X 的内容视图是 SurfaceView（WindowViewAospSurface），
 * 只有它持有 Android View 焦点时按键才会经 onKeyDown 送进 ArkUI 引擎（键码由 native 层
 * 的 KeyCodeToAceKeyCode 负责转换，Java 层不要重复翻译，否则会变成 KEY_UNKNOWN）。
 * 电视上窗口焦点与内容视图焦点可能不同步，表现为遥控器完全无响应，故在这里兜底。
 *
 * <p>本文件是 .arkui-x/android 生成工程的 overlay 源：生成目录不入库，构建脚本会在
 * ace 打包前把它复制回去，避免重新执行 ace modify 后丢掉遥控器兜底逻辑。
 */
public class EntryEntryAbilityActivity extends StageActivity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        setInstanceName("com.zhonxinya.jellyfin_hmos_flutter:entry:EntryAbility:");
        ActivityRegistry.register(this);
        super.onCreate(savedInstanceState);
    }

    @Override
    protected void onDestroy() {
        // 播放层持有 decorView 上的 SurfaceView，Activity 销毁前必须释放，否则 Surface 悬空
        JfVideoLayer.close();
        ActivityRegistry.unregister(this);
        super.onDestroy();
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        // 每次按键前确认内容视图持有焦点：首帧、重建 Surface 后焦点可能丢，丢了按键就进不了引擎
        ensureAceContentViewFocus();
        return super.dispatchKeyEvent(event);
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) {
            // 内容视图可能晚于窗口焦点创建，立即要一次并延迟补几次
            final View decor = getWindow() == null ? null : getWindow().getDecorView();
            if (decor == null) {
                return;
            }
            final Runnable task = new Runnable() {
                @Override
                public void run() {
                    ensureAceContentViewFocus();
                }
            };
            decor.post(task);
            decor.postDelayed(task, 300);
            decor.postDelayed(task, 1000);
        }
    }

    private void ensureAceContentViewFocus() {
        if (getWindow() == null) {
            return;
        }
        final View decor = getWindow().getDecorView();
        if (decor == null) {
            return;
        }
        final View current = getCurrentFocus();
        if (current != null && isAceContentView(current)) {
            return;
        }
        final View aceView = findAceContentView(decor);
        if (aceView == null || aceView.isFocused()) {
            return;
        }
        aceView.setFocusable(true);
        aceView.setFocusableInTouchMode(true);
        aceView.requestFocus();
    }

    private static boolean isAceContentView(View view) {
        return view.getClass().getName().startsWith("ohos.ace.adapter.WindowView")
            || view instanceof android.view.SurfaceView
            || view instanceof android.view.TextureView;
    }

    /** 深度优先找到 ArkUI-X 的内容视图（WindowViewSurface/Texture），找不到时回退到任意 SurfaceView。 */
    private static View findAceContentView(View root) {
        if (root == null) {
            return null;
        }
        if (root.getClass().getName().startsWith("ohos.ace.adapter.WindowView")) {
            return root;
        }
        if (root instanceof ViewGroup) {
            final ViewGroup group = (ViewGroup) root;
            for (int i = 0; i < group.getChildCount(); i++) {
                final View found = findAceContentView(group.getChildAt(i));
                if (found != null) {
                    return found;
                }
            }
        }
        if (root instanceof android.view.SurfaceView || root instanceof android.view.TextureView) {
            return root;
        }
        return null;
    }
}
