#!/usr/bin/env python3
"""Build the small offline dictionary that ships inside Fic Tracker.

The data comes from Open English WordNet 2025 (CC BY 4.0). The app only keeps
the words people read most often, so the file stays small. Nothing is sent
anywhere: the file is an asset of the app.

Usage:
  python3 tool/build_dictionary.py \
      --oewn /tmp/oewn \
      --words /tmp/20k.txt \
      --out assets/dictionary/en.json

Download the two inputs first:
  - https://en-word.net/downloads/english-wordnet-2025-json.zip (unzip it)
  - https://raw.githubusercontent.com/first20hours/google-10000-english/master/20k.txt

Credit is shown in the app (About, third-party notices) and in
THIRD_PARTY_NOTICES.md. Keep both when you rebuild the file.
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import sys

MAX_SENSES = 3
MAX_EXAMPLES = 1

PART_OF_SPEECH = {
    "n": "noun",
    "v": "verb",
    "a": "adjective",
    "s": "adjective",
    "r": "adverb",
}


def load_synsets(folder: str) -> dict:
    """Every synset id -> its definitions, examples and part of speech."""
    synsets = {}
    for path in glob.glob(os.path.join(folder, "*.json")):
        name = os.path.basename(path)
        if name.startswith("entries-") or name == "frames.json":
            continue
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
        if not isinstance(data, dict):
            continue
        for synset_id, value in data.items():
            if not isinstance(value, dict):
                continue
            definitions = [
                text.strip()
                for text in value.get("definition", [])
                if isinstance(text, str) and text.strip()
            ]
            if not definitions:
                continue
            synsets[synset_id] = {
                "pos": PART_OF_SPEECH.get(value.get("partOfSpeech", ""), ""),
                "definitions": definitions,
                "examples": [
                    text.strip()
                    for text in value.get("example", [])
                    if isinstance(text, str) and text.strip()
                ][:MAX_EXAMPLES],
            }
    return synsets


def load_entries(folder: str) -> dict:
    """Every written word -> the synset ids of its senses."""
    entries = {}
    for path in glob.glob(os.path.join(folder, "entries-*.json")):
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
        if not isinstance(data, dict):
            continue
        for word, value in data.items():
            if not isinstance(value, dict):
                continue
            # An entry is grouped by part of speech: {"a": {"sense": [...]}}.
            ids = []
            for part in value.values():
                if not isinstance(part, dict):
                    continue
                for sense in part.get("sense") or []:
                    if isinstance(sense, dict) and sense.get("synset"):
                        ids.append(sense["synset"])
            if ids:
                entries[word.lower()] = ids
    return entries


def build(oewn: str, words_path: str) -> dict:
    synsets = load_synsets(oewn)
    entries = load_entries(oewn)
    with open(words_path, encoding="utf-8") as handle:
        words = [line.strip().lower() for line in handle if line.strip()]

    out = {}
    for word in words:
        ids = entries.get(word)
        if not ids:
            continue
        senses = []
        used = set()
        for synset_id in ids:
            if len(senses) >= MAX_SENSES:
                break
            synset = synsets.get(synset_id)
            if synset is None or synset_id in used:
                continue
            used.add(synset_id)
            senses.append(
                {
                    "p": synset["pos"],
                    "d": synset["definitions"][:2],
                    "e": synset["examples"],
                }
            )
        if senses:
            out[word] = senses
    return out


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--oewn", required=True, help="unzipped OEWN folder")
    parser.add_argument("--words", required=True, help="one word per line")
    parser.add_argument("--out", required=True, help="JSON file to write")
    args = parser.parse_args()

    words = build(args.oewn, args.words)
    payload = {
        "version": 1,
        "source": "Open English WordNet 2025",
        "license": "CC BY 4.0",
        "credit": "Definitions from Open English WordNet 2025 "
        "(https://en-word.net), CC BY 4.0.",
        "words": words,
    }
    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False, separators=(",", ":"))
    print(f"{len(words)} words -> {args.out} "
          f"({os.path.getsize(args.out) / 1024 / 1024:.1f} MB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
