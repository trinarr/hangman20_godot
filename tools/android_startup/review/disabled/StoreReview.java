package com.godot.game;

import android.app.Activity;
import java.util.function.Consumer;

final class StoreReview {
    static final String STORE = "";

    static boolean isSupported() {
        return false;
    }

    static void prepare(Activity activity, Consumer<Runnable> ready) {}
}
