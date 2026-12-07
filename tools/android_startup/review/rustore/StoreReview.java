package com.godot.game;

import android.app.Activity;
import android.os.Build;
import android.util.Log;
import java.util.function.Consumer;
import ru.rustore.sdk.review.RuStoreReviewManagerFactory;

final class StoreReview {
    static final String STORE = "rustore";

    static boolean isSupported() {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O;
    }

    static void prepare(Activity activity, Consumer<Runnable> ready) {
        var manager = RuStoreReviewManagerFactory.INSTANCE.create(activity);
        manager.requestReviewFlow().addOnSuccessListener(info -> ready.accept(() ->
                manager.launchReviewFlow(info)
                        .addOnSuccessListener(result -> Log.d("HangmanReview", "RuStore review flow finished"))
                        .addOnFailureListener(error -> Log.d("HangmanReview", "RuStore review flow unavailable"))
        )).addOnFailureListener(error -> Log.d("HangmanReview", "RuStore review preparation unavailable"));
    }
}
