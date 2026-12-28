"""Where the time of one answer goes: embedding, database, rerank, model.

  python -m eval.latency                 # retrieval stages on the dev and user-found questions, no model calls
  python -m eval.latency --model 5       # also asks the model 5 of them (uses quota), with the pause between calls reported apart

Numbers depend on the machine; run it on the server to see the server's. The model part streams, like the page does.
"""
import argparse
import json
import os
import statistics
import time
from pathlib import Path

import app.llm as llm
import app.retrieve as retrieve
from app.db import connect
from app.generate import answer_stream

HERE = Path(__file__).parent
STAGES = {"embed": "embed_query", "dense sql": "_dense", "keyword sql": "_keyword", "rerank": "rerank_scores"}


def questions() -> list[str]:
    files = ("questions.jsonl", "questions_user_found.jsonl")
    return [json.loads(line)["question"] for f in files for line in (HERE / f).read_text().splitlines() if line.strip()]


def instrument(spent: dict[str, float]) -> None:
    """Wrap each stage so its time is added to `spent`."""
    for stage, name in STAGES.items():
        def timed(*args, _inner=getattr(retrieve, name), _stage=stage, **kwargs):
            started = time.perf_counter()
            try:
                return _inner(*args, **kwargs)
            finally:
                spent[_stage] = spent.get(_stage, 0.0) + time.perf_counter() - started

        setattr(retrieve, name, timed)


def row(name: str, seconds: list[float]) -> str:
    ordered = sorted(seconds)
    return f"{name:<34}{statistics.median(ordered) * 1000:>9.0f}{ordered[int(0.95 * (len(ordered) - 1))] * 1000:>9.0f}"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=int, default=0, metavar="N", help="also stream N answers from the configured model")
    args = parser.parse_args()
    conn = connect()
    started = time.perf_counter()
    retrieve.search(conn, "warm up", 6, "rerank")
    print(f"first search, loading both models: {time.perf_counter() - started:.1f} s ({len(os.sched_getaffinity(0))} CPU cores)\n")

    spent: dict[str, float] = {}
    instrument(spent)
    rows: dict[bool, list[dict]] = {False: [], True: []}
    hits = {}
    for question in questions():
        spent.clear()
        started = time.perf_counter()
        hits[question] = retrieve.search(conn, question, 6, "rerank")
        total = time.perf_counter() - started
        stages = dict(spent)
        stages["dense sql"] -= stages["embed"]  # _dense embeds the question itself
        rows[retrieve.regulation_wording(question) is not None].append({**stages, "retrieval total": total})
    for reworded, group in rows.items():
        if not group:
            continue
        print(f"{'reworded' if reworded else 'not reworded'}: {len(group)} questions")
        print(f"{'  stage':<34}{'median ms':>9}{'p95 ms':>9}")
        for stage in ("embed", "dense sql", "keyword sql", "rerank", "retrieval total"):
            print(row("  " + stage, [g[stage] for g in group]))

    if args.model:
        paused = [0.0]
        inner = llm.GeminiProvider._pace

        def pace(self):
            begun = time.perf_counter()
            inner(self)
            paused[0] += time.perf_counter() - begun

        llm.GeminiProvider._pace = pace
        first, whole, pause = [], [], []
        for question in list(hits)[:: max(1, len(hits) // args.model)][: args.model]:
            paused[0], begun, seen = 0.0, time.perf_counter(), None
            for item in answer_stream(question, hits[question]):
                if isinstance(item, str) and seen is None:
                    seen = time.perf_counter() - begun - paused[0]
            first.append(seen or 0.0)
            whole.append(time.perf_counter() - begun - paused[0])
            pause.append(paused[0])
        print(f"\nmodel: {len(whole)} answers, back to back\n{'':<34}{'median ms':>9}{'p95 ms':>9}")
        print(row("  first text", first))
        print(row("  whole answer (with any retries)", whole))
        print(row("  pause before the call", pause))


if __name__ == "__main__":
    main()
