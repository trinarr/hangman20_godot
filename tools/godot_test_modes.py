"""Plan isolated Godot runs. Only UI matrices may be narrowed."""
from itertools import product

BASE = ("960x1600", "690x1536")
WIDE = (*BASE, "1080x1920")
# Most scenes iterate a matrix internally. These two use one viewport per process.
SINGLE_VIEW = {"profile_ui", "tabbed_page_transition_render"}
MATRICES = {
    **dict.fromkeys(("campaign_progression", "first_word_startup", "portrait_stage_reward",
                     "portrait_popup_component", "runtime_optimizations", "tournament_start_popup",
                     *SINGLE_VIEW), BASE),
    **dict.fromkeys(("gameplay_layout", "leaderboard_ui", "startup_loading",
                     "stage_screen_cover_render", "tournament_ui", "tournament_finish_popup"), WIDE),
}
# One hop only. Each suite still gets its own verified user directory.
INTEGRATIONS = {
    "gameplay_layout": ("portrait_popup_component",),
    "campaign_progression": ("level_reward_navigation", "quiz_sessions"),
    "portrait_stage_reward": ("level_reward_navigation", "stage_screen_cover_render"),
    "startup_loading": ("first_word_startup",),
    "first_word_startup": ("startup_last_chance",),
    "profile_ui": ("profile_bootstrap", "tabbed_page_transition_render"),
    "leaderboard_ui": ("leaderboard", "leaderboard_local_fillers"),
    "tournament_ui": ("tournament",),
    "api_efficiency": ("leaderboard", "quiz_statistics"),
    "quiz_statistics": ("api_efficiency",),
    "rewards": ("save_recovery", "release_reward_regression"),
    "runtime_optimizations": ("save_recovery", "release_reward_regression"),
    "save_recovery": ("resume_flow", "release_reward_regression"),
}


def add_modes(parser):
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--mode", choices=("quick", "standard", "acceptance"),
                       help="UI coverage: one combination, base matrix, or full suite with integrations")
    group.add_argument("--quick", dest="mode", action="store_const", const="quick",
                       help="Shortcut for --mode quick (defaults to ru 960x1600)")
    parser.add_argument("--lang", choices=("ru", "en"), help="Filter a UI matrix by language")
    parser.add_argument("--size", help="Filter by a supported UI size, e.g. 690x1536")


def plan(parser, args, suites):
    if args.mode == "acceptance" and (args.case or args.lang or args.size):
        parser.error("Acceptance requires full suites without --case, --lang or --size")
    if args.suite == "all" and (args.mode == "quick" or args.lang or args.size):
        parser.error("Select one --suite for a focused run")
    names = list(suites)
    if args.mode == "acceptance":
        names += [n for n in INTEGRATIONS.get(args.suite, ()) if n not in names]
    runs = []
    for name in names:
        case = args.case or ""
        matrix = MATRICES.get(name) if case not in ("saves", "leaks", "direct") else None
        if not matrix and (args.lang or args.size):
            parser.error(f"{name} {case} has no selectable UI matrix")
        if args.size and args.size not in matrix:
            parser.error(f"{name} supports: {', '.join(matrix)}")
        settings = {"HANGMAN_TEST_CASE": case, "HANGMAN_TEST_LANG": "", "HANGMAN_TEST_SIZE": "",
                    "HANGMAN_TEST_MODE": args.mode or ""}
        if not matrix or not (args.mode or args.lang or args.size):
            runs.append((name, settings))
            continue
        lang = args.lang or ("ru" if args.mode == "quick" else "")
        size = args.size or (BASE[0] if args.mode == "quick" else "")
        if name in SINGLE_VIEW:
            for language, dimensions in product([lang] if lang else ("ru", "en"), [size] if size else matrix):
                runs.append((name, dict(settings, HANGMAN_PROFILE_PREVIEW_LANGUAGE=language,
                                        HANGMAN_PROFILE_PREVIEW_SIZE=dimensions)))
        else:
            settings.update(HANGMAN_TEST_LANG=lang, HANGMAN_TEST_SIZE=size)
            if name == "leaderboard_ui":
                settings.update(HANGMAN_PROFILE_PREVIEW_LANGUAGE=lang or "ru",
                                HANGMAN_PROFILE_PREVIEW_SIZE=size or BASE[0])
            runs.append((name, settings))
    return runs
