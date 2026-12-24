#!/usr/bin/env python3
"""Install the Home readiness and store review bridges in the Godot Android template."""
import argparse
from pathlib import Path
import re
import zipfile
from generate_startup_assets import prepare_assets

ROOT = Path(__file__).resolve().parents[1]
STARTUP_TEXTURES = ("flash_assets/life_ticket_icon.png", "flash_assets/torn_ticket_icon.png")
ORIGINAL = "splashScreen.setKeepOnScreenCondition(() -> godot.getRunStatus() != Godot.RunStatus.STARTED);"
LEGACY_REPLACEMENT = "HomeStartupGate.install(splashScreen, godot);"
LEGACY_METHODS = """
    // Home startup bridge. Kept for JavaObject calls from GDScript.
    @androidx.annotation.Keep
    public void finishHomeStartup() {
        HomeStartupGate.finish();
    }

    @androidx.annotation.Keep
    public boolean isHomeStartupSplashDismissed() {
        return HomeStartupGate.isDismissed();
    }
"""
REPLACEMENT = "homeStartupGate.install(splashScreen, godot);"
METHODS = """
    private final HomeStartupGate homeStartupGate = new HomeStartupGate(this);

    // Home startup bridge. Kept for JavaObject calls from GDScript.
    @androidx.annotation.Keep
    public void finishHomeStartup() {
        homeStartupGate.finish();
    }

    @androidx.annotation.Keep
    public boolean isHomeStartupSplashDismissed() {
        Godot godot = getGodot();
        return homeStartupGate.isDismissed() || (godot != null && !godot.getDisableGodotSplash());
    }
"""
REVIEW_METHODS = """
    private final InAppReview inAppReview = new InAppReview(this);

    @androidx.annotation.Keep
    public void requestInAppReview(String store) {
        inAppReview.request(store);
    }

    @androidx.annotation.Keep
    public void cancelInAppReview() {
        inAppReview.cancel();
    }
"""
REVIEW_SDK_MARKERS = {
    "appgallery": b"com.huawei.appmarket.intent.action.guidecomment",
    "google_play": b"Lcom/google/android/play/core/review/ReviewManagerFactory;",
    "rustore": b"Lru/rustore/sdk/review/RuStoreReviewManagerFactory;",
}
# R8 can inline both stores' factories into StoreReview.prepare.
# Require the complete store-specific IPC signature when the factory is gone.
REVIEW_PROTOCOLS = {
    "google_play": {
        b"com.google.android.finsky.BIND_IN_APP_REVIEW_SERVICE",
        b"com.google.android.play.core.inappreview.protocol.IInAppReviewServiceCallback",
    },
    "rustore": {
        b"ru.vk.store.provider.review.RemoteReviewFlowProvider",
        b"ru.vk.store.provider.review.RequestReviewFlowCallback",
        b"ru.vk.store.provider.review.LaunchReviewFlowCallback",
    },
}


def verify_package(path: Path, review_store: str | None = None) -> None:
    """Check the Android bridge and imported startup assets in the actual APK/AAB."""
    required = {b'finishHomeStartup', b'isHomeStartupSplashDismissed', b'HomeStartupGate'}
    review_bridge = {b'requestInAppReview', b'cancelInAppReview'}
    review_sdks = set()
    missing_protocols = REVIEW_PROTOCOLS.copy()
    with zipfile.ZipFile(path) as archive:
        names = set(archive.namelist())
        for name in names:
            if name.endswith('.dex'):
                data = archive.read(name)
                required = {marker for marker in required if marker not in data}
                if review_store is not None:
                    review_bridge = {marker for marker in review_bridge if marker not in data}
                    review_sdks.update(store for store, marker in REVIEW_SDK_MARKERS.items() if marker in data)
                    for store, markers in missing_protocols.items():
                        missing_protocols[store] = {marker for marker in markers if marker not in data}
        if required:
            raise ValueError('Android package has no complete Home startup bridge; prepare and rebuild the Gradle template')
        if review_store is not None:
            review_sdks.update(store for store, missing in missing_protocols.items() if not missing)
            expected_sdks = {review_store} if review_store else set()
            if review_bridge or review_sdks != expected_sdks:
                raise ValueError('Android package has an incorrect in-app review bridge or store SDK; prepare and rebuild the Gradle template')
        roots = [name.removesuffix("project.binary") for name in names
                 if name == "assets/project.binary" or name.endswith("/assets/project.binary")]
        if len(roots) != 1:
            raise ValueError("Android package has no unique Godot resource directory")
        prefix = roots[0]
        for texture in STARTUP_TEXTURES:
            descriptor = prefix + texture + ".import"
            targets = re.findall(r'^path(?:\.[^=]+)?="res://([^"]+)"',
                                 archive.read(descriptor).decode("utf-8"), re.M) if descriptor in names else []
            if not targets or any(prefix + target not in names for target in targets):
                raise ValueError(f"Android package is missing startup texture {texture}; import resources and rebuild")


ASSET_PACK = '    assetPacks = [":assetPackInstallTime"]'
ASSET_LAYOUT = """    // Godot 4.8 writes AAB assets here even when Play Asset Delivery is unavailable.
    def appGalleryBundle = gradle.startParameter.taskNames.any { it == 'bundleStandardRelease' } &&
        file('src/release/AndroidManifest.xml').getText('UTF-8').contains('<!-- godot-appgallery -->')
    if (appGalleryBundle) {
        sourceSets.main.assets.srcDirs = ['assetPackInstallTime/src/main/assets']
    } else {
        assetPacks = [":assetPackInstallTime"]
    }"""


def prepare(template: Path, check: bool = False) -> None:
    if template.resolve() == (ROOT / "android/build").resolve():
        prepare_assets(check)
    module = template / "dataLib"
    directory = module / "src/main/java/com/godot/game"
    activity = directory / "GodotApp.java"
    if not activity.is_file():
        raise ValueError(f"Install the Godot 4.8 Android/Gradle Build Template; missing {activity}")
    source = activity.read_text(encoding="utf-8")
    updated = source
    if ORIGINAL in source and REPLACEMENT not in source and "finishHomeStartup" not in source:
        if source.count(ORIGINAL) != 1 or not source.rstrip().endswith("}"):
            raise ValueError("Unsupported Godot splash template")
        updated = source.replace(ORIGINAL, REPLACEMENT).rstrip()[:-1] + METHODS + "}\n"
    elif source.count(LEGACY_REPLACEMENT) == 1 and source.count(LEGACY_METHODS) == 1 and REPLACEMENT not in source:
        updated = source.replace(LEGACY_REPLACEMENT, REPLACEMENT).replace(LEGACY_METHODS, METHODS)
    elif source.count(REPLACEMENT) != 1 or METHODS not in source:
        raise ValueError("Unsupported or partially modified Godot splash template")
    if "requestInAppReview" not in updated and "cancelInAppReview" not in updated:
        updated = updated.rstrip()[:-1] + REVIEW_METHODS + "}\n"
    elif updated.count(REVIEW_METHODS) != 1:
        raise ValueError("Unsupported or partially modified Android in-app review bridge")
    helper = directory / "HomeStartupGate.java"
    expected = (ROOT / "tools/android_startup/HomeStartupGate.java").read_bytes()
    build = template / "build.gradle"
    build_source = build.read_text(encoding="utf-8")
    anchor = "apply from: 'config.gradle'"
    guard_apply = "apply from: 'dev_build_guard.gradle'"
    if build_source.count(anchor) != 1 or build_source.count(guard_apply) > 1:
        raise ValueError("Unsupported Android Gradle template")
    updated_build = build_source if guard_apply in build_source else build_source.replace(anchor, anchor + "\n" + guard_apply, 1)
    engine_apply = "apply from: 'release_engine_guard.gradle'"
    if build_source.count(engine_apply) > 1:
        raise ValueError("Duplicate release engine guard")
    if engine_apply not in updated_build:
        updated_build = updated_build.replace(anchor, anchor + "\n" + engine_apply, 1)
    if ASSET_LAYOUT not in updated_build:
        if updated_build.splitlines().count(ASSET_PACK) != 1:
            raise ValueError("Unsupported Android asset pack configuration")
        updated_build = updated_build.replace(ASSET_PACK, ASSET_LAYOUT, 1)
    review_build = module / "build.gradle"
    review_build_source = review_build.read_text(encoding="utf-8")
    review_apply = "apply from: 'android_review.gradle'"
    if review_build_source.count(review_apply) > 1:
        raise ValueError("Duplicate Android in-app review configuration")
    updated_review_build = review_build_source
    if review_apply not in review_build_source:
        updated_review_build = review_build_source.rstrip() + "\n\n" + review_apply + "\n"
    guard = template / "dev_build_guard.gradle"
    expected_guard = (ROOT / "tools/android_startup/dev_build_guard.gradle").read_bytes()
    engine_guard = template / "release_engine_guard.gradle"
    expected_engine_guard = (ROOT / "tools/android_startup/release_engine_guard.gradle").read_bytes()
    review_root = ROOT / "tools/android_startup/review"
    review_files = {
        directory / "InAppReview.java": (review_root / "InAppReview.java").read_bytes(),
        module / "android_review.gradle": (review_root / "android_review.gradle").read_bytes(),
        **{module / "review" / store / "StoreReview.java": (review_root / store / "StoreReview.java").read_bytes()
           for store in (*REVIEW_SDK_MARKERS, "disabled")},
    }
    if check:
        if (source != updated or not helper.exists() or helper.read_bytes() != expected
                or build_source != updated_build or review_build_source != updated_review_build
                or not guard.exists() or guard.read_bytes() != expected_guard
                or not engine_guard.exists() or engine_guard.read_bytes() != expected_engine_guard
                or any(not path.exists() or path.read_bytes() != data for path, data in review_files.items())):
            raise ValueError("Android startup or in-app review preparation is missing or outdated")
    else:
        if source != updated:
            activity.write_text(updated, encoding="utf-8", newline="\n")
        helper.write_bytes(expected)
        build.write_text(updated_build, encoding="utf-8", newline="\n")
        review_build.write_text(updated_review_build, encoding="utf-8", newline="\n")
        guard.write_bytes(expected_guard)
        engine_guard.write_bytes(expected_engine_guard)
        for path, data in review_files.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--template", type=Path, default=ROOT / "android/build")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    try:
        prepare(args.template, args.check)
    except (OSError, ValueError) as error:
        parser.exit(1, str(error) + "\n")
    print("Android startup template verified" if args.check else "Android startup template prepared")


if __name__ == "__main__":
    main()
