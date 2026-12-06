#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RAW_DIR="$ROOT_DIR/Data/raw"
DICT_DIR="$ROOT_DIR/Data/dictionaries"

mkdir -p "$RAW_DIR" "$DICT_DIR"

echo "==> Downloading Indonesian Kaikki dictionary..."
curl -fL -C - \
    -o "$RAW_DIR/kaikki.org-dictionary-Indonesian.jsonl.gz" \
    "https://kaikki.org/dictionary/Indonesian/kaikki.org-dictionary-Indonesian.jsonl.gz"

echo "==> Building Indonesian offline SQLite database..."
python3 "$ROOT_DIR/Scripts/build_kaikki_db.py" \
    --input "$RAW_DIR/kaikki.org-dictionary-Indonesian.jsonl.gz" \
    --output "$DICT_DIR/id.sqlite" \
    --lang-code id \
    --lang-name Indonesian \
    --native-name "Bahasa Indonesia" \
    --source-url "https://kaikki.org/dictionary/Indonesian/kaikki.org-dictionary-Indonesian.jsonl.gz"

echo "==> Downloading English Kaikki dictionary (~510 MB)..."
curl -fL -C - \
    -o "$RAW_DIR/kaikki.org-dictionary-English.jsonl.gz" \
    "https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl.gz"

echo "==> Building English offline SQLite database..."
python3 "$ROOT_DIR/Scripts/build_kaikki_db.py" \
    --input "$RAW_DIR/kaikki.org-dictionary-English.jsonl.gz" \
    --output "$DICT_DIR/en.sqlite" \
    --lang-code en \
    --lang-name English \
    --native-name English \
    --source-url "https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl.gz"

echo "==> Done! Offline dictionaries ready in $DICT_DIR"
