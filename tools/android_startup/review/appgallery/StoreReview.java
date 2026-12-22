package com.godot.game;

import android.app.Activity;
import android.content.Intent;
import java.util.function.Consumer;

final class StoreReview {
    static final String STORE = "appgallery";

    static boolean isSupported() {
        return true;
    }

    static void prepare(Activity activity, Consumer<Runnable> ready) {
        Intent intent = new Intent("com.huawei.appmarket.intent.action.guidecomment");
        intent.setPackage("com.huawei.appmarket");
        // InAppReview catches unavailable activities before persisting the attempt.
        ready.accept(() -> activity.startActivityForResult(intent, 1001));
    }
}
