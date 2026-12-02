#!/usr/bin/env python3
"""Banc d'essai de l'IA : historique, courbe et alertes (compilation GitHub).

    python3 tool/bench/report.py build/benchmark.json benchmark/history.csv \\
        benchmark/courbe.svg --version 1.1.020 --summary "$GITHUB_STEP_SUMMARY" \\
        --notes build/benchmark-notes.txt [--errors benchmark/erreurs.md] [--save]

Lit le résultat du banc d'essai (test/benchmark_test.dart), écrit un tableau
dans le résumé de la compilation, une ligne pour les notes de la version, et
une alerte (« ::warning:: ») si une note moyenne recule de plus de 1 point
par rapport à la version précédente. Avec --save : ajoute la version à
l'historique (benchmark/history.csv) et redessine la courbe (benchmark/courbe.svg).

Diagnostic (02/12/2026) : les mots encore faux, rangés par type de dégât fait
par la caméra, avec des exemples ; dans le résumé et, avec --errors, dans
benchmark/erreurs.md.
"""
import argparse
import csv
import json
import os
from datetime import datetime, timezone

SITUATIONS = ['off', 'base', 'film1', 'film10']
LABELS = {
    'off': 'IA coupée',
    'base': 'base de départ',
    'film1': 'après 1 film',
    'film10': 'après 10 films',
}
COLORS = {'off': '#888780', 'base': '#378ADD', 'film1': '#1D9E75', 'film10': '#D85A30'}
DROP = 1.0  # points
KINDS = ['lettres confondues', 'accent perdu', 'lettre perdue', 'lettre en trop',
         'mot coupé', 'mots collés', 'aucun dégât']
LANG_NAMES = {'fr': 'français', 'en': 'anglais', 'de': 'allemand', 'es': 'espagnol',
              'it': 'italien', 'pt': 'portugais'}


def fmt(v: float) -> str:
    return f'{v:.1f}'.replace('.', ',')


def read_history(path: str) -> list[dict]:
    if not os.path.exists(path):
        return []
    with open(path, encoding='utf-8') as f:
        return list(csv.DictReader(f))


def write_history(path: str, rows: list[dict], langs: list[str]) -> None:
    fields = ['version', 'date'] + SITUATIONS + [f'{l}_film10' for l in langs]
    with open(path, 'w', encoding='utf-8', newline='') as f:
        w = csv.DictWriter(f, fieldnames=fields, extrasaction='ignore')
        w.writeheader()
        for r in rows:
            w.writerow(r)


def svg(rows: list[dict]) -> str:
    rows = rows[-40:]
    W, H, L, R, T, B = 680, 360, 56, 20, 30, 70
    vals = [float(r[s]) for r in rows for s in SITUATIONS if r.get(s)]
    lo = max(0, min(vals + [100]) - 5) if vals else 60
    lo = (int(lo) // 5) * 5
    hi = 100
    def x(i: int) -> float:
        return L + (W - L - R) * (i / max(1, len(rows) - 1))
    def y(v: float) -> float:
        return T + (H - T - B) * (hi - v) / max(1, hi - lo)
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" '
           'font-family="sans-serif" font-size="12" role="img">',
           '<title>Banc d\'essai de l\'IA de VoxLiso : pourcentage de mots justes par version</title>',
           f'<rect width="{W}" height="{H}" fill="white"/>',
           f'<text x="{L}" y="18" font-size="14" font-weight="bold">Mots justes (%) par version</text>']
    v = lo
    while v <= hi:
        out.append(f'<line x1="{L}" y1="{y(v):.1f}" x2="{W - R}" y2="{y(v):.1f}" stroke="#e5e5e5"/>')
        out.append(f'<text x="{L - 8}" y="{y(v) + 4:.1f}" text-anchor="end" fill="#555">{v}</text>')
        v += 5
    step = max(1, len(rows) // 8)
    for i, r in enumerate(rows):
        if i % step == 0 or i == len(rows) - 1:
            out.append(f'<text x="{x(i):.1f}" y="{H - B + 16}" text-anchor="middle" fill="#555">{r["version"]}</text>')
    for s in SITUATIONS:
        pts = [(x(i), y(float(r[s]))) for i, r in enumerate(rows) if r.get(s)]
        if not pts:
            continue
        if len(pts) > 1:
            out.append('<polyline fill="none" stroke="{}" stroke-width="2" points="{}"/>'.format(
                COLORS[s], ' '.join(f'{a:.1f},{b:.1f}' for a, b in pts)))
        for a, b in pts:
            out.append(f'<circle cx="{a:.1f}" cy="{b:.1f}" r="3" fill="{COLORS[s]}"/>')
    lx = L
    for s in SITUATIONS:
        out.append(f'<rect x="{lx}" y="{H - 24}" width="12" height="12" fill="{COLORS[s]}"/>')
        out.append(f'<text x="{lx + 16}" y="{H - 14}">{LABELS[s]}</text>')
        lx += 150
    out.append('</svg>')
    return '\n'.join(out) + '\n'


def _total(table: dict, kind: str) -> int:
    return sum(v.get(kind, 0) for v in table.values())


def diagnosis(res: dict, langs: list[str]) -> list[str]:
    """Tableau des mots encore faux par type de dégât (markdown)."""
    diag = res.get('diagnosis')
    if not diag or 'off' not in diag or 'film10' not in diag:
        return []
    off, f10 = diag['off'], diag['film10']
    lines = ['## Mots encore faux, par type de dégât', '',
             'Chaque mot abîmé par la caméra (dans au moins une lecture) est rangé selon son dégât ; '
             '« aucun dégât » : mot lu juste mais abîmé par la correction.', '',
             '| Dégât | Mots abîmés | Encore faux, IA coupée | Encore faux, après 10 films | '
             'Réparés après 10 films | dont une lecture était juste |',
             '|---|---|---|---|---|---|']
    wrong10 = {k: _total(f10['wrong'], k) for k in KINDS}
    for k in KINDS:
        dmg = _total(f10['damaged'], k)
        w0, w10 = _total(off['wrong'], k), wrong10[k]
        clean = _total(f10['wrongWithClean'], k)
        repaired = f'{fmt(100 * (dmg - w10) / dmg)} %' if dmg else '—'
        lines.append(f'| {k} | {dmg if k != "aucun dégât" else "—"} | {w0} | {w10} | {repaired} | '
                     f'{clean if k != "aucun dégât" else "—"} |')
    total0 = sum(_total(off['wrong'], k) for k in KINDS)
    total10 = sum(wrong10.values())
    lines.append(f'| **total** | {sum(_total(f10["damaged"], k) for k in KINDS[:-1])} | **{total0}** | '
                 f'**{total10}** | | {sum(_total(f10["wrongWithClean"], k) for k in KINDS[:-1])} |')
    if total10:
        ranked = sorted(KINDS, key=lambda k: -wrong10[k])
        top = [k for k in ranked if wrong10[k]][:3]
        lines += ['', 'Principales sources d\'erreurs après 10 films : ' + ', '.join(
            f'**{k}** ({fmt(100 * wrong10[k] / total10)} %)' for k in top) + '.']
    lines += ['', '### Après 10 films, par langue', '',
              '| Dégât | ' + ' | '.join(LANG_NAMES.get(l, l) for l in langs) + ' |',
              '|---|' + '---|' * len(langs)]
    for k in KINDS:
        lines.append(f'| {k} | ' + ' | '.join(str(f10['wrong'].get(l, {}).get(k, 0)) for l in langs) + ' |')
    lines += ['', '### Exemples (après 10 films)', '']
    examples = f10.get('examples', {})
    for k in KINDS:
        ex = [(l, e) for l in langs for e in examples.get(l, []) if e['kind'] == k][:8]
        if not ex:
            continue
        lines.append(f'- **{k}** : ' + ' ; '.join(
            f'{l} « {e["ref"]} » lu « {e["read"]} » → dit « {e["said"] or "(rien)"} »' for l, e in ex) + '.')
    return lines


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument('result')
    p.add_argument('history')
    p.add_argument('svg')
    p.add_argument('--version', default='')
    p.add_argument('--summary')
    p.add_argument('--notes')
    p.add_argument('--errors')
    p.add_argument('--save', action='store_true')
    a = p.parse_args()

    with open(a.result, encoding='utf-8') as f:
        res = json.load(f)
    langs = list(res['languages'].keys())
    mean = res['mean']
    history = read_history(a.history)
    prev = history[-1] if history else None

    lines = ['## Banc d\'essai de l\'IA (% de mots justes)', '',
             '| Langue | ' + ' | '.join(LABELS[s] for s in SITUATIONS) + ' |',
             '|---|' + '---|' * len(SITUATIONS)]
    for l in langs:
        lines.append(f'| {l} | ' + ' | '.join(fmt(res['languages'][l][s]) for s in SITUATIONS) + ' |')
    lines.append('| **moyenne** | ' + ' | '.join(f'**{fmt(mean[s])}**' for s in SITUATIONS) + ' |')
    warnings = []
    if prev:
        lines.append('')
        diffs = []
        for s in SITUATIONS:
            if not prev.get(s):
                continue
            d = mean[s] - float(prev[s])
            diffs.append(f'{LABELS[s]} {"+" if d >= 0 else ""}{fmt(d)}')
            if d < -DROP:
                warnings.append(f'Banc d\'essai : « {LABELS[s]} » recule de {fmt(-d)} point(s) '
                                f'par rapport à la {prev["version"]} ({fmt(float(prev[s]))} → {fmt(mean[s])}).')
        lines.append(f'Par rapport à la {prev["version"]} : ' + ', '.join(diffs) + '.')
    diag = diagnosis(res, langs)
    text = '\n'.join(lines + ([''] + diag if diag else [])) + '\n'
    print(text)
    for w in warnings:
        print(f'::warning::{w}')
    if a.summary:
        with open(a.summary, 'a', encoding='utf-8') as f:
            f.write(text)
    if a.notes:
        with open(a.notes, 'w', encoding='utf-8') as f:
            f.write(f'Banc d\'essai de l\'IA : {fmt(mean["film10"])} % de mots justes après 10 films '
                    f'({fmt(mean["off"])} % IA coupée, {fmt(mean["base"])} % avec la base de départ, '
                    f'{fmt(mean["film1"])} % après 1 film).')
    if a.errors and diag:
        os.makedirs(os.path.dirname(a.errors) or '.', exist_ok=True)
        with open(a.errors, 'w', encoding='utf-8') as f:
            f.write(f'# Banc d\'essai de l\'IA : erreurs restantes (version {a.version or res.get("version", "")})\n\n'
                    + '\n'.join(diag) + '\n')
    if a.save:
        row = {'version': a.version or res.get('version', ''),
               'date': datetime.now(timezone.utc).strftime('%Y-%m-%d'),
               **{s: f'{mean[s]:.2f}' for s in SITUATIONS},
               **{f'{l}_film10': f'{res["languages"][l]["film10"]:.2f}' for l in langs}}
        history = [r for r in history if r.get('version') != row['version']] + [row]
        os.makedirs(os.path.dirname(a.history) or '.', exist_ok=True)
        write_history(a.history, history, langs)
        with open(a.svg, 'w', encoding='utf-8') as f:
            f.write(svg(history))


if __name__ == '__main__':
    main()
