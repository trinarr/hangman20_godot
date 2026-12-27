#!/usr/bin/env python3
"""Static regression checks for local saves, rewards, and level resume."""

from __future__ import annotations

import csv
import json
import re
from collections import Counter, defaultdict
from io import StringIO
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(message)


def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def function_body(source: str, name: str) -> str:
    match = re.search(rf"^(?:static )?func {re.escape(name)}\([^\n]*", source, re.M)
    require(match is not None, f"Missing function: {name}")
    next_function = re.search(r"^(?:static )?func ", source[match.end() :], re.M)
    end = match.end() + next_function.start() if next_function else len(source)
    body = source[match.start() : end]
    delegate = "_home_profile_" + name.lstrip("_")
    if not name.startswith("_home_profile") and re.search(rf"\b{re.escape(delegate)}\(", body):
        body += "\n" + function_body(source, delegate)
    return body


def normalized_word(value: str) -> str:
    return value.strip().upper().replace("-", "—").replace("Ё", "Е")


def verify_word_keys() -> None:
    for language in ("ru", "en"):
        payload = json.loads(
            (ROOT / f"data/words_{language}.json").read_text(encoding="utf-8-sig")
        )
        hints = json.loads(
            (ROOT / f"data/hints_{language}.json").read_text(encoding="utf-8-sig")
        )["hints"]
        global_words: dict[str, tuple[str, int]] = {}
        for theme_id, words in payload["words"].items():
            require(
                len(words) == len(payload["difficulty"][theme_id]) == len(hints[theme_id]),
                f"{language}/{theme_id}: words, difficulty, and hints are misaligned",
            )
            bases = [normalized_word(str(word)) for word in words]
            totals = Counter(bases)
            occurrences: defaultdict[str, int] = defaultdict(int)
            keys = []
            for base in bases:
                occurrences[base] += 1
                keys.append(
                    f"{base}::{occurrences[base]}" if totals[base] > 1 else base
                )
            require(all(keys), f"{language}/{theme_id}: empty stable word key")
            require(
                len(keys) == len(set(keys)),
                f"{language}/{theme_id}: duplicate stable word keys",
            )
            for index, base in enumerate(bases):
                require(
                    base not in global_words,
                    f"{language}: duplicate word {base!r} at "
                    f"{global_words.get(base)} and {(theme_id, index)}",
                )
                global_words[base] = (theme_id, index)


def main() -> None:
    game_state = read("scripts/core/game_state.gd")
    database = read("scripts/core/database.gd")
    session = read("scripts/core/game_session.gd")
    main_source = read("scripts/main.gd")
    portrait = read("scripts/main_portrait.gd")
    picker = function_body(read("scripts/ui/theme_selection_popup.gd"), "build")
    reward_prize = read("scripts/ui/portrait_reward_prize.gd")
    localization = read("localization/translations.csv")
    export = read("export_presets.cfg")
    project = read("project.godot")

    for token in (
        "SAVE_FORMAT_VERSION: int = 12",
        '"player_frame_id": player_frame_id',
        '_payload["save_version"] = 4',
        '_payload["save_version"] = 5',
        '_payload["save_version"] = 6',
        '_payload["save_version"] = 7',
        '_payload["save_version"] = 8',
        '_payload["save_version"] = 9',
        '_payload["save_version"] = 10',
        '_payload["save_version"] = 11',
        '_payload["save_version"] = 12',
        '"tournament_intro_completed": tournament_intro_completed',
        '_reset_legacy_campaign_attempts(_payload)',
        '_payload["starting_reward_pending"] = false',
        '"starting_reward_pending": starting_reward_pending',
        '"hint_refill_ad_views_remaining": hint_refill_ad_views_remaining',
        '"hint_refill_ad_cooldown_until": hint_refill_ad_cooldown_until',
        '"pending_profile_update": _pending_profile_update',
        '"player_name_free_change_used": player_name_free_change_used',
        'TOURNAMENT_MODEL.normalize(_payload.get("tournament", {}))',
        '"player_name_is_custom": player_name_is_custom',
        '"player_name_base": player_name_base',
        '"player_name_server_id": player_name_server_id',
        "func update_player_profile",
        "SAVE_MIGRATION_BASE_VERSION: int = 2",
        "func _migrate_save_payload",
        "func _apply_save_migration_step",
        "save_needs_rewrite",
        "SAVE_TMP_PATH",
        "SAVE_BACKUP_PATH",
        "file.flush()",
        "DirAccess.rename_absolute",
        "_normalize_settings",
        "_normalize_records",
        'signal stars_changed(balance: int)',
        '"stars": stars',
        'stars = clampi(int(parsed.get("stars", 0))',
        "LEGAL_DOCUMENTS_VERSION: int = 3",
        '"accepted_legal_documents_version": accepted_legal_documents_version',
        'int(parsed.get("accepted_legal_documents_version", 0))',
        "func has_accepted_legal_documents()",
        "func accept_legal_documents()",
    ):
        require(token in game_state, f"Launch-save invariant missing: {token}")

    for obsolete_migration_token in (
        "SAVE_V1_REMOVED_WORD_KEYS",
        "func _migrate_v1_",
    ):
        require(
            obsolete_migration_token not in game_state,
            f"Pre-launch migration code is still present: {obsolete_migration_token}",
        )

    migration_body = function_body(game_state, "_migrate_save_payload")
    load_body = function_body(game_state, "load_game")
    save_body = function_body(game_state, "_write_save_file")
    require(
        "while version < SAVE_FORMAT_VERSION" in migration_body
        and "_apply_save_migration_step" in migration_body
        and "next_version != version + 1" in migration_body,
        "Save migration pipeline must advance one explicit version at a time",
    )
    require(
        "_read_save_dictionary(SAVE_PATH)" in load_body
        and "for recovery_path: String in [SAVE_TMP_PATH, SAVE_BACKUP_PATH]:" in load_body
        and "_read_save_dictionary(recovery_path)" in load_body
        and "_migrate_save_payload(primary_payload)" in load_body
        and "_migrate_save_payload(recovered_payload)" in load_body
        and "primary_version > SAVE_FORMAT_VERSION" in load_body
        and "save_needs_rewrite" in load_body,
        "Primary/recovery saves are not routed through migration with future-version protection",
    )
    require(
        "_write_save_file(_save_payload())" in function_body(game_state, "save_game")
        and "existing_version >= SAVE_MIGRATION_BASE_VERSION" in save_body
        and "if existing_version > SAVE_FORMAT_VERSION:\n\t\treturn false" in save_body
        and "DirAccess.copy_absolute(save_absolute, backup_absolute)" in save_body
        and save_body.index("existing_version > SAVE_FORMAT_VERSION") < save_body.index("DirAccess.copy_absolute"),
        "First post-migration rewrite does not preserve the compatible primary as backup",
    )

    for token in (
        "HEART_REFILL_AD_MAX_VIEWS",
        "HEART_REFILL_AD_COOLDOWN_SECONDS",
        "EXTRA_ATTEMPT_AD_MAX_VIEWS",
        "EXTRA_ATTEMPT_AD_COOLDOWN_SECONDS",
        '"economy.heart_refill_ad.maximum_views"',
        '"economy.heart_refill_ad.cooldown_seconds"',
        '"economy.extra_attempt_ad.maximum_views"',
        '"economy.extra_attempt_ad.cooldown_seconds"',
    ):
        require(token in game_state, f"Independent rewarded-ad limit missing: {token}")
    heart_refill_state = function_body(game_state, "_refresh_heart_refill_ad_cooldown")
    extra_attempt_state = function_body(game_state, "_refresh_extra_attempt_ad_cooldown")
    require(
        "COIN_REFILL_AD_MAX_VIEWS" not in heart_refill_state
        and "COIN_REFILL_AD_COOLDOWN_SECONDS" not in heart_refill_state
        and "COIN_REFILL_AD_MAX_VIEWS" not in extra_attempt_state
        and "COIN_REFILL_AD_COOLDOWN_SECONDS" not in extra_attempt_state,
        "Heart/attempt rewarded quotas are still coupled to coin-refill settings",
    )

    require("word_progress_key_from_text" in database, "Stable word identity is missing")
    require('"%s::%d"' in database, "Duplicate words do not receive stable occurrence keys")
    require("get_theme_index_by_id" in database, "Stable theme identity is missing")
    require("func mark_single_player_word_shown" in game_state, "Campaign word presentation history is missing")
    require(
        not re.search(r'\["(?:played|guessed)"\]\[[^\]]+\]', "\n".join((game_state, session, main_source, portrait))),
        "Runtime still indexes played/guessed progress by array position",
    )

    result = function_body(game_state, "mark_single_level_word_played")
    require('var completed: bool = !retry_crossword' in result, "Failed crosswords must not complete the level")
    require("difficulty_win_increase" not in result and "difficulty_loss_decrease" not in result,
            "An attempt result must not adjust campaign difficulty")

    for token in (
        "active_single_player_session",
        "pending_single_player_reward",
        "claim_pending_single_player_reward",
        "SINGLE_PLAYER_LEVEL_HISTORY_LIMIT",
    ):
        require(token in game_state, f"Durable state invariant missing: {token}")
    require("func to_save_data()" in session, "Round serialization is missing")
    require("func restore_from_save_data(" in session, "Round restoration is missing")
    require(
        "GameSession.changed.connect(_persist_active_single_player_word_session)" in main_source,
        "Word round changes are not persisted",
    )
    require(
        "_persist_active_single_player_quiz_session()" in portrait,
        "Embedded quiz changes are not persisted",
    )

    resume_body = function_body(main_source, "_stage_single_player_menu_button")
    require("resume_available" in resume_body, "Single-player button does not switch to Resume")
    require('Database.tr_text(3, "Continue")' in resume_body, "Large Continue label is missing")
    require('tr("LEVEL_NUMBER")' in resume_body, "Small Level N label is missing")
    home_play = function_body(portrait, "_play_single_player_from_home")
    require(
        'Callable(self, "_play_single_player_from_home")' in function_body(portrait, "_show_menu_screen")
        and "GameState.has_resumable_single_player_level()" in home_play
        and 'Callable(self, "_resume_saved_single_player_level")' in home_play
        and 'Callable(self, "_open_next_single_player_level")' in home_play
        and "_open_single_player_from_home(action, resume)" in home_play,
        "Home Play does not route between a new level and Resume",
    )
    require(
        "func _stage_resume_level_button" not in portrait,
        "Resume must reuse the existing single-player button",
    )

    active_session_normalizer = function_body(
        game_state, "_normalize_active_single_player_session"
    )
    require(
        '"theme", "word", "quiz", "next"' in active_session_normalizer,
        "Theme selection is not a durable resumable session kind",
    )
    guided_theme_save = function_body(
        main_source, "_persist_guided_single_player_theme_selection"
    )
    require(
        '"kind": "theme"' in guided_theme_save
        and '"retry_after_loss": retry_after_loss' in guided_theme_save,
        "Guided theme selection is not persisted completely",
    )
    guided_auto_resume = function_body(
        main_source, "_should_auto_resume_guided_single_player"
    )
    guided_close = function_body(main_source, "_single_player_hides_close_controls")
    guided_theme_lock = function_body(main_source, "_single_player_theme_selection_is_locked")
    guided_result_route = function_body(main_source, "_single_player_returns_home_after_reward")
    require(
        "_single_player_hides_close_controls(GameState.get_resumable_single_player_level_index())"
        in guided_auto_resume
        and "level_index + 1 <= SINGLE_PLAYER_GUIDED_ONBOARDING_REQUIRED_START_LEVEL" in guided_close
        and "_single_player_hides_close_controls(level_index)" in guided_theme_lock
        and "level_index + 1 >= SINGLE_PLAYER_GUIDED_ONBOARDING_REQUIRED_START_LEVEL" in guided_result_route,
        "Guided resume and result routing do not cover the same level-three boundary",
    )
    guided_start = function_body(main_source, "_start_next_single_player_word")
    completed_stage_finish = function_body(portrait, "_finish_completed_single_player_stage_result")
    require(
        "complete_single_player_guided_onboarding" not in guided_start
        and "if _single_player_returns_home_after_reward(completed_level_index):" in completed_stage_finish
        and "GameState.complete_single_player_guided_onboarding(true)" in completed_stage_finish,
        "Guided onboarding must end when leaving the level-three result",
    )
    require(
        '"guided_onboarding_completed": guided_onboarding_completed' in game_state
        and 'parsed.get(\n\t\t"guided_onboarding_completed",\n\t\tads_unlocked' in game_state
        and "_clear_guided_theme_resume_state_for_language(word_language)"
        in function_body(game_state, "complete_single_player_guided_onboarding")
        and 'str(active_single_player_session.get("kind", "")) == "theme"'
        in function_body(game_state, "_clear_guided_theme_resume_state_for_language"),
        "Guided completion is not durable or cannot repair the old level-3 popup state",
    )
    guided_home_screen = function_body(portrait, "_show_menu_screen")
    first_word_startup = read("scripts/ui/first_word_startup.gd")
    guided_startup = function_body(portrait, "_check_startup_guided_resume")
    guided_home_checks = function_body(portrait, "_finish_home_startup_checks")
    require(
        ("_check_startup_guided_resume()" in guided_home_screen
         or ("_finish_home_startup_checks(tournament)" in guided_home_screen
             and "_check_startup_guided_resume(tournament)" in guided_home_checks
             and "startup.prepare_home(logo_reveal, content, _finish_home_startup_checks)" in guided_home_screen))
        and "_startup_guided_resume_checked" in guided_startup
        and "has_accepted_legal_documents()" in guided_startup
        and 'call_deferred("_resume_saved_single_player_level")' in guided_startup
        and "host._should_auto_resume_guided_single_player()" in first_word_startup
        and "_host._resume_saved_single_player_level()" in first_word_startup
        and "_host._startup_guided_resume_checked = true" in first_word_startup,
        "Startup does not restore guided onboarding exactly once",
    )
    portrait_resume = function_body(portrait, "_resume_saved_single_player_level")
    require(
        '"theme":' in portrait_resume
        and "_show_single_player_level_popup" in portrait_resume,
        "Saved theme selection cannot be restored",
    )
    theme_popup = function_body(portrait, "_show_single_player_level_popup")
    require(
        "_persist_guided_single_player_theme_selection" in theme_popup
        and "_picker.build(" in theme_popup
        and picker.count("!theme_selection_locked") >= 2,
        "Guided theme popup can still be dismissed or is not resumable",
    )
    require(
        "_single_player_theme_selection_is_locked" in function_body(
            main_source, "_unhandled_input"
        ),
        "System Back can still close the mandatory theme popup",
    )
    require(
        "_single_player_hides_close_controls" in function_body(
            portrait, "_show_quiz_game_screen"
        )
        and "_single_player_hides_close_controls" in function_body(
            portrait, "_refresh_game_screen"
        )
        and "if !hide_quiz_close:" in function_body(portrait, "_show_quiz_game_screen"),
        "Guided gameplay must hide the quiz and crossword close controls",
    )
    reward_screen = function_body(portrait, "_show_single_player_reward_chain_screen")
    back = function_body(portrait, "_portrait_handle_back_request")
    require(
        "PORTRAIT_PAGE_BACK_BUTTON_RECT" not in reward_screen
        and re.search(
            r'elif game_finished:\s+if _single_player_hides_close_controls\(single_player_active_level_index\)'
            r'.*?or bool\(last_result_data.get\("single_player_level_completed", false\)\):'
            r'\s+return\s+_result_back_action\(\)', back, re.S
        ),
        "Back must not bypass guided or completed rewards",
    )

    free_attempt_offer = function_body(
        main_source, "_single_player_extra_attempt_is_free"
    )
    require(
        "_single_player_hides_close_controls(single_player_active_level_index)"
        in free_attempt_offer,
        "Guided extra-attempt offers must be free",
    )
    advance_attempt_offer = function_body(
        main_source, "_advance_single_player_extra_attempt_offer"
    )
    require(
        "float(single_player_extra_attempt_offer_count)" in advance_attempt_offer
        and "/ float(SINGLE_PLAYER_EXTRA_ATTEMPT_COUNT_STEP_INTERVAL)"
        in advance_attempt_offer
        and "single_player_extra_attempt_offer_count += 1" in advance_attempt_offer,
        "Extra-attempt bundle size does not grow on every new stage-scoped offer",
    )
    prepare_attempt_offers = function_body(
        main_source, "_prepare_single_player_extra_attempt_offers"
    )
    require(
        "_reset_single_player_extra_attempt_offers()" in prepare_attempt_offers
        and "\n\tif " not in prepare_attempt_offers,
        "Extra-attempt price/count progression is not reset for every new stage",
    )
    require(
        "_prepare_single_player_extra_attempt_offers(level_index)"
        in function_body(main_source, "_start_single_player_word")
        and "_prepare_single_player_extra_attempt_offers(level_index)"
        in function_body(portrait, "_start_single_player_question"),
        "Attempt-offer level scope is not applied to every early-level stage",
    )
    attempt_purchase = function_body(
        main_source, "_purchase_single_player_extra_attempt"
    )
    require(
        "!free_offer and GameState.get_soft_currency() < purchase_cost"
        in attempt_purchase
        and '!free_offer and !GameState.spend_soft_currency(purchase_cost, false, "extra_attempt")'
        in attempt_purchase,
        "A guided extra-attempt offer can still spend coins",
    )
    attempt_popup = function_body(
        portrait, "_show_single_player_last_chance_popup"
    )
    popup_layout_source = read("scripts/ui/portrait_popup.gd")
    require(
        re.search(
            r"static func attempt_offer_layout\(style: Dictionary, show_ad: bool, extra_bottom_space: float\)"
            r"[^\n]*\n\s*var popup_bottom:\s*float\s*=\s*\(582\.0\s+if\s+show_ad\s+else\s+503\.0\)"
            r"\s*\+\s*extra_bottom_space",
            popup_layout_source,
        ) is not None
        and "POPUP_COMPONENT.attempt_offer_layout(_portrait_popup_style(), show_rewarded_ad, _portrait_popup_extra_bottom_space())" in attempt_popup
        and 'var popup_bottom: float = button_layout["popup_bottom"]' in attempt_popup
        and "var show_rewarded_ad: bool = !free_offer and _portrait_ads_enabled()" in attempt_popup
        and "if show_rewarded_ad:" in attempt_popup
        and 'tr("COMMON_FREE") if free_offer else ""' in attempt_popup
        and "LONG_BUTTON_COLOR_GREEN if free_offer else LONG_BUTTON_COLOR_ORANGE"
        in attempt_popup
        and 'purchase_button.set("attention_bounce_enabled", free_offer)'
        in attempt_popup
        and "advance_offer_cost and attempt_count > previous_attempt_count"
        in attempt_popup
        and '"_play_single_player_extra_attempt_offer_increase"'
        in attempt_popup
        and "popup_bottom,\n\t\t!free_offer," in attempt_popup
        and 'Callable(self, "_return_to_single_player_last_chance_from_coin_store"),\n'
        "\t\tfalse\n\t)" in attempt_popup
        and '"",\n\t\t!free_offer\n\t)' in attempt_popup
        and "_single_player_extra_attempt_is_free()"
        in function_body(main_source, "_decline_single_player_extra_attempt")
        and "if !free_offer:" in attempt_popup,
        "The protected extra-attempt popup must be compact, green, bouncing, non-dismissible, and ignore dimmer taps",
    )
    unhandled_input = function_body(main_source, "_unhandled_input")
    require(
        'get_nodes_in_group("single_player_last_chance_popup")' in unhandled_input
        and "\t\t\t\t_decline_single_player_extra_attempt()" in unhandled_input
        and "\t\t\t\tget_viewport().set_input_as_handled()" in unhandled_input
        and "if !_single_player_extra_attempt_is_free():" not in unhandled_input,
        "The guided extra-attempt popup cannot be declined with Back",
    )

    quiz_result = function_body(portrait, "_record_single_player_quiz_result")
    require("defer_final_reward" in quiz_result, "Final quiz reward is still credited early")
    require(
        "add_soft_currency" not in quiz_result and "add_stars" not in quiz_result,
        "Quiz rewards are still credited before the reward screen",
    )
    quiz_wrong_create = function_body(portrait, "_create_quiz_wrong_feedback")
    quiz_wrong_play = function_body(portrait, "_play_quiz_wrong_question_feedback")
    quiz_answer_selected = function_body(portrait, "_on_quiz_answer_selected")
    quiz_speed_tier = function_body(portrait, "_take_quiz_speed_tier")
    quiz_speed_reward = function_body(portrait, "_quiz_speed_reward_amount")
    quiz_feedback_text = function_body(portrait, "_quiz_correct_feedback_text")
    require(
        'loss_label.text = "−1"' in quiz_wrong_create
        and "LIFE_TICKET_ICON_TEXTURE" in quiz_wrong_create
        and "_add_portrait_icon_with_extrusion_to_holder(" in quiz_wrong_create
        and "PORTRAIT_QUIZ_FEEDBACK_PEAK_SCALE" in quiz_wrong_play
        and "PORTRAIT_QUIZ_FEEDBACK_SETTLE_DURATION" in quiz_wrong_play
        and "_start_quiz_advance_slide_out" in quiz_wrong_play
        and "if _quiz_single_player_embedded:" in quiz_answer_selected
        and "_play_quiz_wrong_question_feedback()" in quiz_answer_selected
        and "!_quiz_single_player_embedded" in quiz_answer_selected,
        "Wrong quiz answers do not replace the question with an animated -1 ticket cue",
    )
    require(
        "PORTRAIT_QUIZ_LIGHTNING_ANSWER_WINDOW_MSEC" in quiz_speed_tier
        and "PORTRAIT_QUIZ_FAST_ANSWER_WINDOW_MSEC" in quiz_speed_tier
        and "PORTRAIT_QUIZ_LIGHTNING_REWARD_STARS" in quiz_speed_reward
        and "PORTRAIT_QUIZ_FAST_REWARD_STARS" in quiz_speed_reward
        and all(f'tr("{key}")' in quiz_feedback_text for key in (
            "QUIZ_FEEDBACK_LIGHTNING", "QUIZ_FEEDBACK_FAST", "QUIZ_FEEDBACK_CORRECT"
        ))
        and "BUTTON_TEXT_STYLE_SCRIPT.apply_display(label)"
        in function_body(portrait, "_style_quiz_feedback_label")
        and "speed_reward_amount" in quiz_answer_selected,
        "Quiz speed tiers do not award 2/1 stars with distinct feedback",
    )
    early_final_claim = function_body(
        portrait, "_play_early_final_reward_coin_claim"
    )
    require(
        "GameState.claim_pending_single_player_reward()" in early_final_claim
        and "_queue_campaign_reward_on_home(" in early_final_claim
        and "_play_level_reward_collection(" in early_final_claim,
        "Credited coins must animate on the result or be queued for Home",
    )
    final_transition = function_body(
        portrait, "_start_single_player_level_summary_transition_deferred"
    )
    final_pack_bounce = function_body(
        read("scripts/ui/portrait_presentation.gd"), "_create_final_reward_pack_bounce"
    )
    require(
        "_create_final_reward_pack_bounce(pack, peak_callback)" in function_body(reward_prize, "_play_final_reward_pack_bounce")
        and "peak_callback: Callable = Callable()" in final_pack_bounce
        and "bounce_tween.tween_callback(peak_callback)" in final_pack_bounce
        and final_pack_bounce.index("bounce_tween.tween_callback(peak_callback)")
        < final_pack_bounce.index("var settle := bounce_tween.tween_property"),
        "Final reward peak callback does not run before the prize settles",
    )
    chest_claim = function_body(portrait, "_play_chest_level_reward_claim")
    require(
        "_play_chest_level_reward_claim.bind(chest_payouts)" in reward_screen
        and "_play_early_final_reward_coin_claim(payouts[0])" in chest_claim
        and "GameState.claim_pending_chest_reward()" in chest_claim
        and "_commit_pending_base_reward(false, true)" in function_body(game_state, "claim_pending_chest_reward")
        and all(call in function_body(game_state, "_commit_pending_base_reward")
                for call in ("_credit_pending_reward_coins()", "_credit_pending_reward_stars()", "_save_campaign_reward_balances("))
        and "_queue_campaign_reward_on_home(" in chest_claim
        and "_play_level_reward_collection(payouts[1], GameState.STAGE_REWARD_STARS" in chest_claim,
        "The completion chest must claim both currencies and route credited stars to the result or Home",
    )
    final_action_reveal = function_body(
        reward_prize, "_finish_final_reward_action_reveal"
    )
    require(
        '&"single_shine_after_reveal"' in function_body(reward_prize, "stage_reward_action")
        and 'button.call("play_single_attention_shine")' in final_action_reveal,
        "The final rewarded-ad button does not shine once after appearing",
    )
    require(
        "play_chest_burst" in final_transition
        and "bounce_peak_callback" in final_transition,
        "Chest transition lost its durable peak claim callback",
    )
    # Generic ad callback order is exercised by release_reward_regression.
    final_rewarded = function_body(portrait, "_on_final_reward_ad_rewarded")
    require(
        "GameState.claim_rewarded_double_request(request_id)" in final_rewarded,
        "Final x2 reward is not claimed on rewarded callback",
    )
    require(
        "show_menu()" not in final_rewarded,
        "Home is still opened while the native rewarded ad is visible",
    )
    final_reward_closed = function_body(portrait, "_on_final_reward_ad_closed")
    require(
        "_finish_single_player_final_reward_claim()" in final_reward_closed,
        "Final reward presentation does not wait for the ad close callback",
    )
    final_reward_finish = function_body(portrait, "_finish_single_player_final_reward_claim")
    require(
        "GameState.settle_pending_single_player_reward()" in final_reward_finish
        and "_finish_level_after_reward(show_base_interstitial)" in final_reward_finish
        and "_finish_completed_single_player_stage_result()" in function_body(portrait, "_finish_level_after_reward")
        and "_stop_final_reward_continue_attention()" in final_reward_finish
        and "_queue_campaign_reward_on_home(" in final_reward_finish
        and "GameState.STAGE_REWARD_STARS" in final_reward_finish,
        "Final reward does not use the common result route and queue outstanding stars",
    )
    home_currency_animation = function_body(portrait, "_play_pending_home_reward_animation")
    require(
        'call_deferred("_play_pending_home_reward_animation", result_transition_generation)' in portrait
        and "_portrait_pending_home_reward = Vector2i.ZERO" in home_currency_animation
        and "GameState.STAGE_REWARD_COINS" in home_currency_animation
        and "GameState.STAGE_REWARD_STARS" in home_currency_animation,
        "Home does not consume the queued coin and star animations",
    )

    legal_popup = function_body(portrait, "_show_legal_consent_popup")
    legal_component = read("scripts/ui/legal_consent_popup.gd")
    legal_accept = function_body(portrait, "_accept_legal_documents")
    require(
        ('call_deferred("_show_legal_consent_popup")' in guided_home_screen
         or ("_finish_home_startup_checks(tournament)" in guided_home_screen
             and 'call_deferred("_show_legal_consent_popup")' in guided_home_checks)),
        "Home does not show the legal confirmation on first launch",
    )
    require(
        'load("res://scripts/ui/legal_consent_popup.gd").show(self, _accept_legal_documents' in legal_popup
        and '"legal_consent_popup"' in legal_component
        and 'layer_index, Callable(), 225.0, 512.0' in legal_component
        and 'PALETTE.ACCENT_ORANGE, "", false)' in legal_component,
        "The mandatory legal popup can be dismissed without acceptance",
    )
    require(
        "GameState.accept_legal_documents()" in legal_accept
        and "_remove_legal_consent_popup()" in legal_accept
        and "_check_startup_guided_resume()" in legal_accept,
        "Legal acceptance is not persisted before returning to Home",
    )
    require(
        'terms_of_service_url="https://trinarr.github.io/hangman20_godot/terms-of-service.html"'
        in project
        and 'terms_of_service_url_en="https://trinarr.github.io/hangman20_godot/terms-of-service-en.html"'
        in project
        and 'privacy_policy_url="https://trinarr.github.io/hangman20_godot/privacy-policy.html"'
        in project
        and 'privacy_policy_url_en="https://trinarr.github.io/hangman20_godot/privacy-policy-en.html"'
        in project,
        "GitHub Pages legal URL settings are missing",
    )
    require(
        "set_user_consent" not in legal_popup + legal_accept,
        "Accepting Terms must not opt the player into personalized advertising",
    )

    # The rewards suite exercises the stage write, rollback and retry.
    session_reward = function_body(session, "finish_result")
    require(
        "add_stars" not in session_reward,
        "Stars are still granted directly at round completion",
    )
    stage_currency = function_body(main_source, "_single_player_stage_reward_currency")
    require(
        "GameState.STAGE_REWARD_COINS" in stage_currency
        and "GameState.STAGE_REWARD_STARS" in stage_currency
        and "_single_player_stage_is_quiz" in stage_currency
        and "QUIZ_STAGE_REWARD_COIN_MULTIPLIER" in function_body(
            main_source, "_single_player_stage_reward_amount"
        ),
        "Hangman stages must pay stars while embedded quiz stages pay coins",
    )
    quiz_fallback = function_body(main_source, "_start_single_player_word")
    quiz_slots = function_body(main_source, "_single_player_level_question_slots")
    quiz_slot_conversion = function_body(
        game_state, "convert_single_level_question_slot_to_word"
    )
    quiz_start = function_body(portrait, "_start_single_player_question")
    quiz_resume = function_body(portrait, "_home_profile_resume_saved_single_player_level")
    require(
        "GameState.convert_single_level_question_slot_to_word" in quiz_fallback
        and "_persist_active_single_player_word_session()" in quiz_fallback
        and "has_single_level_question_slots_assignment" in quiz_slots
        and "slots_by_level[level_key] = resolved_slots" in quiz_slot_conversion
        and 'active_single_player_session = {}' in quiz_slot_conversion
        and "question.is_empty()" in quiz_start
        and "_start_single_player_word(level_index, word_slot, [], true)" in quiz_start
        and "_start_single_player_word(level_index, word_slot, [], true)" in quiz_resume,
        "Missing atomic quiz-to-Hangman fallback for unavailable campaign questions",
    )

    stage_result = function_body(main_source, "_single_player_mark_current_word_finished")
    require(
        '"reward_currency": stage_reward_currency' in stage_result
        and '"reward_claimed": !has_stage_reward' in stage_result
        and 'result["single_player_retry_crossword"] = retry_crossword' in stage_result,
        "Pending stage reward is not persisted with level resume state",
    )
    level_completed = function_body(game_state, "is_single_level_completed")
    level_progress = function_body(game_state, "mark_single_level_word_played")
    level_prepare = function_body(main_source, "_prepare_single_player_level_attempt")
    require(
        "get_single_level_played_count" in level_completed
        and '"chain_ended": completed or retry_crossword' in level_progress
        and "is_single_level_failed" not in level_prepare,
        "Crossword retry or quiz completion is missing from level progression",
    )
    for field in ("total_mistakes", "continued"):
        require(
            f'"{field}": {field}' in function_body(session, "to_save_data")
            and f'source.get("{field}"' in function_body(session, "restore_from_save_data"),
            f"Missing crossword history field: {field}",
        )
    require(
        "GameSession.get_reward_attempts()" in function_body(main_source, "_finish_round")
        and "continued = true" in function_body(session, "grant_deferred_attempt")
        and "0 if continued" in function_body(session, "get_reward_attempts"),
        "Refilled attempts must not increase the crossword reward",
    )
    campaign_attempt_reward = function_body(main_source, "_grant_remaining_attempt_star_reward")
    require(
        "GameState.current_mode != GameState.GameMode.SINGLE_PLAYER" in campaign_attempt_reward,
        "Single-player Hangman no longer grants stars for its remaining attempts",
    )
    reward_screen = function_body(portrait, "_show_single_player_reward_chain_screen")
    reward_continue = function_body(portrait, "_continue_from_single_player_reward_chain")
    reward_exit_to_menu = function_body(main_source, "_result_back_action")
    # Refill dismissal and continuation are exercised by level_reward_navigation.
    require(
        'tr("REWARD_STAGE_COMPLETED")' in reward_screen
        and 'tr("REWARD_STAGE_FAILED")' in reward_screen
        and "_single_player_level_completed_label()" in reward_screen
        and "is_failure_reward and !final_stage_completed" in reward_screen
        and "PORTRAIT_SINGLE_REWARD_SUCCESS_TITLE_COLOR" in reward_screen
        and "GameState.get_hearts() <= 0" in reward_continue
        and "_show_heart_refill_popup" in reward_continue,
        "Stage result copy or the zero-heart reset flow is incomplete",
    )
    localized_rows = {
        row["keys"]: row for row in csv.DictReader(StringIO(localization))
    }
    require(
        all(
            localized_rows.get(key, {}).get(language, "").strip()
            for key in ("REWARD_STAGE_COMPLETED", "REWARD_STAGE_FAILED", "LEVEL_COMPLETED_TITLE")
            for language in ("ru", "en")
        )
        and 'tr("LEVEL_COMPLETED_TITLE")'
        in function_body(portrait, "_single_player_level_completed_label"),
        "Stage and level result headings must use nonempty RU/EN translations",
    )
    require(
        "completed_level_index + 1 if completed_level_index >= 0 else -1"
        in completed_stage_finish
        and "open_next_theme_popup and !_single_player_returns_home_after_reward(completed_level_index)"
        in completed_stage_finish
        and "_show_single_player_level_popup(next_theme_level_index, -1, false, true)"
        in completed_stage_finish
        and "_show_menu_after_campaign_reward(completed_level_index)" in completed_stage_finish
        and "_finish_campaign_home.bind(completed_level_index" in function_body(portrait, "_show_menu_after_campaign_reward")
        and "_show_menu_screen(completed_level_index)" in function_body(portrait, "_finish_campaign_home")
        and 'last_result_data.get("single_player_retry_crossword", false)' in reward_exit_to_menu
        and "_discard_round_for_navigation()" in reward_exit_to_menu
        and "show_menu()" in reward_exit_to_menu
        and "clear_active_single_player_session" not in reward_exit_to_menu,
        "Early Continue must open the next theme; later results return Home and preserve resumable rewards",
    )
    require(
        "reward_on_home and _portrait_ads_enabled()" in reward_screen
        and "_stage_coin_reward_collect_button(" in reward_screen
        and "_claim_single_player_final_reward" in reward_screen,
        "The main reward must pair the ordinary collect button with an available ad",
    )
    require(
        '"tournament.unlock_completed_levels"' in function_body(portrait, "_opens_tournament_after_level")
        and "level_index + 1" in function_body(portrait, "_opens_tournament_after_level")
        and "_opens_tournament_after_level(completed_level_index)" in function_body(portrait, "_show_menu_after_campaign_reward")
        and "present_after_home_return" in function_body(portrait, "_finish_campaign_home"),
        "The tournament unlock must return Home and request its introduction",
    )
    theme_popup = function_body(portrait, "_show_single_player_level_popup")
    theme_popup_close_to_menu = function_body(
        main_source, "_close_single_player_theme_popup_to_menu"
    )
    back_input = function_body(main_source, "_unhandled_input")
    require(
        "return_to_menu_on_close" in theme_popup
        and "_close_single_player_theme_popup_to_menu" in picker
        and "_remove_single_player_theme_popup()" in theme_popup_close_to_menu
        and "show_menu()" in theme_popup_close_to_menu
        and "single_player_popup_return_to_menu_on_close" in back_input,
        "Post-level theme popup does not close back to Home",
    )
    forfeit = function_body(main_source, "_forfeit_single_player_round")
    forfeit_finish = function_body(main_source, "_finish_forfeit_exit")
    forfeit_screen = function_body(portrait, "_show_single_player_forfeit_reward_screen")
    forfeit_result = function_body(main_source, "_single_player_forfeit_reward_data")
    strip_forfeit_rewards = function_body(
        main_source, "_single_player_strip_win_rewards_for_forfeit"
    )
    require(
        "reset_single_level_attempt" not in forfeit
        and "_single_player_mark_current_word_finished" in forfeit
        and "_finish_forfeit_exit" in forfeit
        and "_show_single_player_forfeit_reward_screen" in forfeit_finish
        and "GameSession.discard_current_round()" in forfeit
        and 'last_result_is_win = false' in forfeit
        and 'result["single_player_stage_won"] = false' in forfeit_result
        and 'result["single_player_chain_failed"] = false' in forfeit_result
        and "spend_stars" in strip_forfeit_rewards
        and "clear_pending_single_player_reward" in strip_forfeit_rewards
        and 'Callable(self, "_show_single_player_reward_chain_screen")' in forfeit_screen
        and 'Callable(self, "_result_back_action")' in forfeit_screen
        and "show_reward_action.call()" in forfeit_screen,
        "Forced stage exits must persist the result and resume through the reward or retry flow",
    )
    pending_claim = function_body(game_state, "claim_pending_single_player_reward")
    require(
        "add_stars" not in pending_claim and "stars_changed" not in pending_claim,
        "The final coin ad multiplier must not duplicate or multiply stars",
    )

    home_screen = function_body(portrait, "_show_menu_screen")
    resource_counters = read("scripts/ui/portrait_resource_counters.gd")
    home_counters = function_body(resource_counters, "_stage_home_resource_counters")
    home_counter_content = function_body(resource_counters, "_stage_home_resource_counter_content")
    home_counter_component = read("scripts/ui/home_resource_counters.gd")
    game_header = function_body(portrait, "_stage_portrait_game_header")
    quiz_screen = function_body(portrait, "_home_profile_show_quiz_game_screen")
    reward_screen = function_body(portrait, "_show_single_player_reward_chain_screen")
    for name in (
        "_stage_home_resource_counters",
        "_stage_home_resource_counter_content",
        "_stage_currency_counter",
        "_stage_centered_coin_only_counter",
        "_stage_star_counter",
        "_stage_heart_counter",
        "_stage_coin_and_star_counters",
    ):
        require(
            f"_resource_counters().{name}(" in function_body(portrait, name),
            f"Resource counter adapter no longer delegates {name}",
        )
    require(
        "_stage_home_resource_counters" in home_screen
        and 'preload("res://scripts/ui/home_resource_counters.gd").new()' in home_counters
        and 'counters.build_counters = actions[&"_stage_home_resource_counter_content"].bind(return_action)' in home_counters
        and '&"_stage_home_resource_counter_content": Callable(self, "_stage_home_resource_counter_content")' in function_body(portrait, "_resource_counters")
        and "_portrait_top_bar_content.add_child(counters)" in home_counters
        and "_rebuild()" in function_body(home_counter_component, "_ready")
        and "build_counters.call(self)" in function_body(home_counter_component, "_rebuild")
        and "_stage_centered_coin_only_counter" in home_counter_content
        and "_stage_heart_counter" in home_counter_content
        and "_stage_star_counter" in home_counter_content,
        "Home does not expose coins, hearts, and stars",
    )
    require(
        "_stage_coin_and_star_counters" in quiz_screen
        and "_resource_counters().stage_reward_counters(" in reward_screen
        and "_stage_coin_and_star_counters(" in function_body(resource_counters, "stage_reward_counters"),
        "Standalone quiz and reward screens do not expose coins and stars",
    )
    require(
        'tr("LEVEL_NUMBER")' in game_header
        and "_stage_portrait_game_header(single_player_active_level_index, _quiz_selected_theme_index)" in quiz_screen
        and "_stage_coin_and_star_counters" not in game_header
        and "_stage_centered_coin_only_counter" not in game_header,
        "Campaign word and quiz headers should show the level without resource counters",
    )
    counter_bodies = "\n".join(
        function_body(resource_counters, name)
        for name in (
            "_stage_currency_counter",
            "_stage_centered_coin_only_counter",
            "_stage_star_counter",
            "_stage_heart_counter",
        )
    )
    require(
        counter_bodies.count("Color.TRANSPARENT,\n\t\t0.0") == 4,
        "A top resource counter still draws its panel outline",
    )
    reward_animation = function_body(
        portrait, "_play_single_player_reward_resource_collection"
    )
    require(
        "STAR_CURRENCY_TEXTURE" in reward_animation
        and "_portrait_star_icon_visual" in reward_animation,
        "Star rewards do not fly into the star counter",
    )
    star_icon = ROOT / "flash_assets/star_currency_icon.png"
    require(star_icon.is_file(), "Raster star currency icon is missing")
    star_bytes = star_icon.read_bytes()
    require(
        star_bytes.startswith(b"\x89PNG\r\n\x1a\n")
        and len(star_bytes) > 25
        and star_bytes[25] in (4, 6),
        "Star icon must be a transparent PNG",
    )
    require(
        not (ROOT / "flash_assets/star_currency_icon.svg").exists(),
        "Obsolete SVG star icon is still present",
    )

    require('package/unique_name="com.trinarr.Hangman20"' in export, "Android package identity changed")
    require("user_data_backup/allow=false" in export, "Cloud/Android backup must remain disabled")
    verify_word_keys()
    print("Save integrity verified: durable saves, legal acceptance, rewards, ads, and level resume.")


if __name__ == "__main__":
    main()
