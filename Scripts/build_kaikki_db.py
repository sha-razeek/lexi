#!/usr/bin/env python3
"""
Builds compact, fast, offline SQLite dictionaries from Kaikki.org (.jsonl or .jsonl.gz) dumps.

Usage:
    python3 Scripts/build_kaikki_db.py --input Data/raw/kaikki.org-dictionary-Indonesian.jsonl.gz \
        --output Data/dictionaries/id.sqlite --lang-code id --lang-name Indonesian --native-name "Bahasa Indonesia"
"""

import argparse
import datetime
import gzip
import json
import os
import sqlite3
import sys
import time
from typing import Any, Dict, List, Optional, Tuple

POS_RANK = {
    "noun": 1,
    "verb": 2,
    "adj": 3,
    "adv": 4,
    "pron": 5,
    "prep": 6,
    "conj": 7,
    "det": 8,
    "art": 9,
    "intj": 10,
    "num": 11,
    "phrase": 12,
    "proverb": 13,
    "name": 14,
    "contraction": 15,
    "abbrev": 16,
    "prefix": 20,
    "suffix": 21,
    "affix": 22,
    "infix": 23,
    "character": 25,
    "symbol": 26,
    "punct": 27,
}

IGNORED_FORM_TAGS = {
    "table-tags",
    "inflection-template",
    "class",
    "canonical",
    "romanization",
    "error-unknown-tag",
}

IGNORED_SENSE_TAGS = {
    "error-unknown-tag",
    "no-gloss",
    "empty-gloss",
}


def open_jsonl(path: str):
    if path.endswith(".gz"):
        return gzip.open(path, "rt", encoding="utf-8", errors="replace")
    return open(path, "r", encoding="utf-8", errors="replace")


def extract_ipas(obj: Dict[str, Any]) -> List[Dict[str, Any]]:
    sounds = obj.get("sounds")
    if not sounds:
        return []
    seen = set()
    results = []
    for s in sounds:
        ipa = s.get("ipa")
        if not ipa or ipa in seen:
            continue
        seen.add(ipa)
        tags = [t for t in (s.get("tags") or []) if isinstance(t, str) and len(t) <= 32][:3]
        entry: Dict[str, Any] = {"ipa": ipa}
        if tags:
            entry["tags"] = tags
        results.append(entry)
        if len(results) >= 3:
            break
    return results


def extract_word_list(items: Optional[List[Dict[str, Any]]], limit: int = 8) -> List[str]:
    if not items:
        return []
    seen = set()
    out = []
    for item in items:
        w = item.get("word") if isinstance(item, dict) else None
        if not w or not isinstance(w, str):
            continue
        w = w.strip()
        if not w or w.lower() in seen or w.startswith("Template:"):
            continue
        seen.add(w.lower())
        out.append(w)
        if len(out) >= limit:
            break
    return out


def extract_senses(obj: Dict[str, Any]) -> Tuple[List[Dict[str, Any]], bool]:
    raw_senses = obj.get("senses")
    if not raw_senses:
        return [], False

    senses = []
    all_form_of = True

    for s in raw_senses:
        glosses = s.get("glosses") or s.get("raw_glosses") or []
        if not glosses:
            continue
        # Wiktextract stores hierarchical glosses [parent, specific]; use the most specific
        # or combine if short parent + subgloss
        cleaned = [g.strip() for g in glosses if isinstance(g, str) and g.strip()]
        if not cleaned:
            continue
        if len(cleaned) >= 2 and len(cleaned[0]) < 45 and cleaned[0].endswith(":"):
            gloss = f"{cleaned[0]} {cleaned[-1]}"
        else:
            gloss = cleaned[-1]

        tags = [
            t for t in (s.get("tags") or [])
            if isinstance(t, str) and t not in IGNORED_SENSE_TAGS and len(t) <= 28
        ][:5]

        form_of_words = extract_word_list(s.get("form_of") or s.get("alt_of"), limit=3)
        if not form_of_words and "form-of" not in tags:
            all_form_of = False

        examples = []
        for ex in (s.get("examples") or []):
            text = (ex.get("text") or "").strip()
            if not text or len(text) > 260:
                continue
            ex_obj: Dict[str, Any] = {"text": text}
            tr = (ex.get("translation") or ex.get("english") or "").strip()
            if tr and tr != text and len(tr) <= 260:
                ex_obj["translation"] = tr
            examples.append(ex_obj)
            if len(examples) >= 2:
                break

        syns = extract_word_list(s.get("synonyms"), limit=6)
        ants = extract_word_list(s.get("antonyms"), limit=4)

        sense_obj: Dict[str, Any] = {"gloss": gloss}
        if tags:
            sense_obj["tags"] = tags
        if examples:
            sense_obj["examples"] = examples
        if syns:
            sense_obj["synonyms"] = syns
        if ants:
            sense_obj["antonyms"] = ants
        if form_of_words:
            sense_obj["formOf"] = form_of_words

        senses.append(sense_obj)
        if len(senses) >= 18:
            break

    if not senses:
        return [], False
    return senses, all_form_of


def build_database(
    input_path: str,
    output_path: str,
    lang_code: str,
    lang_name: str,
    native_name: str,
    source_url: str,
):
    start = time.time()
    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)
    tmp_path = output_path + ".tmp"
    if os.path.exists(tmp_path):
        os.remove(tmp_path)

    conn = sqlite3.connect(tmp_path)
    cur = conn.cursor()
    cur.execute("PRAGMA journal_mode = OFF")
    cur.execute("PRAGMA synchronous = OFF")
    cur.execute("PRAGMA cache_size = -131072")  # 128 MB cache
    cur.execute("PRAGMA temp_store = MEMORY")
    cur.execute("PRAGMA page_size = 8192")

    cur.executescript(
        """
        CREATE TABLE metadata (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE TABLE entries (
            id INTEGER PRIMARY KEY,
            word TEXT NOT NULL,
            word_lower TEXT NOT NULL,
            pos TEXT NOT NULL,
            rank INTEGER NOT NULL DEFAULT 50,
            payload TEXT NOT NULL
        );

        CREATE TABLE forms (
            form_lower TEXT NOT NULL,
            target_word_lower TEXT NOT NULL,
            tags TEXT
        );
        """
    )

    entry_batch: List[Tuple[str, str, str, int, str]] = []
    form_batch: List[Tuple[str, str, Optional[str]]] = []
    BATCH_SIZE = 10000

    total_lines = 0
    inserted_entries = 0
    inserted_forms = 0
    unique_words = set()
    seen_forms_chunk = set()

    print(f"Building {lang_name} ({lang_code}) dictionary from {input_path}...", flush=True)

    with open_jsonl(input_path) as f:
        for line in f:
            total_lines += 1
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except json.JSONDecodeError:
                continue

            word = (obj.get("word") or "").strip()
            if not word or len(word) > 120:
                continue

            pos = (obj.get("pos") or "other").strip().lower()
            if pos in ("soft-redirect", "hard-redirect"):
                continue

            senses, all_form_of = extract_senses(obj)
            if not senses:
                continue

            word_lower = word.lower()
            unique_words.add(word_lower)

            ipas = extract_ipas(obj)
            etymology = (obj.get("etymology_text") or "").strip()
            if len(etymology) > 420:
                etymology = etymology[:417].rstrip() + "…"

            top_syns = extract_word_list(obj.get("synonyms"), limit=8)
            top_ants = extract_word_list(obj.get("antonyms"), limit=6)

            payload_obj: Dict[str, Any] = {"senses": senses}
            if ipas:
                payload_obj["ipas"] = ipas
            if etymology:
                payload_obj["etymology"] = etymology
            if top_syns:
                payload_obj["synonyms"] = top_syns
            if top_ants:
                payload_obj["antonyms"] = top_ants

            rank = POS_RANK.get(pos, 18)
            if all_form_of:
                rank += 40

            payload_json = json.dumps(payload_obj, ensure_ascii=False, separators=(",", ":"))
            entry_batch.append((word, word_lower, pos, rank, payload_json))
            inserted_entries += 1

            # Index inflected forms -> lemma
            raw_forms = obj.get("forms")
            if raw_forms and not all_form_of:
                for fm in raw_forms:
                    if not isinstance(fm, dict):
                        continue
                    f_text = (fm.get("form") or "").strip()
                    if not f_text or len(f_text) > 64:
                        continue
                    f_tags = fm.get("tags") or []
                    if any(t in IGNORED_FORM_TAGS for t in f_tags):
                        continue
                    f_lower = f_text.lower()
                    if f_lower == word_lower:
                        continue
                    key = (f_lower, word_lower)
                    if key not in seen_forms_chunk:
                        seen_forms_chunk.add(key)
                        tag_str = ", ".join(t for t in f_tags if isinstance(t, str))[:64] or None
                        form_batch.append((f_lower, word_lower, tag_str))
                        inserted_forms += 1

            # Also index explicit form_of links from senses so direct lemma jumps work both ways
            if all_form_of:
                for s in senses:
                    for target in s.get("formOf") or []:
                        t_lower = target.lower()
                        if t_lower != word_lower:
                            key = (word_lower, t_lower)
                            if key not in seen_forms_chunk:
                                seen_forms_chunk.add(key)
                                tag_str = ", ".join(s.get("tags") or [])[:64] or "inflection"
                                form_batch.append((word_lower, t_lower, tag_str))
                                inserted_forms += 1

            if len(entry_batch) >= BATCH_SIZE:
                cur.executemany(
                    "INSERT INTO entries (word, word_lower, pos, rank, payload) VALUES (?, ?, ?, ?, ?)",
                    entry_batch,
                )
                entry_batch.clear()
                if form_batch:
                    cur.executemany(
                        "INSERT INTO forms (form_lower, target_word_lower, tags) VALUES (?, ?, ?)",
                        form_batch,
                    )
                    form_batch.clear()
                if len(seen_forms_chunk) > 250000:
                    seen_forms_chunk.clear()

                if inserted_entries % 100000 == 0:
                    elapsed = time.time() - start
                    print(
                        f"  ... {inserted_entries:,} entries, {inserted_forms:,} forms ({elapsed:.1f}s)",
                        flush=True,
                    )

    if entry_batch:
        cur.executemany(
            "INSERT INTO entries (word, word_lower, pos, rank, payload) VALUES (?, ?, ?, ?, ?)",
            entry_batch,
        )
    if form_batch:
        cur.executemany(
            "INSERT INTO forms (form_lower, target_word_lower, tags) VALUES (?, ?, ?)",
            form_batch,
        )

    print("Deduplicating forms & creating indexes...", flush=True)
    cur.executescript(
        """
        CREATE TABLE forms_dedup (
            form_lower TEXT NOT NULL,
            target_word_lower TEXT NOT NULL,
            tags TEXT
        );
        INSERT INTO forms_dedup (form_lower, target_word_lower, tags)
        SELECT form_lower, target_word_lower, MIN(tags)
        FROM forms
        GROUP BY form_lower, target_word_lower;
        DROP TABLE forms;
        ALTER TABLE forms_dedup RENAME TO forms;

        CREATE INDEX idx_entries_word_lower ON entries(word_lower, rank);
        CREATE INDEX idx_forms_form_lower ON forms(form_lower);
        """
    )

    cur.execute("SELECT COUNT(*) FROM forms")
    final_forms = cur.fetchone()[0]

    metadata = {
        "schema_version": "1",
        "lang_code": lang_code,
        "lang_name": lang_name,
        "native_name": native_name,
        "source": "kaikki.org",
        "source_url": source_url,
        "entry_count": str(inserted_entries),
        "word_count": str(len(unique_words)),
        "form_count": str(final_forms),
        "built_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    }
    cur.executemany(
        "INSERT OR REPLACE INTO metadata (key, value) VALUES (?, ?)",
        list(metadata.items()),
    )

    conn.commit()
    cur.execute("ANALYZE")
    conn.commit()
    conn.close()

    os.replace(tmp_path, output_path)
    size_mb = os.path.getsize(output_path) / (1024 * 1024)
    elapsed = time.time() - start
    print(
        f"Done! Built {output_path} ({size_mb:.1f} MB) — "
        f"{len(unique_words):,} unique words, {inserted_entries:,} entries, {final_forms:,} forms in {elapsed:.1f}s",
        flush=True,
    )


def main():
    parser = argparse.ArgumentParser(description="Build Lexi SQLite dictionary from Kaikki JSONL.")
    parser.add_argument("--input", required=True, help="Path to .jsonl or .jsonl.gz file")
    parser.add_argument("--output", required=True, help="Output .sqlite file path")
    parser.add_argument("--lang-code", required=True, help="ISO language code (e.g. en, id)")
    parser.add_argument("--lang-name", required=True, help="English language name (e.g. Indonesian)")
    parser.add_argument("--native-name", required=True, help="Native language name (e.g. Bahasa Indonesia)")
    parser.add_argument("--source-url", default="", help="Source URL for metadata")
    args = parser.parse_args()

    build_database(
        input_path=args.input,
        output_path=args.output,
        lang_code=args.lang_code,
        lang_name=args.lang_name,
        native_name=args.native_name,
        source_url=args.source_url,
    )


if __name__ == "__main__":
    main()
