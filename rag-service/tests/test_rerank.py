import math

import app.rerank as rerank


def test_scores_come_back_in_the_order_of_the_passages(monkeypatch):
    class Model:
        def rerank(self, question, passages, batch_size):
            assert passages == sorted(passages, key=len)  # similar lengths are scored together
            return (float(len(p)) for p in passages)

    monkeypatch.setattr(rerank, "_model", Model)
    passages = ["four", "a", "seven77", "to"]
    assert rerank.rerank_scores("q", passages) == [1 / (1 + math.exp(-len(p))) for p in passages]


def test_no_passages_gives_no_scores(monkeypatch):
    monkeypatch.setattr(rerank, "_model", lambda: type("M", (), {"rerank": lambda self, q, p, batch_size: iter(())})())
    assert rerank.rerank_scores("q", []) == []
