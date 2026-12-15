"""Write a reference's beat grid from a tab's fitted bar starts.

usage (from the repo root):
    python benchmark/tools/make_reference/grid_from_timing.py <id> --timing benchmark/audio/tabs/<id>.timing.json \
        --beats-per-bar 3 --bpm 108

`from_tab.py` fits every tab bar to the audio and saves the bar start times in <id>.timing.json. This puts a beat grid on
those bars: `beats` splits each bar into --beats-per-bar equal parts and `downbeats` are the bar starts. It sets `bpm` and
`beatsPerBar` in the reference and leaves everything else alone. The grid follows the tab's bars as fitted to the audio's
note onsets, so it is not the pipeline's guess; its start is still not checked by ear. The last bar is as long as the one
before it. Bar 1 is never placed before 0 s. Beats after the reference's duration are dropped.
"""
import argparse
import json
from pathlib import Path

BENCHMARK = Path(__file__).resolve().parents[2]


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('id')
    ap.add_argument('--timing', required=True)
    ap.add_argument('--beats-per-bar', type=int, required=True)
    ap.add_argument('--bpm', type=float, required=True)
    ap.add_argument('--out', help='write here instead of over the reference')
    args = ap.parse_args()

    ref_path = BENCHMARK / 'references' / f'{args.id}.json'
    ref = json.load(open(ref_path))
    bar_starts = json.load(open(args.timing))['bar_starts']
    starts = [bar_starts[k] for k in sorted(bar_starts, key=int)]
    starts.append(starts[-1] + (starts[-1] - starts[-2]))
    starts[0] = max(starts[0], 0.0)  # a recording that starts a few ms into the first note
    beats, downbeats = [], []
    for a, b in zip(starts, starts[1:]):
        for i in range(args.beats_per_bar):
            t = a + (b - a) * i / args.beats_per_bar
            if 0 <= t < ref['duration']:
                beats.append(round(t, 3))
        if 0 <= a < ref['duration']:
            downbeats.append(round(a, 3))
    ref['beats'] = beats
    ref['downbeats'] = downbeats
    ref['bpm'] = args.bpm
    ref['beatsPerBar'] = args.beats_per_bar
    out_path = Path(args.out) if args.out else ref_path
    with open(out_path, 'w') as fh:
        json.dump(ref, fh, indent=2)
        fh.write('\n')
    print('wrote', out_path, len(beats), 'beats', len(downbeats), 'downbeats')


if __name__ == '__main__':
    main()
