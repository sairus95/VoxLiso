#!/usr/bin/env python3
"""Base de départ du modèle de langue de VoxLiso (suites de 2 et 3 mots).

Source : listes « Google Books n-gram frequency » d'orgtre
(https://github.com/orgtre/google-books-ngram-frequency, CC BY 3.0), tirées du
Google Books Ngram Corpus v3. Pour l'anglais : la variante « fiction », plus
proche des dialogues. Pas de liste pour le portugais ni les autres langues.

    git clone --depth 1 https://github.com/orgtre/google-books-ngram-frequency /tmp/gb
    python3 tool/lm/build_base_lm.py /tmp/gb/ngrams assets/lm

Sortie : assets/lm/<langue>.txt.gz, une suite par ligne : « mot mot<TAB>force »
ou « mot mot mot<TAB>force », force de 1 à 3 (3 = les plus fréquentes). Les
mots sont en minuscules, apostrophes recollées (« d'un », « i'm ») ; l'application
les simplifie elle-même (normalizeForCompare) au chargement.
"""
import csv
import gzip
import re
import sys
from collections import Counter
from pathlib import Path

LANGS = {'fr': 'french', 'en': 'english-fiction', 'de': 'german', 'es': 'spanish', 'it': 'italian'}
MAX_PAIRS = 20000
MAX_TRIPLES = 12000
WORD = re.compile(r"^[^\W\d_]+(?:['’-][^\W\d_]+)*['’]?$")


def tokens(ngram: str) -> list[str] | None:
    """Mots d'une suite, apostrophes recollées ; None si autre chose que des mots."""
    raw = ngram.strip().lower().replace('’', "'").split()
    out: list[str] = []
    glue = False
    for t in raw:
        if t.startswith("'") and out and t != "'":  # « i 'm », « do n't » -> « i'm », « don't »
            out[-1] += t
        elif t == "n't" and out:
            out[-1] += t
        elif glue and out:  # « d' un » -> « d'un »
            out[-1] += t
        else:
            out.append(t)
        glue = t.endswith("'") and len(t) > 1
    if glue:
        return None  # suite coupée après une élision
    if not out or any(not WORD.match(t) for t in out):
        return None
    return out


def build(src: Path, name: str) -> tuple[Counter, Counter]:
    pairs: Counter = Counter()
    triples: Counter = Counter()
    for n in (2, 3, 4, 5):
        path = src / f'{n}grams_{name}.csv'
        if not path.exists():
            continue
        with path.open(encoding='utf-8') as f:
            for row in csv.DictReader(f):
                words = tokens(row['ngram'])
                if not words:
                    continue
                freq = int(row['freq'])
                for i in range(len(words) - 1):
                    pairs[(words[i], words[i + 1])] += freq
                for i in range(len(words) - 2):
                    triples[(words[i], words[i + 1], words[i + 2])] += freq
    return pairs, triples


def strengths(items: list) -> list[tuple]:
    """Force 3 pour les 10 % les plus fréquentes, 2 pour les 30 % suivantes, sinon 1."""
    n = len(items)
    out = []
    for i, (key, _) in enumerate(items):
        s = 3 if i < n * 0.10 else 2 if i < n * 0.40 else 1
        out.append((key, s))
    return out


def main() -> None:
    src, dst = Path(sys.argv[1]), Path(sys.argv[2])
    dst.mkdir(parents=True, exist_ok=True)
    for lang, name in LANGS.items():
        pairs, triples = build(src, name)
        lines = []
        for key, s in strengths(pairs.most_common(MAX_PAIRS)):
            lines.append(f"{' '.join(key)}\t{s}")
        for key, s in strengths(triples.most_common(MAX_TRIPLES)):
            lines.append(f"{' '.join(key)}\t{s}")
        data = ('\n'.join(lines) + '\n').encode('utf-8')
        with open(dst / f'{lang}.txt.gz', 'wb') as raw, \
                gzip.GzipFile(fileobj=raw, mode='wb', mtime=0, filename='') as f:
            f.write(data)
        print(f'{lang}: {min(len(pairs), MAX_PAIRS)} suites de 2 mots, '
              f'{min(len(triples), MAX_TRIPLES)} suites de 3 mots')


if __name__ == '__main__':
    main()
