package com.godot.game;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.SystemClock;
import android.util.Log;
import java.util.concurrent.atomic.AtomicInteger;

final class InAppReview {
    private static final String TAG = "HangmanReview";
    private static final long PREPARATION_WINDOW_MS = 10_000;
    private final Activity activity;
    private final AtomicInteger generation = new AtomicInteger();
    private boolean requested;

    InAppReview(Activity activity) {
        this.activity = activity;
    }

    void request(String store) {
        if (!StoreReview.STORE.equals(store) || store.isEmpty()) {
            return;
        }
        int ticket = generation.get();
        activity.runOnUiThread(() -> prepare(ticket, store));
    }

    void cancel() {
        generation.incrementAndGet();
    }

    private boolean canShow(int ticket) {
        return generation.get() == ticket && !activity.isFinishing() && !activity.isDestroyed()
                && activity.hasWindowFocus();
    }

    private void prepare(int ticket, String store) {
        if (requested || !canShow(ticket) || !StoreReview.isSupported()) {
            return;
        }
        SharedPreferences settings = activity.getSharedPreferences("in_app_review", Context.MODE_PRIVATE);
        if (settings.getBoolean(store, false)) {
            return;
        }
        requested = true;
        long startedAt = SystemClock.elapsedRealtime();
        try {
            StoreReview.prepare(activity, launch -> activity.runOnUiThread(() -> {
                if (!canShow(ticket) || SystemClock.elapsedRealtime() - startedAt > PREPARATION_WINDOW_MS
                        || settings.getBoolean(store, false)) {
                    return;
                }
                try {
                    launch.run();
                    // The store can suppress the sheet. An attempt is all we record.
                    settings.edit().putBoolean(store, true).apply();
                } catch (RuntimeException error) {
                    Log.d(TAG, "Review launch unavailable: " + error.getClass().getSimpleName());
                }
            }));
        } catch (RuntimeException error) {
            Log.d(TAG, "Review preparation unavailable: " + error.getClass().getSimpleName());
        }
    }
}
