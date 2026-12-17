"""Compare lexical candidate sources against the same AST passage vector index."""

import argparse
from bisect import bisect_right
from collections import defaultdict
from contextlib import closing
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import statistics
import subprocess
import tempfile
import time

CANDIDATES = 20
RESULTS = 5
RRF_K = 60
TOKEN = re.compile(r"[\u3400-\u9fff]+|(?:--|/)?[a-z0-9][a-z0-9_./-]*")
STOP_WORDS = set("a an and are can do does for from how i in is it of on or the to what when where which with".split())


def terms(text):
    for match in TOKEN.findall(text.casefold()):
        word = match.rstrip("./-")
        if "\u3400" <= word[0] <= "\u9fff":
            # Preserve two-character Chinese queries and index longer runs as bigrams.
            yield from (word[i:i + 2] for i in range(max(1, len(word) - 1)))
        elif word not in STOP_WORDS:
            yield word


def load_passages(db_path, workspace):
    with closing(sqlite3.connect(db_path)) as db:
        rows = db.execute("""
            SELECT p.id, p.path, p.start, p.end, p.line, d.digest
            FROM passages p JOIN documents d ON p.path = d.path
            ORDER BY p.path, p.start
        """).fetchall()
    passages = {}
    by_file = defaultdict(list)
    sources = {}
    for key, file, start, end, line, digest in rows:
        path = Path(file)
        path.relative_to(workspace)
        if path not in sources:
            source = path.read_bytes()
            if hashlib.sha256(source).hexdigest() != digest:
                raise ValueError(f"Benchmark expects an unchanged UTF-8 (LF) fixture: {path}")
            sources[path] = source
        text = sources[path][start:end].decode("utf-8")
        passages[key] = (path, start, end, line, text)
        by_file[path].append((start, end, key))
    return passages, by_file


def fts_tokens(words):
    # Each normalized term is one SQLite token, including punctuation in flags and paths.
    return " ".join(word.encode("utf-8").hex() for word in words)


def rg_rank(workspace, words, by_file, starts, rg):
    if not words:
        return []
    command = [rg, "--no-config", "--json", "--fixed-strings", "--ignore-case"]
    for word in words:
        command.extend(["-e", word])
    command.extend(["--", *(str(path.relative_to(workspace)) for path in by_file)])
    response = subprocess.run(command, cwd=workspace, check=False, capture_output=True)
    if response.returncode not in (0, 1):
        raise RuntimeError(response.stderr.decode())
    matches = defaultdict(set)
    for line in response.stdout.splitlines():
        event = json.loads(line)
        if event["type"] != "match":
            continue
        hit = event["data"]
        path = workspace / hit["path"]["text"]
        spans = by_file[path]
        for match in hit["submatches"]:
            offset = hit["absolute_offset"] + match["start"]
            end_offset = hit["absolute_offset"] + match["end"]
            index = bisect_right(starts[path], offset) - 1
            if index >= 0 and end_offset <= spans[index][1]:
                matches[spans[index][2]].add(match["match"]["text"].casefold())
    return sorted(matches, key=lambda key: (-len(matches[key]), key))[:CANDIDATES]


def fts_rank(db, words):
    if not words:
        return []
    expression = " OR ".join(fts_tokens(words).split())
    return [key for (key,) in db.execute(
        "SELECT rowid FROM lexical WHERE lexical MATCH ? ORDER BY rank, rowid LIMIT ?",
        (expression, CANDIDATES),
    )]


def fuse(vector, lexical):
    scores = defaultdict(float)
    for ranking in (vector, lexical):
        for rank, key in enumerate(ranking, 1):
            scores[key] += 1 / (RRF_K + rank)
    return sorted(scores, key=lambda key: -scores[key])[:RESULTS]


def timed(function, *args):
    start = time.perf_counter()
    result = function(*args)
    return result, round((time.perf_counter() - start) * 1000, 2)


def evaluate(args, db):
    workspace = args.workspace.resolve()
    passages, by_file = load_passages(args.index.resolve(), workspace)
    passage_keys = {(str(path), start, end): key for key, (path, start, end, _, _) in passages.items()}
    starts = {path: [start for start, _, _ in spans] for path, spans in by_file.items()}
    cases = json.loads(args.queries.read_text(encoding="utf-8"))
    if not cases:
        raise ValueError("At least one query is required")
    expected = []
    for case in cases:
        wanted = {
            key for key, (path, _, _, _, text) in passages.items()
            if ("file" not in case or path.relative_to(workspace).as_posix() == case["file"])
            and any(marker.casefold() in text.casefold() for marker in case["evidence"])
        }
        if not wanted:
            raise ValueError(f"No indexed passage contains expected evidence: {case['query']}")
        expected.append(wanted)
    start = time.perf_counter()
    db.execute("CREATE VIRTUAL TABLE lexical USING fts5(terms, columnsize=1)")
    db.executemany("INSERT INTO lexical(rowid, terms) VALUES (?, ?)", (
        (key, fts_tokens(terms(passage[4]))) for key, passage in passages.items()
    ))
    db.commit()
    build_ms = round((time.perf_counter() - start) * 1000, 2)
    results = []
    for case, wanted in zip(cases, expected):
        vector_json, vector_ms = timed(subprocess.check_output, [
            args.helper.resolve(), args.model.resolve(), "--search", workspace,
            args.index.resolve(), case["query"], str(CANDIDATES),
        ])
        vector = [passage_keys[hit["path"], hit["start"], hit["end"]] for hit in json.loads(vector_json)]
        words = list(dict.fromkeys(terms(case["query"])))
        rg, rg_ms = timed(rg_rank, workspace, words, by_file, starts, args.rg)
        fts, fts_ms = timed(fts_rank, db, words)
        rankings = (vector[:RESULTS], fuse(vector, rg), fuse(vector, fts))
        names = ("vector", "ripgrep+vector", "bm25+vector")
        results.append({
            "query": case["query"],
            "rank": {name: next((i for i, key in enumerate(ids, 1) if key in wanted), None)
                     for name, ids in zip(names, rankings)},
            "top": {name: [{"file": passages[key][0].relative_to(workspace).as_posix(),
                            "line": passages[key][3], "start": passages[key][1]}
                           for key in ids] for name, ids in zip(names, rankings)},
            "ms": {"vector_process": vector_ms, "ripgrep": rg_ms, "bm25": fts_ms},
        })
    summary = {name: {f"top_{n}": sum(1 for r in results if (r["rank"][name] or RESULTS + 1) <= n)
                      for n in (1, 3, 5)} for name in names}
    return {"files": len(by_file), "passages": len(passages), "fts_build_ms": build_ms,
            "fts_bytes": db.execute("PRAGMA page_count").fetchone()[0] *
                         db.execute("PRAGMA page_size").fetchone()[0], "summary": summary,
            "median_ms": {name: statistics.median(r["ms"][name] for r in results)
                          for name in ("vector_process", "ripgrep", "bm25")},
            "queries": results}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("helper", "model", "workspace", "index", "queries"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--rg", default="rg")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="vmd-fts-") as directory:
        with closing(sqlite3.connect(Path(directory) / "lexical.sqlite")) as db:
            report = evaluate(args, db)
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
