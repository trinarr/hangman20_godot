#!/usr/bin/env python3
"""Run content/mechanics regressions with isolated Windows/Linux saves and strict logs."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
from godot_test_modes import MATRICES, add_modes, plan
from godot_test_runner import configure_console, has_engine_errors, isolated_environment, run_godot

ROOT = Path(__file__).resolve().parents[1]
# A None pattern selects the structured JSON report named after the suite.
SUITES = {
    "firebase_analytics": (True, None),
    "resource_loading": (True, r"RESOURCE_LOADING checks=[1-9]\d* failures=0"),
    "resource_loading_shutdown": (True, r"RESOURCE_LOADING checks=[1-9]\d* failures=0"),
    "network_retries": (True, r"NETWORK_RETRIES checks=[1-9]\d* failures=0"),
    "api_efficiency": (True, r"API_EFFICIENCY checks=[1-9]\d* failures=0"),
    "profile_bootstrap": (True, r"PROFILE_BOOTSTRAP checks=[1-9]\d* failures=0"),
    "profile_statistics": (True, r"PROFILE_STATISTICS checks=[1-9]\d* failures=0"),
    "home_tournament": (True, r"HOME_TOURNAMENT checks=[1-9]\d* failures=0"),
    "home_resource_counters": (True, r"HOME_RESOURCE_COUNTERS checks=[1-9]\d* failures=0"),
    "home_font_warmup": (True, None),
    "first_word_startup": (True, None),
    "startup_loading": (True, None),
    "tournament": (True, r"TOURNAMENT checks=[1-9]\d* failures=0"),
    "startup_last_chance": (True, r"STARTUP_LAST_CHANCE checks=[1-9]\d* failures=0"),
    "tournament_finish_popup": (True, r"TOURNAMENT_FINISH_POPUP checks=[1-9]\d* failures=0"),
    "tournament_start_popup": (True, r"TOURNAMENT_START_POPUP checks=[1-9]\d* failures=0"),
    "level_reward_navigation": (True, r"LEVEL_REWARD_NAVIGATION checks=[1-9]\d* failures=0"),
    "tournament_ui": (True, r"TOURNAMENT_UI checks=[1-9]\d* failures=0"),
    "leaderboard_local_fillers": (True, r"LEADERBOARD_LOCAL_FILLERS checks=[1-9]\d* failures=0"),
    "profile_ui": (True, r"PROFILE_UI checks=[1-9]\d* failures=0"),
    "leaderboard_ui": (True, r"LEADERBOARD_UI checks=[1-9]\d* failures=0"),
    "leaderboard": (True, r"LEADERBOARD checks=[1-9]\d* failures=0"),
    "quiz_sessions": (True, r"QUIZ_SESSIONS checks=[1-9]\d* failures=0"),
    "quiz_statistics": (True, r"QUIZ_STATISTICS checks=[1-9]\d* failures=0"),
    "word_hint_revision": (False, r'WORD_HINT_REVISION checks=[1-9]\d* failures=0'),
    "easy_quiz_expansion": (False, r'EASY_QUIZ_EXPANSION checks=[1-9]\d* failures=0'),
    "supported_game_modes": (False, None),
    "portrait_stage_reward": (True, None),
    "campaign_progression": (True, None),
    "stage_screen_cover_render": (True, None),
    "home_paper_transition_render": (True, r"HOME_PAPER_TRANSITION_RENDER failures=0"),
    "tabbed_page_transition_render": (True, None),
    "gameplay_layout": (True, None),
    "portrait_popup_component": (True, None),
    "letter_feedback_sequence": (True, None),
    "portrait_visual_components": (True, None),
    "word_content_migration": (False, None),
    "word_rebalance": (False, None),
    "bonus_quiz": (True, r"BONUS_QUIZ checks=[1-9]\d* failures=0"),
    "quiz_expansion": (True, r'Quiz expansion checks: [1-9]\d*; failures: 0'),
    "quiz_explanations": (True, r'Quiz explanations: [1-9]\d* checks, 0 failures'),
    "quiz_selection_pool": (False, r'QUIZ_SELECTION_POOL checks=[1-9]\d* failures=0'),
}


CASES = {
    "gameplay_layout": ("keyboard", "quiz", "refills"),
    "campaign_progression": ("tutorial", "cat", "levels", "rewards"),
    "startup_loading": ("normal", "errors", "leaks", "direct"),
}


def has_successful_summary(name, pattern, output):
    if pattern is not None:
        return re.search(rf"^{pattern}$", output, re.MULTILINE) is not None
    reports = re.findall(rf"^{re.escape(name.upper())} (.+)$", output, re.MULTILINE)
    if not reports:
        return False
    try:
        report = json.loads(reports[-1])
    except json.JSONDecodeError:
        return False
    return (isinstance(report, dict)
            and type(report.get("checks")) is int and report["checks"] > 0
            and report.get("failures") == [])


def main():
    configure_console()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--suite", choices=["all", *SUITES], default="all")
    parser.add_argument("--gpu", action="store_true", help="Use the project renderer with a background window (automatic for startup_loading, first_word_startup, gameplay_layout, campaign_progression and transition render suites)")
    parser.add_argument("--case", help="Run one scenario. " + " | ".join(f"{k}: {', '.join(v)}" for k, v in CASES.items()))
    add_modes(parser)
    args = parser.parse_args()
    if args.case is not None and args.case not in CASES.get(args.suite, ()):
        parser.error("Invalid case for the selected suite")
    selected = list(SUITES) if args.suite == "all" else [args.suite]
    runs = plan(parser, args, selected)
    executable = shutil.which(args.godot)
    if executable is None:
        parser.error("Godot executable not found")
    failed = []
    for name, settings in runs:
        auto_gpu = name in ("startup_loading", "first_word_startup", "gameplay_layout", "campaign_progression",
                            "stage_screen_cover_render", "tabbed_page_transition_render", "home_paper_transition_render")
        visual = name in MATRICES or name in ("level_reward_navigation", "startup_last_chance")
        use_gpu = args.gpu or auto_gpu or (visual and bool(args.mode or args.lang or args.size))
        if "HANGMAN_PROFILE_PREVIEW_SIZE" in settings:
            print(name, settings["HANGMAN_PROFILE_PREVIEW_LANGUAGE"], settings["HANGMAN_PROFILE_PREVIEW_SIZE"], flush=True)
        scene, summary = SUITES[name]
        path = f"res://tools/tests/{name}.{'tscn' if scene else 'gd'}"
        arguments = [path] if scene else ["--script", path]
        with isolated_environment(executable, ROOT) as env:
            env.update(settings)
            if use_gpu:
                env["HANGMAN_TEST_HIDE_WINDOW"] = "1"
            try:
                # Full GPU matrices can take longer than a single 150-second run.
                full_matrix = name in MATRICES and not settings["HANGMAN_TEST_SIZE"] and "HANGMAN_PROFILE_PREVIEW_SIZE" not in settings
                result = run_godot(executable, ROOT, arguments, env, headless=not use_gpu,
                                   timeout=360 if full_matrix else 150)
            except subprocess.TimeoutExpired as error:
                print(f"FAIL {name}: timeout", flush=True)
                if error.stdout:
                    print(error.stdout.decode(errors="replace") if isinstance(error.stdout, bytes) else error.stdout)
                failed.append(name)
                continue
        print(result.stdout, end="", flush=True)
        ok = (result.returncode == 0 and has_successful_summary(name, summary, result.stdout)
              and not has_engine_errors(result.stdout))
        if name in ("resource_loading", "resource_loading_shutdown") or args.case in ("leaks", "direct"):
            ok = ok and "ObjectDB instances" not in result.stdout
        print(f"{'PASS' if ok else 'FAIL'} {name}", flush=True)
        if not ok:
            failed.append(name)
    print(f"CONTENT_TESTS suites={len(runs)} failures={len(failed)} failed={failed}", flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
