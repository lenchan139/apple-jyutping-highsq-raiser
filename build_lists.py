#!/usr/bin/env python3
"""Download rime-cantonese & HK EDB data and build top/edb YAML lists."""

from __future__ import annotations

from collections import defaultdict
from pathlib import Path
import re
import urllib.request

BASE_URL = "https://raw.githubusercontent.com/rime/rime-cantonese/main"
EDB_URL = (
    "https://raw.githubusercontent.com/rime-aca/character_set/master/"
    "%E9%A6%99%E6%B8%AF%E5%B0%8F%E5%AD%B8%E5%AD%B8%E7%BF%92%E5%AD%97%E8%A9%9E%E8%A1%A8.txt"
)
FILES = [
    "essay-cantonese.txt",
    "jyut6ping3.chars.dict.yaml",
    "jyut6ping3.words.dict.yaml",
]
EDB_FILE = "edb_hk_primary.txt"
HERE = Path(__file__).resolve().parent


def ensure_file(name: str, url: str | None = None) -> Path:
    path = HERE / name
    if not path.exists():
        target_url = url or f"{BASE_URL}/{name}"
        print(f"Downloading {target_url} ...")
        urllib.request.urlretrieve(target_url, path)
    else:
        print(f"Using cached {name}")
    return path


def load_edb_set(edb_path: Path) -> tuple[set[str], set[str]]:
    edb_chars: set[str] = set()
    edb_words: set[str] = set()
    with edb_path.open("r", encoding="utf-8") as f:
        for line in f:
            entry = line.strip()
            if not entry or entry.startswith("#"):
                continue
            if len(entry) == 1:
                edb_chars.add(entry)
            elif 2 <= len(entry) <= 4:
                edb_words.add(entry)
    return edb_chars, edb_words


def load_frequencies(essay_path: Path) -> tuple[dict[str, int], dict[str, int]]:
    char_freq: dict[str, int] = {}
    word_freq: dict[str, int] = {}
    with essay_path.open("r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) < 2:
                continue
            entry, freq_s = parts[0], parts[1]
            try:
                freq = int(freq_s)
            except ValueError:
                continue
            if len(entry) == 1:
                if freq > char_freq.get(entry, 0):
                    char_freq[entry] = freq
            elif 2 <= len(entry) <= 4:
                if freq > word_freq.get(entry, 0):
                    word_freq[entry] = freq
    return char_freq, word_freq


def build_top_chars(
    chars_path: Path,
    char_freq: dict[str, int],
    out_path: Path,
    allowed_chars: set[str] | None = None,
) -> list[tuple[str, str, int]]:
    scores: dict[tuple[str, str], float] = defaultdict(float)
    in_body = False
    tone_re = re.compile(r"[1-6]")

    with chars_path.open("r", encoding="utf-8") as f:
        for line in f:
            raw = line.rstrip("\n")
            if not in_body:
                if raw.strip() == "...":
                    in_body = True
                continue
            if not raw or raw.startswith("#"):
                continue
            parts = raw.split("\t")
            if len(parts) < 2:
                continue
            ch, jyut = parts[0], parts[1].strip()
            if len(ch) != 1 or ch not in char_freq:
                continue
            if allowed_chars is not None and ch not in allowed_chars:
                continue
            pinyin = tone_re.sub("", jyut)
            if not (pinyin and pinyin.isascii() and pinyin.isalpha()):
                continue
            mult = 1.0
            if len(parts) >= 3:
                w = parts[2].strip()
                if w.endswith("%"):
                    try:
                        mult = float(w[:-1]) / 100.0
                    except ValueError:
                        mult = 1.0
                elif w:
                    try:
                        mult = float(w)
                    except ValueError:
                        mult = 1.0
            score = char_freq[ch] * mult
            if score > 0:
                scores[(pinyin, ch)] += score

    best_by_pinyin: dict[str, tuple[str, float]] = {}
    for (pinyin, ch), sc in scores.items():
        prev = best_by_pinyin.get(pinyin)
        if prev is None or sc > prev[1]:
            best_by_pinyin[pinyin] = (ch, sc)

    rows = sorted(
        ((pinyin, ch, int(sc)) for pinyin, (ch, sc) in best_by_pinyin.items()),
        key=lambda x: x[2],
        reverse=True,
    )
    with out_path.open("w", encoding="utf-8") as f:
        f.write("# 格式：<粵拼>: <目標字詞>  # 詞頻（可自由增刪或調整順序）\n")
        for pinyin, ch, sc in rows:
            f.write(f"{pinyin}: {ch}  # {sc}\n")
    print(f"Wrote {len(rows)} entries to {out_path.name}")
    return rows


def build_top_words(
    words_path: Path,
    word_freq: dict[str, int],
    out_path: Path,
    limit: int = 2000,
    allowed_words: set[str] | None = None,
    allowed_chars: set[str] | None = None,
) -> list[tuple[str, str, int]]:
    best_by_pinyin: dict[str, tuple[str, int]] = {}
    in_body = False
    tone_space_re = re.compile(r"[1-6\s]+")

    with words_path.open("r", encoding="utf-8") as f:
        for line in f:
            raw = line.rstrip("\n")
            if not in_body:
                if raw.strip() == "...":
                    in_body = True
                continue
            if not raw or raw.startswith("#"):
                continue
            parts = raw.split("\t")
            if len(parts) < 2:
                continue
            word, jyut = parts[0], parts[1].strip()
            if allowed_words is not None and word not in allowed_words:
                continue
            if allowed_chars is not None and not all(c in allowed_chars for c in word):
                continue
            freq = word_freq.get(word)
            if freq is None:
                continue
            pinyin = tone_space_re.sub("", jyut)
            if not (pinyin and pinyin.isascii() and pinyin.isalpha()):
                continue
            prev = best_by_pinyin.get(pinyin)
            if prev is None or freq > prev[1]:
                best_by_pinyin[pinyin] = (word, freq)

    rows = sorted(
        ((pinyin, word, freq) for pinyin, (word, freq) in best_by_pinyin.items()),
        key=lambda x: x[2],
        reverse=True,
    )[:limit]
    with out_path.open("w", encoding="utf-8") as f:
        f.write("# 格式：<粵拼>: <目標字詞>  # 詞頻（可自由增刪或調整順序）\n")
        for pinyin, word, freq in rows:
            f.write(f"{pinyin}: {word}  # {freq}\n")
    print(f"Wrote {len(rows)} entries to {out_path.name}")
    return rows


def main() -> None:
    essay_path = ensure_file(FILES[0])
    chars_path = ensure_file(FILES[1])
    words_path = ensure_file(FILES[2])
    edb_path = ensure_file(EDB_FILE, EDB_URL)

    char_freq, word_freq = load_frequencies(essay_path)
    edb_chars, edb_words_set = load_edb_set(edb_path)
    print(f"Loaded EDB set: {len(edb_chars)} chars, {len(edb_words_set)} words")

    build_top_chars(chars_path, char_freq, HERE / "top_chars.yaml")
    build_top_words(words_path, word_freq, HERE / "top_words.yaml")

    build_top_chars(
        chars_path, char_freq, HERE / "edb_chars.yaml", allowed_chars=edb_chars
    )
    if edb_words_set:
        build_top_words(
            words_path, word_freq, HERE / "edb_words.yaml", allowed_words=edb_words_set
        )
    else:
        build_top_words(
            words_path, word_freq, HERE / "edb_words.yaml", allowed_chars=edb_chars
        )


if __name__ == "__main__":
    main()
