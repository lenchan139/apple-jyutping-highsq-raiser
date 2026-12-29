#!/usr/bin/env python3
"""Download rime-cantonese data and build top_chars.tsv & top_words.tsv."""

from collections import defaultdict
from pathlib import Path
import re
import urllib.request

BASE_URL = "https://raw.githubusercontent.com/rime/rime-cantonese/main"
FILES = [
    "essay-cantonese.txt",
    "jyut6ping3.chars.dict.yaml",
    "jyut6ping3.words.dict.yaml",
]
HERE = Path(__file__).resolve().parent


def ensure_file(name: str) -> Path:
    path = HERE / name
    if not path.exists():
        url = f"{BASE_URL}/{name}"
        print(f"Downloading {url} ...")
        urllib.request.urlretrieve(url, path)
    else:
        print(f"Using cached {name}")
    return path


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


def build_top_chars(chars_path: Path, char_freq: dict[str, int], out_path: Path) -> None:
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
        for pinyin, ch, sc in rows:
            f.write(f"{pinyin}\t{ch}\t{sc}\n")
    print(f"Wrote {len(rows)} entries to {out_path.name}")


def build_top_words(
    words_path: Path, word_freq: dict[str, int], out_path: Path, limit: int = 2000
) -> None:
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
        for pinyin, word, freq in rows:
            f.write(f"{pinyin}\t{word}\t{freq}\n")
    print(f"Wrote {len(rows)} entries to {out_path.name}")


def main() -> None:
    essay_path = ensure_file(FILES[0])
    chars_path = ensure_file(FILES[1])
    words_path = ensure_file(FILES[2])

    char_freq, word_freq = load_frequencies(essay_path)
    build_top_chars(chars_path, char_freq, HERE / "top_chars.tsv")
    build_top_words(words_path, word_freq, HERE / "top_words.tsv")


if __name__ == "__main__":
    main()
