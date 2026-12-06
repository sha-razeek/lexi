#!/usr/bin/env python3
"""Quick sanity & latency test for Lexi offline SQLite dictionaries."""
import json
import os
import sqlite3
import sys
import time

DICT_DIR = "/Volumes/Media/Code/MacApps/Dictionary/Data/dictionaries"

TEST_QUERIES = {
    "id": ["gratis", "makan", "cat", "mengecat", "selamat", "buku"],
    "en": ["ephemeral", "serendipity", "running", "cat", "ubiquitous", "went"],
}

def test_db(code: str, words):
    path = os.path.join(DICT_DIR, f"{code}.sqlite")
    if not os.path.exists(path):
        print(f"[{code}] NOT FOUND: {path}")
        return False
    conn = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    cur = conn.cursor()
    meta = dict(cur.execute("SELECT key, value FROM metadata").fetchall())
    size_mb = os.path.getsize(path) / (1024 * 1024)
    print(f"\n=== {meta.get('lang_name')} ({code}) — {size_mb:.1f} MB | {meta.get('word_count')} words | {meta.get('entry_count')} entries | {meta.get('form_count')} forms ===")
    ok = True
    for w in words:
        t0 = time.perf_counter()
        rows = cur.execute(
            "SELECT word, pos, rank, payload FROM entries WHERE word_lower = ? ORDER BY rank ASC LIMIT 3",
            (w.lower(),),
        ).fetchall()
        lemma = None
        if not rows or all(r[2] >= 40 for r in rows):
            f = cur.execute(
                "SELECT target_word_lower, tags FROM forms WHERE form_lower = ? LIMIT 1",
                (w.lower(),),
            ).fetchone()
            if f:
                lemma = f
                rows = cur.execute(
                    "SELECT word, pos, rank, payload FROM entries WHERE word_lower = ? ORDER BY rank ASC LIMIT 3",
                    (f[0],),
                ).fetchall()
        dt_ms = (time.perf_counter() - t0) * 1000
        if not rows:
            print(f"  MISS '{w}' ({dt_ms:.2f} ms)")
            ok = False
        else:
            payload = json.loads(rows[0][3])
            gloss = payload["senses"][0]["gloss"]
            lemma_str = f" (form of {lemma[0]}: {lemma[1]})" if lemma else ""
            print(f"  OK   '{w}' -> {rows[0][0]} [{rows[0][1]}]{lemma_str}: {gloss[:80]} ({dt_ms:.2f} ms)")
    conn.close()
    return ok

if __name__ == "__main__":
    all_ok = True
    for code, words in TEST_QUERIES.items():
        if os.path.exists(os.path.join(DICT_DIR, f"{code}.sqlite")):
            all_ok &= test_db(code, words)
    sys.exit(0 if all_ok else 1)
