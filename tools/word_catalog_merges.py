"""Validate approved catalog edits and reconstruct the earlier editorial snapshot."""
import json

from curate_word_database import MAX_ANSWER_CELLS, ROOT, difficulty

CROSSWORD_BATCH = 'crossword_expansion_20261231'


def catalog_edits_for_language(language):
    path = ROOT / 'tools/word_catalog_merges_20261201.json'
    revision = json.loads(path.read_text(encoding='utf-8'))
    return [edit for edit in revision['merges'] + revision['recalibrations'] + revision['renames'] + revision['retirements']
            if edit['language'] == language]


def restore_hint_final_periods(entries, language):
    path = ROOT / 'tools/word_hint_final_periods_20261201.json'
    removed = set(json.loads(path.read_text(encoding='utf-8'))[language])
    restored = []
    for entry in entries:
        if entry['id'] in removed:
            assert not entry['hint'].endswith('.'), ('Final period still present', entry['id'])
            entry = {**entry, 'hint': entry['hint'] + '.'}
        restored.append(entry)
    return restored


def restore_hint_specificity(entries, language):
    path = ROOT / 'tools/word_hint_tiers_20261201.json'
    revision = json.loads(path.read_text(encoding='utf-8'))
    previous_scores = {}
    for edit in catalog_edits_for_language(language):
        if 'canonical_before' in edit:
            canonical = edit['canonical_before']
            previous_score = difficulty(canonical, language)
            if previous_score != edit['difficulty']:
                previous_scores[(canonical['id'], edit['difficulty'])] = previous_score
    for section, minimum in (
        ('lower_difficulty_editorial_changes', 0.0), ('final_editorial_changes', 0.6),
        ('readability_changes', 0.0), ('fact_check_changes', 0.6),
        ('answer_leak_changes', 0.2), ('softened_changes', 0.4),
        ('priority_changes', 0.0), ('changes', 0.2),
    ):
        rows = [row for row in revision[section] if row['language'] == language]
        changes = {row['id']: row for row in rows}
        assert len(changes) == len(rows), section
        restored = []
        for entry in entries:
            if change := changes.get(entry['id']):
                score = difficulty(entry, language)
                assert change['difficulty'] >= minimum, entry['id']
                assert change['difficulty'] in (score, previous_scores.get((entry['id'], score))), entry['id']
                assert entry['hint'] == change['after'] != change['before'], entry['id']
                entry = {**entry, 'hint': change['before']}
            restored.append(entry)
        entries = restored
    return entries


def catalog_before_edits(catalog, language):
    path = ROOT / 'tools/word_catalog_length_retirements.json'
    retired = json.loads(path.read_text(encoding='utf-8'))[language]
    active_ids = {entry['id'] for entry in catalog['entries']}
    retired_ids = {entry['id'] for entry in retired}
    assert len(retired_ids) == len(retired) and not active_ids & retired_ids
    assert all(len(entry['answer']) > MAX_ANSWER_CELLS for entry in retired)
    # These new identities postdate all archived hint and migration snapshots.
    prior = [e for e in catalog['entries'] if e.get('assessment') != CROSSWORD_BATCH]
    before_tiers = restore_hint_specificity(prior + retired, language)
    entries = {entry['id']: entry for entry in restore_hint_final_periods(before_tiers, language)}
    for edit in reversed(catalog_edits_for_language(language)):
        retired = edit.get('retired')
        if retired is not None:
            assert retired['id'] not in entries, ('Retired answer still active', retired['id'])
        if set(edit) == {'language', 'retired'}:
            entries[retired['id']] = retired
            continue
        canonical = edit['canonical_before']
        target = edit['difficulty']
        expected = canonical.copy()
        if 'hint' in edit:
            expected['hint'] = edit['hint']
        if retired is not None:
            previous_score = difficulty(canonical, language)
            if target != previous_score:
                expected['score_adjustment'] = round(
                    canonical.get('score_adjustment', 0.0) + target - previous_score, 4
                )
            entries[retired['id']] = retired
        elif 'answer' in edit:
            expected['answer'] = edit['answer']
            if 'score_adjustment' in edit:
                expected['score_adjustment'] = edit['score_adjustment']
        else:
            expected['concept_score'] = edit['concept_score']
            expected.pop('score_adjustment', None)
            expected.pop('maximum', None)
            if 'target_difficulty' in expected:
                expected['target_difficulty'] = target
        active = entries[canonical['id']]
        assert active == expected and difficulty(active, language) == target, (
            'Unapproved change to canonical answer', canonical['id']
        )
        entries[canonical['id']] = canonical
    return {**catalog, 'entries': list(entries.values())}
