# String and fret: what the assigner can do with perfect notes, 2026-12-26

- Detected notes: local run, not committed. `dev` at `d9e8d90`, all 8 songs
- Tuning and shift are read from the references, so this is a ceiling, not a pipeline score

## What it says

- **How much is the assigner's own.** Given perfect notes and the true tuning, 29% of guitar positions and 32% of bass positions still differ from the
  reference. Without the tuning it is 52% and 45%, so the tuning accounts for 23 points on the guitar and 13 on the bass. The assigner's own share is the larger
  one over all songs; the tuning is most of it on the two songs that are not in standard tuning.
- **What one shift per song recovers.** On today's detected notes, exact guitar positions go from 36.6% to 40.8% and bass from 55.7% to 60.2%. On perfect
  notes, 48.1% to 65.3% and 55.3% to 67.8%.
- **What each string's own tuning recovers.** On today's notes, guitar 36.6% to 49.4%; bass the same 60.2%. A shift is enough for Bleed The Freak (a half step
  down) and not for La Jolla (35.2% to 39.6% with a shift, 79.8% with its tuning), which is not a shifted standard tuning.
- **Where the assigner differs with the right tuning.** On the guitar mostly Maple Syrup (56.9%) and What You Know (46.8%): the pitches are right and the
  reference plays them in other places. On the bass it is most of all With Rob as My Witness (31.4%), whose positions are a choice made for the reference, not
  a published tab.
- **Wrong and missing notes hurt placing too.** With the true tuning, exact guitar positions are 70.8% on perfect notes and 49.4% on today's matched notes.
  Scored on those same matched notes only, the run on perfect notes gets 60.8% (worked out separately; the tool does not print it), so about half of that gap is the notes around them and half is a different set of notes.

The shift is the most common fret offset on perfect notes. For La Jolla that is -2; on detected notes (#202) its offset is 0, tied with -2.

## Given the reference's own notes

Each cell is string / fret / both, of all the reference's notes.

| Song | Part | True tuning, thickest first | Shift | Standard tuning | Shifted | True tuning |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| Know Your Name | guitar | standard | 0 | 99.4% / 99.4% / 99.4% | 99.4% / 99.4% / 99.4% | 99.4% / 99.4% / 99.4% |
| Know Your Name | bass | standard | 0 | 90.1% / 90.1% / 90.1% | 90.1% / 90.1% / 90.1% | 90.1% / 90.1% / 90.1% |
| With Rob as My Witness | bass | standard | 0 | 31.4% / 31.4% / 31.4% | 31.4% / 31.4% / 31.4% | 31.4% / 31.4% / 31.4% |
| Maple Syrup | guitar | standard | 0 | 56.9% / 56.9% / 56.9% | 56.9% / 56.9% / 56.9% | 56.9% / 56.9% / 56.9% |
| Maple Syrup | bass | standard | 0 | 89.4% / 89.4% / 89.4% | 89.4% / 89.4% / 89.4% | 89.4% / 89.4% / 89.4% |
| Earth Angel | bass | standard | 0 | 61.9% / 61.9% / 61.9% | 61.9% / 61.9% / 61.9% | 61.9% / 61.9% / 61.9% |
| My Girl | guitar | standard | 0 | 73.8% / 73.8% / 73.8% | 73.8% / 73.8% / 73.8% | 73.8% / 73.8% / 73.8% |
| My Girl | bass | standard | 0 | 83.4% / 83.4% / 83.4% | 83.4% / 83.4% / 83.4% | 83.4% / 83.4% / 83.4% |
| La Jolla | guitar | F A C G C E | -2 | 82.9% / 27.1% / 27.1% | 95.5% / 55.0% / 55.0% | 99.0% / 99.0% / 99.0% |
| Bleed The Freak | guitar | D# G# C# F# A# D# | -1 | 71.0% / 0.0% / 0.0% | 78.7% / 78.7% / 78.7% | 78.7% / 78.7% / 78.7% |
| Bleed The Freak | bass | D# G# C# F# | -1 | 55.0% / 0.0% / 0.0% | 78.9% / 78.9% / 78.9% | 78.9% / 78.9% / 78.9% |
| What You Know | guitar | standard | 0 | 46.8% / 46.8% / 46.8% | 46.8% / 46.8% / 46.8% | 46.8% / 46.8% / 46.8% |
| What You Know | bass | standard | 0 | 79.2% / 79.2% / 79.2% | 79.2% / 79.2% / 79.2% | 79.2% / 79.2% / 79.2% |
| **All: uploads** | guitar |  |  | 56.0% / 36.6% / 36.6% | 58.1% / 58.1% / 58.1% | 58.1% / 58.1% / 58.1% |
| **All: mic recordings** | guitar |  |  | 87.8% / 68.7% / 68.7% | 92.1% / 78.2% / 78.2% | 93.3% / 93.3% / 93.3% |
| **All: all songs** | guitar |  |  | 67.4% / 48.1% / 48.1% | 70.3% / 65.3% / 65.3% | 70.8% / 70.8% / 70.8% |
| **All: uploads** | bass |  |  | 71.8% / 51.3% / 51.3% | 80.7% / 80.7% / 80.7% | 80.7% / 80.7% / 80.7% |
| **All: mic recordings** | bass |  |  | 58.3% / 58.3% / 58.3% | 58.3% / 58.3% / 58.3% | 58.3% / 58.3% / 58.3% |
| **All: all songs** | bass |  |  | 64.0% / 55.3% / 55.3% | 67.8% / 67.8% / 67.8% | 67.8% / 67.8% / 67.8% |

## Today's detected notes against the ceiling

String and fret both right, and near position (#202): at most 4 frets from the reference, on any string.

| Song | Part | Detected, standard tuning (today) | Detected, shifted | Detected, true tuning | Perfect notes, standard | Perfect notes, true tuning |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | guitar | 92.7% / 94.8% | 92.7% / 94.8% | 92.7% / 94.8% | 99.4% / 99.6% | 99.4% / 99.6% |
| Know Your Name | bass | 100.0% / 100.0% | 100.0% / 100.0% | 100.0% / 100.0% | 90.1% / 90.1% | 90.1% / 90.1% |
| With Rob as My Witness | bass | 33.8% / 33.8% | 33.8% / 33.8% | 33.8% / 33.8% | 31.4% / 31.4% | 31.4% / 31.4% |
| Maple Syrup | guitar | 33.6% / 50.1% | 33.6% / 50.1% | 33.6% / 50.1% | 56.9% / 66.2% | 56.9% / 66.2% |
| Maple Syrup | bass | 96.8% / 96.8% | 96.8% / 96.8% | 96.8% / 96.8% | 89.4% / 89.4% | 89.4% / 89.4% |
| Earth Angel | bass | 72.6% / 72.6% | 72.6% / 72.6% | 72.6% / 72.6% | 61.9% / 61.9% | 61.9% / 61.9% |
| My Girl | guitar | 51.0% / 66.0% | 51.0% / 66.0% | 51.0% / 66.0% | 73.8% / 78.7% | 73.8% / 78.7% |
| My Girl | bass | 100.0% / 100.0% | 100.0% / 100.0% | 100.0% / 100.0% | 83.4% / 83.4% | 83.4% / 83.4% |
| La Jolla | guitar | 35.2% / 96.4% | 39.6% / 89.0% | 79.8% / 96.8% | 27.1% / 100.0% | 99.0% / 100.0% |
| Bleed The Freak | guitar | 0.0% / 90.8% | 71.6% / 85.3% | 71.6% / 85.3% | 0.0% / 89.9% | 78.7% / 88.8% |
| Bleed The Freak | bass | 0.0% / 72.7% | 72.7% / 72.7% | 72.7% / 72.7% | 0.0% / 80.1% | 78.9% / 78.9% |
| What You Know | guitar | 24.1% / 35.3% | 24.1% / 35.3% | 24.1% / 35.3% | 46.8% / 56.1% | 46.8% / 56.1% |
| What You Know | bass | 73.3% / 73.3% | 73.3% / 73.3% | 73.3% / 73.3% | 79.2% / 79.2% | 79.2% / 79.2% |
| **All: uploads** | guitar | 27.3% / 46.9% | 32.4% / 46.5% | 32.4% / 46.5% | 36.6% / 67.9% | 58.1% / 67.6% |
| **All: mic recordings** | guitar | 52.5% / 91.0% | 55.1% / 86.7% | 78.4% / 91.3% | 68.7% / 94.9% | 93.3% / 94.9% |
| **All: all songs** | guitar | 36.6% / 63.2% | 40.8% / 61.4% | 49.4% / 63.1% | 48.1% / 77.6% | 70.8% / 77.4% |
| **All: uploads** | bass | 67.4% / 79.6% | 79.6% / 79.6% | 79.6% / 79.6% | 51.3% / 81.2% | 80.7% / 80.7% |
| **All: mic recordings** | bass | 49.1% / 49.1% | 49.1% / 49.1% | 49.1% / 49.1% | 58.3% / 58.3% | 58.3% / 58.3% |
| **All: all songs** | bass | 55.7% / 60.2% | 60.2% / 60.2% | 60.2% / 60.2% | 55.3% / 68.0% | 67.8% / 67.8% |
