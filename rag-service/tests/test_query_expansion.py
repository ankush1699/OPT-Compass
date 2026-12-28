import pytest

from app.retrieve import expand_query, regulation_wording


def test_expand_query_spells_out_abbreviations_and_keeps_the_users_words():
    assert expand_query("Does OPT end if I transfer?") == "Does OPT (optional practical training) end if I transfer?"
    assert expand_query("what does my dso do with sevis") == (
        "what does my dso (designated school official) do with sevis (Student and Exchange Visitor Information System)"
    )


def test_expand_query_leaves_other_text_alone():
    assert expand_query("How many days of unemployment?") == "How many days of unemployment?"
    assert expand_query("I want to opt out") == "I want to opt (optional practical training) out"  # known false positive
    assert expand_query("optional practical training and OPT") == "optional practical training and OPT"
    assert expand_query("OPT then OPT again") == "OPT (optional practical training) then OPT again"
    assert expand_query("pdso") == "pdso (principal designated school official)"


def test_search_expands_for_candidates_but_reranks_on_the_original_question(monkeypatch):
    import app.retrieve as retrieve

    seen = {}
    monkeypatch.setattr(retrieve, "_dense", lambda conn, q, n: seen.setdefault("dense", q) and [1])
    monkeypatch.setattr(retrieve, "_keyword", lambda conn, q, n: [1])
    monkeypatch.setattr(retrieve, "rerank_scores", lambda q, passages: seen.setdefault("rerank", q) and [0.9])

    class Conn:
        def execute(self, *_a, **_k):
            return [(1, "eCFR", "u", "c", "text")]

    hits = retrieve.search(Conn(), "Does OPT end?", top_k=1, mode="rerank")
    assert [h.id for h in hits] == [1]
    assert seen["dense"] == "Does OPT (optional practical training) end?"
    assert seen["rerank"] == "Does OPT end?"


@pytest.mark.parametrize(
    "question, reworded",
    [
        ("Can I travel outside the US while on OPT?", "Can I temporary absence from the United States while on post-completion practical training?"),
        ("Can I leave the U.S. on OPT?", "Can I temporary absence from the United States on post-completion practical training?"),
        ("Going home on OPT, can I return?", "temporary absence from the United States on post-completion practical training, can I return?"),
        ("Can I work part time on OPT?", "Can I work 20 hours a week on post-completion practical training?"),
        ("is 20hrs a week enough on stem opt", "is 20 hours a week enough on stem opt"),  # STEM OPT keeps its own name
        ("how long without a job on opt", "how long unemployment on post-completion practical training"),
    ],
)
def test_casual_wording_becomes_regulation_wording(question, reworded):
    assert regulation_wording(question) == reworded


def test_questions_without_casual_wording_are_not_reworded():
    # "OPT" alone must not trigger it: rewriting every OPT lost a dev question.
    for question in ("What document does the DSO give me when OPT is recommended?", "Can I study part time?", "Is USCIS slow?"):
        assert regulation_wording(question) is None


def test_reworded_question_is_searched_and_the_better_rerank_score_wins(monkeypatch):
    import app.retrieve as retrieve

    searched, reranked = [], []
    monkeypatch.setattr(retrieve, "_dense", lambda conn, q, n: searched.append(q) or [1, 2])
    monkeypatch.setattr(retrieve, "_keyword", lambda conn, q, n: [])

    def scores(q, passages):
        reranked.append(q)
        return [0.6, 0.1] if len(reranked) == 1 else [0.2, 0.9]

    monkeypatch.setattr(retrieve, "rerank_scores", scores)

    class Conn:
        def execute(self, *_a, **_k):
            return [(1, "eCFR", "u", "c", "one"), (2, "eCFR", "u", "c", "two")]

    hits = retrieve.search(Conn(), "Can I travel on OPT?", top_k=2, mode="rerank")
    reworded = "Can I temporary absence from the United States on post-completion practical training?"
    assert searched == ["Can I travel on OPT (optional practical training)?", reworded]
    assert reranked == ["Can I travel on OPT?", reworded]
    assert [(h.id, h.score) for h in hits] == [(2, 0.9), (1, 0.6)]
