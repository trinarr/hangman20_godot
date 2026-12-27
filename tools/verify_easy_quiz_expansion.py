#!/usr/bin/env python3
"""Check the 2026-10-04 easy quiz addition and released content identity."""
from collections import Counter
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FIRST_ID, LAST_ID = 1329, 1928
# Pre-expansion catalog after withdrawing duplicate IDs 262, 492 and 647.
ORIGINAL_COUNT = 1297
BASELINE = {
    "records": "f9d6452336f1cef971c84051fd1dab6f50b3e8ef73bcec68e40ebd47f0a02f32",
    "retired_ids": "3441ce093eaa890d75e763682a9c80cf4c9cc8ef0ced32005866fab6145cee92",
    "ru_questions": "e5d64a46237f9c2b8f6f4817b00d5aeaa5e37a3a24cc28fe77f1a912fb5f0e01",
    "en_questions": "931813031db18136c251552cfa747ce9b5f0a4b9562f0bc6ade1d49d2c1f0459",
}


def digest(value):
    return hashlib.sha256(json.dumps(value, ensure_ascii=False, sort_keys=True,
                                   separators=(",", ":")).encode()).hexdigest()


def require(ok, message):
    if not ok:
        raise SystemExit(message)


# Only these five pre-expansion questions were regraded for the geography opening.
# Validate the live grades before reconstructing the historical hash inputs.
GEOGRAPHY_GRADES = {
    176: (.08, .11), 432: (.06, .11), 433: (.08, .13),
    434: (.08, .15), 711: (.06, .09),
}


def restore_original_grade(question):
    grades = GEOGRAPHY_GRADES.get(question["id"])
    if grades:
        old, current = grades
        require(question["difficulty"] == current, f"Unexpected geography grade: {question['id']}")
        question["difficulty"] = old


def main():
    catalog = json.loads((ROOT / "data/quiz_catalog.json").read_text(encoding="utf-8"))
    for record in catalog["records"]:
        if record["id"] < FIRST_ID:
            for question in record["questions"].values():
                restore_original_grade(question)
    require(digest([r for r in catalog["records"] if r["id"] < FIRST_ID]) == BASELINE["records"],
            "Existing editorial records changed")
    require(digest(catalog["retired_ids"]) == BASELINE["retired_ids"], "Existing quiz aliases changed")
    additions = {r["id"]: r for r in catalog["records"] if FIRST_ID <= r["id"] <= LAST_ID}
    require(set(additions) == set(range(FIRST_ID, LAST_ID + 1)), "Missing/changed new quiz IDs")
    for language in ("ru", "en"):
        payload = json.loads((ROOT / f"data/quiz_questions_{language}.json").read_text(encoding="utf-8"))
        questions = payload["questions"]
        original = [q for q in questions if q["id"] < FIRST_ID]
        require(len(original) == ORIGINAL_COUNT and questions[:ORIGINAL_COUNT] == original,
                f"Existing runtime order changed: {language}")
        for question in original:
            restore_original_grade(question)
        require(digest(original) == BASELINE[language + "_questions"],
                f"Existing question/answer/difficulty/ID changed: {language}")
        explanations = json.loads((ROOT / f"data/quiz_explanations_{language}.json").read_text(encoding="utf-8"))["explanations"]
        # Explanation wording remains editable; identity belongs to question IDs.
        require(set(explanations) == {str(q["id"]) for q in questions}, f"Incomplete explanation coverage: {language}")
        require(all(isinstance(text, str) and text.strip() for text in explanations.values()),
                f"Empty/invalid explanation: {language}")
        new = [q for q in questions if FIRST_ID <= q["id"] <= LAST_ID]
        require(len(new) == 600, f"Expected 600 additions: {language}")
        for theme in range(1, 11):
            rows = [q for q in new if q["theme_id"] == theme]
            easy = [q for q in rows if q["difficulty"] <= .16]
            light = [q for q in rows if .16 < q["difficulty"] <= .25]
            require(len(rows) == 60 and len(easy) == 40 and len(light) == 20,
                    f"Wrong theme quotas: {language}/{theme}")
            require(Counter(q["difficulty"] for q in easy) == {.08: 10, .10: 10, .12: 10, .14: 10},
                    f"Easy grades drifted: {language}/{theme}")
            require(Counter(q["correct_index"] for q in easy) == {i: 10 for i in range(4)},
                    f"Easy correct positions unbalanced: {language}/{theme}")
            require(Counter(q["correct_index"] for q in light) == {i: 5 for i in range(4)},
                    f"Light correct positions unbalanced: {language}/{theme}")
            for q in rows:
                require(q == additions[q["id"]]["questions"][language], "New catalog/runtime mismatch")
                require(explanations[str(q["id"])] not in (q["question"], q["answers"][q["correct_index"]]),
                        "Explanation only repeats question/answer")
        print(f"{language}: 600 new (400 <=0.16, 200 >0.16–0.25); {len(questions)} total; old question identities/content intact; explanations complete")
    for record in additions.values():
        require(record["questions"]["ru"]["correct_index"] == record["questions"]["en"]["correct_index"],
                "Localized correct positions differ")
        require(record["source_id"] == record["id"] and record["action"] == "add", "Addition lost stable identity")
    print("Easy quiz expansion checks passed")


if __name__ == "__main__":
    main()
