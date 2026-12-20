package com.godot.game;

import android.app.Activity;
import android.util.Log;
import com.google.android.play.core.review.ReviewManagerFactory;
import java.util.function.Consumer;

final class StoreReview {
    static final String STORE = "google_play";

    static boolean isSupported() {
        return true;
    }

    static void prepare(Activity activity, Consumer<Runnable> ready) {
        var manager = ReviewManagerFactory.create(activity);
        manager.requestReviewFlow().addOnCompleteListener(task -> {
            if (task.isSuccessful()) {
                ready.accept(() -> manager.launchReviewFlow(activity, task.getResult())
                        .addOnCompleteListener(result -> Log.d("HangmanReview", "Google Play review flow finished")));
            } else {
                Log.d("HangmanReview", "Google Play review preparation unavailable");
            }
        });
    }
}
