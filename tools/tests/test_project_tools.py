"""Regressions for resource validation and fail-closed desktop test isolation."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from godot_test_modes import add_modes, plan
from godot_test_runner import has_engine_errors, isolated_environment, run_godot
import run_content_tests
import run_reward_tests
import run_ad_consent_tests
from verify_optimization import missing_resources


class ResourceChecks(unittest.TestCase):
    def test_literal_and_template_resources(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "fonts").mkdir()
            (root / "fonts/UI_680_25.ttf").touch()
            source = ('load("res://fonts/UI_680_25.ttf")\n'
                      'var path = "res://fonts/UI_%d_%d.ttf" % [680, 25]\n'
                      'load("res://fonts/missing.ttf")\n'
                      'var absent = "res://fonts/Absent_%d.ttf" % [1]')
            self.assertEqual(missing_resources(root, source), [
                "res://fonts/missing.ttf", "res://fonts/Absent_%d.ttf"])


class SaveIntegrityCounterChecks(unittest.TestCase):
    def run_validator(self, path=None, source=None):
        from contextlib import redirect_stdout
        import io
        import verify_save_integrity as validator
        original_read = validator.read

        def read(candidate):
            return source if candidate == path else original_read(candidate)

        with patch.object(validator, "read", side_effect=read), redirect_stdout(io.StringIO()):
            validator.main()

    def test_extracted_counters_pass(self):
        self.run_validator()

    def test_missing_home_resource_is_rejected(self):
        import verify_save_integrity as validator
        path = "scripts/ui/portrait_resource_counters.gd"
        source = validator.read(path)
        body = validator.function_body(source, "_stage_home_resource_counter_content")
        for name in ("_stage_centered_coin_only_counter", "_stage_heart_counter", "_stage_star_counter"):
            with self.subTest(counter=name), self.assertRaisesRegex(SystemExit, "Home does not expose"):
                self.run_validator(path, source.replace(body, body.replace(name + "(", "_missing_counter(")))

    def test_broken_adapter_or_callback_is_rejected(self):
        import verify_save_integrity as validator
        path = "scripts/main_portrait.gd"
        source = validator.read(path)
        for old, new, error in (
            ("_resource_counters()._stage_home_resource_counters(", "_missing_counter(", "no longer delegates"),
            ('&"_stage_home_resource_counter_content": Callable(self, "_stage_home_resource_counter_content")',
             '&"_stage_home_resource_counter_content": Callable()', "Home does not expose"),
        ):
            with self.subTest(wiring=old), self.assertRaisesRegex(SystemExit, error):
                self.run_validator(path, source.replace(old, new))

    def test_component_counter_outline_is_rejected(self):
        import verify_save_integrity as validator
        path = "scripts/ui/portrait_resource_counters.gd"
        source = validator.read(path)
        with self.assertRaisesRegex(SystemExit, "panel outline"):
            self.run_validator(path, source.replace("Color.TRANSPARENT,\n\t\t0.0", "Color.WHITE,\n\t\t1.0", 1))


class ModeChecks(unittest.TestCase):
    def runs(self, suite, *flags):
        parser = argparse.ArgumentParser()
        parser.add_argument("--case")
        add_modes(parser)
        args = parser.parse_args(flags)
        args.suite = suite
        return plan(parser, args, [suite])

    def test_quick_defaults_and_overrides(self):
        for flags, expected in [((), ("ru", "960x1600")),
                                (("--lang", "en", "--size", "690x1536"), ("en", "690x1536"))]:
            [(name, env)] = self.runs("gameplay_layout", "--quick", "--case", "quiz", *flags)
            self.assertEqual((name, env["HANGMAN_TEST_CASE"]), ("gameplay_layout", "quiz"))
            self.assertEqual((env["HANGMAN_TEST_LANG"], env["HANGMAN_TEST_SIZE"]), expected)

    def test_single_view_matrix_is_explicit(self):
        self.assertEqual(len(self.runs("profile_ui")), 1)
        runs = self.runs("profile_ui", "--mode", "standard")
        self.assertEqual(len(runs), 4)
        self.assertEqual({(env["HANGMAN_PROFILE_PREVIEW_LANGUAGE"], env["HANGMAN_PROFILE_PREVIEW_SIZE"])
                          for _, env in runs}, {(lang, size) for lang in ("ru", "en")
                                                for size in ("960x1600", "690x1536")})

    def test_critical_suites_keep_full_cases(self):
        for suite in ("rewards", "save_recovery", "api_efficiency", "network_retries"):
            [(name, env)] = self.runs(suite, "--quick")
            self.assertEqual(name, suite)
            self.assertFalse(any(env[key] for key in ("HANGMAN_TEST_CASE", "HANGMAN_TEST_LANG", "HANGMAN_TEST_SIZE")))
        runs = self.runs("rewards", "--mode", "acceptance")
        self.assertEqual([name for name, _ in runs], ["rewards", "save_recovery", "release_reward_regression"])

    def test_invalid_filters_fail_before_launch(self):
        with patch("sys.stderr"):
            for suite, flags in [("save_recovery", ["--lang", "ru"]),
                                 ("profile_ui", ["--size", "1x2"]),
                                 ("all", ["--quick"]),
                                 ("gameplay_layout", ["--mode", "acceptance", "--case", "quiz"]),
                                 ("profile_ui", ["--mode", "acceptance", "--lang", "en"])]:
                with self.subTest(flags=flags), self.assertRaises(SystemExit):
                    self.runs(suite, *flags)


class RunnerChecks(unittest.TestCase):
    def test_region_runner_requires_isolation_complete_resources_and_report(self):
        from contextlib import contextmanager, redirect_stdout
        import io
        import runpy
        runner = Path(__file__).resolve().parents[1] / 'run_region_consent_tests.py'
        for output, expected in [('', 1), ('Region consent tests: PASS\nSCRIPT ERROR: broken', 1), ('Region consent tests: PASS', 0)]:
            order = []
            @contextmanager
            def isolate(_godot, project):
                order.append('probe')
                config = (project / 'project.godot').read_text(encoding='utf-8')
                self.assertIn('ipinfo_lite_token=""', config)
                yield {'isolated': 'yes'}
            def engine(_godot, _project, _args, env, **_kwargs):
                order.append('engine')
                self.assertEqual(env['isolated'], 'yes')
                return subprocess.CompletedProcess([], 0, output)
            with self.subTest(output=output), patch.object(sys, 'argv', ['runner']), \
                    patch('shutil.which', return_value='godot'), \
                    patch('pathlib.Path.symlink_to') as links, \
                    patch('godot_test_runner.isolated_environment', side_effect=isolate), \
                    patch('godot_test_runner.run_godot', side_effect=engine), redirect_stdout(io.StringIO()):
                with self.assertRaises(SystemExit) as caught:
                    runpy.run_path(str(runner), run_name='__main__')
                self.assertEqual(caught.exception.code, expected)
                self.assertEqual(order, ['probe', 'engine'])
                linked = {call.args[0].name for call in links.call_args_list}
                self.assertTrue({'symbols', 'scenes', 'fonts', 'scripts'} <= linked)

    def test_ad_consent_runner_requires_report_and_clean_log(self):
        from contextlib import redirect_stdout
        import io
        for output, code, expected in [
            ("", 0, 1), ("Ad consent tests: PASS\nSCRIPT ERROR: broken", 0, 1),
            ("Ad consent tests: FAIL (1)", 0, 1), ("Ad consent tests: PASS", 1, 1),
            ("Ad consent tests: PASS", 0, 0),
        ]:
            with self.subTest(output=output, code=code), \
                    patch.object(sys, "argv", ["runner"]), \
                    patch.object(run_ad_consent_tests.shutil, "which", return_value="godot"), \
                    patch.object(run_ad_consent_tests, "run_godot", return_value=subprocess.CompletedProcess([], code, output)), \
                    redirect_stdout(io.StringIO()):
                self.assertEqual(run_ad_consent_tests.main(), expected)

    def test_gpu_mode_keeps_real_renderer_and_engine_error_log(self):
        def fake_engine(command, **kwargs):
            self.assertNotIn("--headless", command)
            self.assertIn("--minimized", command)
            Path(command[command.index("--log-file") + 1]).write_text(
                "ERROR: GPU failure", encoding="utf-8")
            return subprocess.CompletedProcess(command, 0, "")
        with patch("godot_test_runner.subprocess.run", side_effect=fake_engine):
            result = run_godot("godot", ".", [], {}, headless=False)
        self.assertTrue(has_engine_errors(result.stdout))

    def test_gui_log_is_read_when_stdout_is_empty(self):
        def fake_engine(command, **kwargs):
            Path(command[command.index("--log-file") + 1]).write_text(
                "CHECK Δ кириллица\nSCRIPT ERROR: failed", encoding="utf-8")
            return subprocess.CompletedProcess(command, 0, "")
        with patch("godot_test_runner.subprocess.run", side_effect=fake_engine):
            result = run_godot("godot", ".", [], {})
        self.assertIn("Δ кириллица", result.stdout)
        self.assertTrue(has_engine_errors(result.stdout))

    def test_timeout_retains_engine_log(self):
        def fake_engine(command, **kwargs):
            Path(command[command.index("--log-file") + 1]).write_text("last frame Δ", encoding="utf-8")
            raise subprocess.TimeoutExpired(command, 1)
        with patch("godot_test_runner.subprocess.run", side_effect=fake_engine):
            with self.assertRaises(subprocess.TimeoutExpired) as caught:
                run_godot("godot", ".", [], {}, timeout=1)
        self.assertEqual(caught.exception.stdout, "last frame Δ")

    def test_colored_engine_errors_are_not_hidden(self):
        self.assertTrue(has_engine_errors("\x1b[31mSCRIPT ERROR: failure\x1b[0m"))
        self.assertTrue(has_engine_errors("PASS\nERROR: failure"))
        self.assertFalse(has_engine_errors("WARNING: leaked instance"))

    def test_unsafe_probe_aborts_before_yielding(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "project.godot").write_text(
                'config_version=5\n[application]\nconfig/name="Probe"\n', encoding="utf-8")
            result = subprocess.CompletedProcess([], 0, "ISOLATED_USER_DIR " + json.dumps(str(root)))
            with patch("godot_test_runner.run_godot", return_value=result):
                with self.assertRaisesRegex(RuntimeError, "Unsafe user://"):
                    with isolated_environment("godot", root):
                        self.fail("Unsafe isolation must never start a suite")

    def test_content_runner_rejects_empty_log_and_engine_errors(self):
        from contextlib import nullcontext
        for output in ("", "GAMEPLAY_LAYOUT {\"checks\":1,\"failures\":[]}\nERROR: broken"):
            with self.subTest(output=output), patch.object(sys, "argv", ["runner", "--suite", "gameplay_layout"]), \
                    patch.object(run_content_tests.shutil, "which", return_value="godot"), \
                    patch.object(run_content_tests, "isolated_environment", return_value=nullcontext({})), \
                    patch.object(run_content_tests, "run_godot", return_value=subprocess.CompletedProcess([], 0, output)):
                self.assertEqual(run_content_tests.main(), 1)

    def test_content_runner_gpu_mode_preserves_isolation_and_rejects_shader_errors(self):
        from contextlib import nullcontext, redirect_stdout
        import io
        summary = "LEADERBOARD_UI checks=1 failures=0\n"
        shader_error = 'ERROR: Condition "!actions.custom_samplers.has(function->arguments[j].tex_builtin)" is true. Continuing.\n'
        for gpu in (False, True):
            for error in ("", shader_error):
                env = {"HANGMAN_SUPABASE_NETWORK_DISABLED": "1", "isolated": "yes"}
                arguments = ["runner", "--suite", "leaderboard_ui"] + (["--gpu"] if gpu else [])
                with self.subTest(gpu=gpu, error=bool(error)), \
                        patch.object(sys, "argv", arguments), \
                        patch.object(run_content_tests.shutil, "which", return_value="godot"), \
                        patch.object(run_content_tests, "isolated_environment", return_value=nullcontext(env)), \
                        patch.object(run_content_tests, "run_godot", return_value=subprocess.CompletedProcess([], 0, summary + error)) as engine, \
                        redirect_stdout(io.StringIO()):
                    self.assertEqual(run_content_tests.main(), 1 if error else 0)
                self.assertIs(engine.call_args.args[3], env)
                self.assertEqual(engine.call_args.kwargs["headless"], not gpu)
                self.assertEqual(env.get("HANGMAN_TEST_HIDE_WINDOW"), "1" if gpu else None)

    def test_content_runner_requires_nonempty_valid_json_report(self):
        from contextlib import nullcontext, redirect_stdout
        import io
        reports = [
            ('{"checks": 0, "failures": []}', 1),
            ('{"checks": -1, "failures": []}', 1),
            ('{"checks": true, "failures": []}', 1),
            ('{"checks": "1", "failures": []}', 1),
            ('{"checks": 1.0, "failures": []}', 1),
            ('{"failures": []}', 1),
            ('{"checks": 1}', 1),
            ('{"checks": 1, "failures": ["broken"]}', 1),
            ('{"checks":1,"failures":[] invalid}', 1),
            ('[]', 1),
            ('{"checks": 1, "failures": []}', 0),
            ('{"checks": 2, "failures": [], "extra": true}', 0),
        ]
        for report, expected in reports:
            output = "PORTRAIT_STAGE_REWARD " + report + "\n"
            with self.subTest(report=report), patch.object(sys, "argv", ["runner", "--suite", "portrait_stage_reward"]), \
                    patch.object(run_content_tests.shutil, "which", return_value="godot"), \
                    patch.object(run_content_tests, "isolated_environment", return_value=nullcontext({})), \
                    patch.object(run_content_tests, "run_godot", return_value=subprocess.CompletedProcess([], 0, output)), \
                    redirect_stdout(io.StringIO()):
                self.assertEqual(run_content_tests.main(), expected)

    def test_content_runner_uses_last_json_report(self):
        pattern = run_content_tests.SUITES["portrait_stage_reward"][1]
        passed = 'PORTRAIT_STAGE_REWARD {"checks":1,"failures":[]}\n'
        for last in ('{"checks":0,"failures":[]}', '{"checks":1,"failures":["broken"]}', '{invalid}'):
            with self.subTest(last=last):
                self.assertFalse(run_content_tests.has_successful_summary(
                    "portrait_stage_reward", pattern, passed + "PORTRAIT_STAGE_REWARD " + last + "\n"))

    def test_resource_loading_runner_rejects_objectdb_leaks(self):
        from contextlib import nullcontext
        summary = "RESOURCE_LOADING checks=1 failures=0\n"
        for suite in ("resource_loading", "resource_loading_shutdown"):
            for warning, expected in (("", 0), ("WARNING: 2 ObjectDB instances were leaked at exit", 1)):
                with self.subTest(suite=suite, warning=warning), \
                        patch.object(sys, "argv", ["runner", "--suite", suite]), \
                        patch.object(run_content_tests.shutil, "which", return_value="godot"), \
                        patch.object(run_content_tests, "isolated_environment", return_value=nullcontext({})), \
                        patch.object(run_content_tests, "run_godot", return_value=subprocess.CompletedProcess([], 0, summary + warning)):
                    self.assertEqual(run_content_tests.main(), expected)

    def test_runtime_optimizations_automatically_uses_gpu_and_checks_errors(self):
        from contextlib import nullcontext, redirect_stdout
        import io
        for flags in ([], ["--gpu"]):
            for error in ("", "ERROR: shader compilation failed\n"):
                env = {"HANGMAN_SUPABASE_NETWORK_DISABLED": "1", "isolated": "yes"}
                output = 'RUNTIME_OPTIMIZATIONS {"checks":49,"failures":[]}\n' + error
                with self.subTest(flags=flags, error=bool(error)), \
                        patch.object(sys, "argv", ["runner", "--suite", "runtime_optimizations", *flags]), \
                        patch.object(run_reward_tests.shutil, "which", return_value="godot"), \
                        patch.object(run_reward_tests, "isolated_environment", return_value=nullcontext(env)), \
                        patch.object(run_reward_tests, "run_godot", return_value=subprocess.CompletedProcess([], 0, output)) as engine, \
                        redirect_stdout(io.StringIO()):
                    self.assertEqual(run_reward_tests.main(), 1 if error else 0)
                self.assertIs(engine.call_args.args[3], env)
                self.assertFalse(engine.call_args.kwargs["headless"])
                self.assertEqual(env["HANGMAN_TEST_HIDE_WINDOW"], "1")
                self.assertEqual(env["HANGMAN_SUPABASE_NETWORK_DISABLED"], "1")

    def test_reward_runner_rejects_empty_log_and_engine_errors(self):
        from contextlib import nullcontext
        for output in ("", "REWARDS {\"checks\":1,\"failures\":[]}\nSCRIPT ERROR: broken"):
            with self.subTest(output=output), patch.object(sys, "argv", ["runner"]), \
                    patch.object(run_reward_tests.shutil, "which", return_value="godot"), \
                    patch.object(run_reward_tests, "isolated_environment", return_value=nullcontext({})), \
                    patch.object(run_reward_tests, "run_godot", return_value=subprocess.CompletedProcess([], 0, output)):
                self.assertEqual(run_reward_tests.main(), 1)


@unittest.skipUnless(os.environ.get("HANGMAN_TEST_GODOT"), "Set HANGMAN_TEST_GODOT for real engine isolation checks")
class EngineIsolationChecks(unittest.TestCase):
    def test_restart_persistence_fresh_profile_and_parent_environment(self):
        executable = os.environ["HANGMAN_TEST_GODOT"]
        original = os.environ.copy()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            splash = Path(__file__).resolve().parents[2] / "assets/app_icon/trinarr_games_splash.png"
            shutil.copyfile(splash, root / "splash.png")
            (root / "project.godot").write_text(
                'config_version=5\n[application]\nconfig/name="Hangman isolation regression"\n'
                'boot_splash/image="res://splash.png"\n', encoding="utf-8")
            # Use the same scene/script in independent Godot processes. A second
            # profile must not see the first one's saved marker.
            (root / "check.gd").write_text(
                'extends SceneTree\n'
                'func _initialize():\n'
                '\tvar expected := OS.get_cmdline_user_args()[0]\n'
                '\tvar exists := FileAccess.file_exists("user://restart-marker")\n'
                '\tif exists != (expected == "existing"):\n'
                '\t\tpush_error("Unexpected marker in test profile")\n'
                '\t\tquit(1)\n'
                '\t\treturn\n'
                '\tvar file := FileAccess.open("user://restart-marker", FileAccess.WRITE)\n'
                '\tfile.store_string("test only")\n'
                '\tfile.close()\n'
                '\tprint("ISOLATION_CHECK PASS")\n'
                '\tquit()\n', encoding="utf-8")
            for expected_sequence in (("fresh", "existing"), ("fresh",)):
                with isolated_environment(executable, root) as env:
                    for expected in expected_sequence:
                        result = run_godot(executable, root, ["--script", "res://check.gd", "--", expected], env)
                        self.assertEqual(result.returncode, 0, result.stdout)
                        self.assertFalse(has_engine_errors(result.stdout), result.stdout)
                        self.assertIn("ISOLATION_CHECK PASS", result.stdout)
        self.assertEqual(dict(os.environ), original)


if __name__ == "__main__":
    unittest.main()
