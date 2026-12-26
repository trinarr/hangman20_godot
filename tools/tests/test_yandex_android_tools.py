from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import json

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from prepare_yandex_android import AGP_VERSION, GRADLE_VERSION, GRADLE_SHA256, prepare
from export_android import validate_store
from prepare_firebase_android import package_for_preset


class YandexAndroidPreparationTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("javac") and shutil.which("java"), "JDK required for native rewarded load regression")
    def test_cancelled_and_duplicate_rewarded_callbacks_cannot_replace_current_ad(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            helper = ROOT / "addons/GodotAndroidYandexAds/source/AdLoadGuard.java"
            test = root / "AdLoadGuardTest.java"
            test.write_text('''
package com.darkmoonight.godotandroidyandexads;
public class AdLoadGuardTest {
    static void check(boolean value) { if (!value) throw new AssertionError(); }
    public static void main(String[] args) {
        AdLoadGuard gate = new AdLoadGuard();
        check(!gate.isLoading());
        long first = gate.begin("first");
        check(gate.isLoading());
        check(!gate.cancel("unrelated"));
        check(gate.isLoading());
        check(gate.cancel("first"));
        check(!gate.isLoading());
        check(!gate.complete(first)); // callback caused by cancelLoading()
        long second = gate.begin("second");
        String cache = "empty";
        if (gate.complete(first)) cache = "stale success";
        check(cache.equals("empty"));
        check(!gate.cancel("first")); // late cancellation cannot cancel a replacement
        if (gate.complete(second)) cache = "current ad";
        check(!gate.isLoading()); // A completed loader is eligible for reuse.
        check(cache.equals("current ad"));
        if (gate.complete(first)) cache = "stale failure";
        if (gate.complete(second)) cache = "duplicate failure";
        check(cache.equals("current ad"));
        long third = gate.begin("third");
        gate.invalidate(); // Activity destruction
        check(!gate.isLoading());
        check(!gate.complete(third));
        long legacy = gate.begin("");
        check(gate.complete(legacy));
        check(!gate.complete(legacy));
        long reused = gate.begin("reused-loader");
        check(!gate.complete(legacy) && gate.isLoading());
        check(gate.complete(reused) && !gate.isLoading());
    }
}
''', encoding="utf-8")
            result = subprocess.run(["javac", "-encoding", "UTF-8", "-d", str(root), str(helper), str(test)], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)
            result = subprocess.run(["java", "-cp", str(root), "com.darkmoonight.godotandroidyandexads.AdLoadGuardTest"], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)

    @unittest.skipUnless(shutil.which("javac") and shutil.which("java"), "JDK required for native fullscreen recovery regression")
    def test_fullscreen_dispatch_expiry_and_verified_return(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            helper = ROOT / "addons/GodotAndroidYandexAds/source/FullscreenAdShow.java"
            test = root / "FullscreenAdShowTest.java"
            test.write_text('''
package com.darkmoonight.godotandroidyandexads;
public class FullscreenAdShowTest {
    static void check(boolean value, String scenario) {
        if (!value) throw new AssertionError(scenario);
    }
    public static void main(String[] args) {
        FullscreenAdShow<String> cancelled = new FullscreenAdShow<>("queued", true, 5000, 750);
        cancelled.expireQueued(4999);
        check(cancelled.pollResult().isEmpty(), "keep the request until its queue deadline");
        cancelled.expireQueued(5000);
        check(cancelled.pollResult().equals("failed") && !cancelled.tryDispatch(5001),
              "poll can cancel a queued request without waiting for the UI thread");
        FullscreenAdShow<String> dropped = new FullscreenAdShow<>("late-dispatch", true, 5000, 750);
        check(!dropped.tryDispatch(5000), "UI also enforces the deadline if no poll ran");

        FullscreenAdShow<String> show = new FullscreenAdShow<>("original", true, 5000, 750);
        check(show.tryDispatch(4999), "UI claims a live request");
        show.expireQueued(6000);
        check(show.pollResult().isEmpty(), "expiry cannot cancel an SDK show");
        show.shown = true;
        check(FullscreenAdShow.isCreativeActivity("com.yandex.mobile.ads.common.AdActivity"), "Yandex creative");
        check(FullscreenAdShow.isCreativeActivity("com.applovin.adview.AppLovinFullscreenActivity"), "AppLovin creative");
        check(!FullscreenAdShow.isCreativeActivity("com.applovin.impl.adview.activity.BrowserActivity"), "landing page");
        show.trackCreative("creative");
        show.forgetCreative("unrelated", true);
        check(!show.canRecover(7000, true), "unrelated activity cannot release the ad");
        show.forgetCreative("creative", false);
        check(!show.canRecover(8000, true), "Activity recreation is not dismissal");
        show.trackCreative("recreated");
        check(!show.canRecover(50000, false), "no elapsed-time cap while the creative is open");
        show.forgetCreative("recreated", true);
        check(!show.canRecover(60000, false), "click-through or background time cannot start grace");
        check(!show.canRecover(70000, true), "start grace after resume and focus");
        check(!show.canRecover(70749, true), "allow time for the SDK close callback");
        show.loseGameWindow();
        check(!show.canRecover(80000, true), "a second pause resets the grace period");
        check(show.canRecover(80750, true), "confirmed return with game window focus");
        show.trackCreative("replacement activity");
        check(!show.canRecover(90000, true), "another creative cancels pending recovery");
        show.forgetCreative("replacement activity", true);
        show.displayedAd = new Object();
        check(show.complete("recovered") && show.displayedAd == null, "release the shown ad after recovery");
        check(!show.complete("failed") && show.pollResult().equals("recovered_shown"), "late failure cannot change the outcome");
        FullscreenAdShow<String> missingShown = new FullscreenAdShow<>("missing-shown", false, 5000, 750);
        check(missingShown.tryDispatch(0), "dispatch missing-shown fixture");
        missingShown.trackCreative("creative");
        missingShown.forgetCreative("creative", true);
        check(missingShown.mayHaveShown(), "a contradictory failure cannot erase the receipt");
        check(!missingShown.canRecover(5000, true) && missingShown.canRecover(5750, true), "dedicated creative confirms return even without shown");
        check(missingShown.complete("recovered") && missingShown.pollResult().equals("recovered"), "do not synthesize SDK shown");
        FullscreenAdShow<String> inGame = new FullscreenAdShow<>("same-window", false, 5000, 750);
        check(inGame.tryDispatch(0), "dispatch same-window fixture");
        inGame.shown = true;
        inGame.noteClick();
        inGame.trackCreative("SDK activity opened by click");
        inGame.forgetCreative("SDK activity opened by click", true);
        check(!inGame.canRecover(5000, true), "return from a landing page does not close an untracked creative");
        check(inGame.complete("closed") && inGame.pollResult().equals("closed_shown"), "normal SDK close still works");
    }
}
''', encoding="utf-8")
            result = subprocess.run(["javac", "-encoding", "UTF-8", "-d", str(root), str(helper), str(test)], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)
            result = subprocess.run(["java", "-cp", str(root), "com.darkmoonight.godotandroidyandexads.FullscreenAdShowTest"], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_godot_multiline_dictionary_does_not_break_export_validation(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "data").mkdir()
            shutil.copy2(ROOT / "data/ad_store_profiles.json", root / "data/ad_store_profiles.json")
            (root / "export_presets.cfg").write_text(
                '[preset.0]\nname="Example Debug"\nplatform="Android"\ncustom_features="rustore"\n'
                '[preset.0.options]\ngradle_build/custom_theme_attributes={\n'
                '"[splash]android:windowSplashScreenBackground": "#000000"\n}\n'
                'package/unique_name="com.example.game"\n', encoding="utf-8")
            self.assertEqual(validate_store(root, "Example Debug", debug=True), "rustore")
            self.assertEqual(package_for_preset(root, "Example Debug"), "com.example.game")

    def test_store_exports_reject_missing_or_reused_production_units(self):
        self.assertEqual(validate_store(ROOT, "Hangman 2.0 RuStore"), "rustore")
        self.assertEqual(validate_store(ROOT, "Hangman 2.0 AppGallery"), "appgallery")
        self.assertEqual(validate_store(ROOT, "Hangman 2.0 Google Play Debug", debug=True), "google_play")
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "data").mkdir()
            shutil.copy2(ROOT / "export_presets.cfg", root / "export_presets.cfg")
            profiles = json.loads((ROOT / "data/ad_store_profiles.json").read_text(encoding="utf-8"))
            path = root / "data/ad_store_profiles.json"
            profiles["google_play"]["rewarded_id"] = ""
            path.write_text(json.dumps(profiles), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "missing or invalid"):
                validate_store(root, "Hangman 2.0 Google Play")
            profiles["google_play"] = dict(profiles["rustore"])
            path.write_text(json.dumps(profiles), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "own ad units"):
                validate_store(root, "Hangman 2.0 Google Play")
            profiles["google_play"].update(rewarded_id="R-M-999-2", interstitial_id="R-M-999-3", google_ads_enabled=True)
            path.write_text(json.dumps(profiles), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "Google Application ID"):
                validate_store(root, "Hangman 2.0 Google Play")
            profiles["google_play"]["google_application_id"] = "ca-app-pub-1234567890123456~1234567890"
            path.write_text(json.dumps(profiles), encoding="utf-8")
            self.assertEqual(validate_store(root, "Hangman 2.0 Google Play"), "google_play")

    def test_old_template_is_updated_and_repeatable(self):
        with tempfile.TemporaryDirectory() as directory:
            template = Path(directory)
            config = template / "config.gradle"
            config.write_text("ext.versions = [\n    androidGradlePlugin: '8.6.1',\n    compileSdk: 36,\n]\n", encoding="utf-8")
            wrapper = template / "gradle/wrapper/gradle-wrapper.properties"
            wrapper.parent.mkdir(parents=True)
            wrapper.write_text("distributionUrl=https\\://services.gradle.org/distributions/gradle-8.11.1-bin.zip\n", encoding="utf-8")
            with self.assertRaises(ValueError):
                prepare(template, check=True)
            prepare(template)
            snapshot = config.read_bytes()
            self.assertIn(f"androidGradlePlugin: '{AGP_VERSION}'", config.read_text())
            self.assertIn("compileSdk: 36", config.read_text())
            self.assertIn(f"gradle-{GRADLE_VERSION}-bin.zip", wrapper.read_text())
            self.assertIn(f"distributionSha256Sum={GRADLE_SHA256}", wrapper.read_text())
            wrapper_snapshot = wrapper.read_bytes()
            prepare(template)
            prepare(template, check=True)
            self.assertEqual(snapshot, config.read_bytes())
            self.assertEqual(wrapper_snapshot, wrapper.read_bytes())
            self.assertIn(f"version '{AGP_VERSION}'", (ROOT / "tools/android_plugins/build.gradle").read_text())

            wrapper.write_text(wrapper.read_text().replace(GRADLE_SHA256, "0" * 64), encoding="utf-8")
            with self.assertRaises(ValueError):
                prepare(template, check=True)
            prepare(template)
            self.assertEqual(wrapper_snapshot, wrapper.read_bytes())

            wrapper.write_text("distributionUrl=https://example.com/custom.zip\n", encoding="utf-8")
            config.write_text(config.read_text().replace(AGP_VERSION, "8.6.1"), encoding="utf-8")
            config_snapshot = config.read_bytes()
            with self.assertRaisesRegex(ValueError, "Gradle distribution URL"):
                prepare(template)
            self.assertEqual(config_snapshot, config.read_bytes())

    @unittest.skipUnless(os.environ.get("HANGMAN_TEST_GODOT"), "HANGMAN_TEST_GODOT is not set")
    def test_export_disables_early_sdk_initialization_in_both_variants(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "project.godot").write_text('config_version=5\n[application]\nconfig/name="IsolatedYandexExportTests"\n[editor_plugins]\nenabled=PackedStringArray("res://plugin.cfg")\n', encoding="utf-8")
            shutil.copy2(ROOT / "addons/GodotAndroidYandexAds/export_plugin.gd", root / "export_plugin.gd")
            shutil.copy2(ROOT / "addons/GodotAndroidYandexAds/store_config.gd", root / "store_config.gd")
            (root / "plugin.cfg").write_text('[plugin]\nname="YandexExportTest"\ndescription=""\nauthor="Test"\nversion="1.0"\nscript="verify.gd"\n', encoding="utf-8")
            (root / "verify.gd").write_text(
                '@tool\nextends EditorPlugin\n'
                'func _enter_tree() -> void:\n'
                '\tvar exporter = preload("res://export_plugin.gd").AndroidExportPlugin.new()\n'
                '\tfor debug: bool in [false, true]:\n'
                '\t\tvar root_manifest: String = exporter._get_android_manifest_element_contents(null, debug)\n'
                '\t\tif !root_manifest.contains(\'android:name="com.android.vending.BILLING" tools:node="remove"\'):\n'
                '\t\t\tpush_error("Unused Billing permission is not removed")\n\t\t\treturn\n'
                '\t\tvar manifest: String = exporter._get_android_manifest_application_element_contents(null, debug)\n'
                '\t\tif !manifest.contains("com.yandex.mobile.ads.AUTOMATIC_SDK_INITIALIZATION") or !manifest.contains(\'android:value="false"\') or manifest.contains("ca-app-pub-"):\n'
                '\t\t\tpush_error("Unsafe Yandex export manifest")\n\t\t\treturn\n'
                '\t\tif !manifest.contains(\'android:name="com.applovin.sdk.AppLovinInitProvider" tools:node="remove"\'):\n'
                '\t\t\tpush_error("Early AppLovin provider is not removed")\n\t\t\treturn\n'
                '\t\tfor provider: String in ["io.bidmachine.BidMachineInitProvider", "com.startapp.sdk.adsbase.StartAppInitProvider", "com.yandex.mobile.ads.core.initializer.YandexAdsInitializeProvider"]:\n'
                '\t\t\tif !manifest.contains(\'android:name="%s" tools:node="remove"\' % provider):\n'
                '\t\t\t\tpush_error("Early mediation provider is not removed: " + provider)\n\t\t\t\treturn\n'
                '\t\tif !manifest.contains(\'android:name="com.my.target.autoInitMode" android:value="0"\'):\n'
                '\t\t\tpush_error("MyTarget auto init must be disabled with integer zero")\n\t\t\treturn\n'
                '\tif !exporter.google_application_metadata({"google_ads_enabled": false, "google_application_id": "unused"}).is_empty():\n'
                '\t\tpush_error("RuStore must not inject a Google App ID")\n\t\treturn\n'
                '\tif !exporter.google_application_metadata({"google_ads_enabled": true, "google_application_id": "ca-app-pub-1234567890123456~1234567890"}).contains("com.google.android.gms.ads.APPLICATION_ID"):\n'
                '\t\tpush_error("Configured Google metadata is missing")\n\t\treturn\n'
                '\tprint("Yandex export manifest: PASS")\n', encoding="utf-8")
            log = root / "engine.log"
            result = subprocess.run([os.environ["HANGMAN_TEST_GODOT"], "--headless", "--editor", "--import", "--path", str(root),
                                     "--log-file", str(log)],
                                    capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60)
            output = result.stdout + result.stderr + (log.read_text(encoding="utf-8") if log.exists() else "")
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("Yandex export manifest: PASS", output)
            self.assertNotIn("SCRIPT ERROR", output)
            self.assertNotIn("ERROR:", output)

    def test_unknown_template_is_not_overwritten(self):
        with tempfile.TemporaryDirectory() as directory:
            template = Path(directory)
            config = template / "config.gradle"
            original = b"// Unknown template\n"
            config.write_bytes(original)
            with self.assertRaises(ValueError):
                prepare(template)
            self.assertEqual(original, config.read_bytes())


if __name__ == "__main__":
    unittest.main()
