# Wrong and missed notes by cause, 2026-12-26

- Results: local run, not committed. `dev` at `d9e8d90`, all 8 songs (the same results as `2026-12-26-playability.md`)
- Each note has one cause, the first that fits, reading the columns from left to right
- Shares are of the wrong (or missed) notes in that row

## What stands out

**Guitar.** Two thirds of the detected notes are wrong. The largest causes are:
1. **Another note is sounding (36%).** This only says the pitch fits nothing in the reference at that moment. It can be another instrument left in
   the guitar part, a wrong guess, or a real note the tab leaves out; the numbers cannot tell which.
2. **An overtone or another octave of a real note (28%):** 16% are 12, 19 or 24 semitones up, 12% another octave.
3. **Right pitch at the wrong moment (26%):** 13% start 50 to 150 ms off, and 13% start later still while
   the note rings. In about two thirds of the later ones the note had also been found on time, so it was detected twice; the rest were only found late.

Half of the missed guitar notes were not found at all in any octave, and notes shorter than 150 ms are missed 86% of the time against 58% for
medium ones. Notes in chords are missed more (69%) than single notes (55%).

**Bass.** On the uploads, **55% of the wrong notes are the right pitch 50 to 150 ms off**, and so are 43% of the missed ones. Guitar note starts are moved
to the nearest attack in the audio (`onsets.py`) and bass note starts are not. On the mic recordings the overtones lead (32%).

**Confidence does not separate right from wrong.** The medians are 0.51 and 0.44 for the guitar and overlap widely, so a simple cut-off would drop
real notes too.

Of the 284 bass near misses on uploads, only 28 are in a tuning song (Maple Syrup, 67% of its wrong notes); Bleed The Freak and What You Know, which
have the rest, are held out. A timing fix has to be tuned on the tuning songs (RC-10), which show the problem on few notes. References that were not checked by ear may be off themselves, above all in timing.

## Wrong notes (detected, not in the reference)

- **Duplicate**: same pitch as a matched note, at most 100 ms away
- **Near miss**: right pitch, starts 50 to 150 ms off
- **Late or repeated**: right pitch while the reference note still sounds, more than 150 ms after its start
- **Harmonic**: 12, 19 or 24 semitones above a sounding reference note
- **Wrong octave**: any other octave of a sounding reference note
- **Wrong pitch**: the reference has another note sounding
- **No reference note sounding**: bleed or noise

| Song | Part | Notes | Duplicate | Near miss | Late or repeated | Harmonic | Wrong octave | Wrong pitch | No reference note sounding |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | guitar | 1004 of 1236 | 0.6% | 17.0% | 18.8% | 10.3% | 14.3% | 38.9% | 0.0% |
| Know Your Name | bass | 93 of 125 | 0.0% | 20.4% | 23.7% | 40.9% | 2.2% | 10.8% | 2.2% |
| With Rob as My Witness | bass | 88 of 632 | 0.0% | 9.1% | 5.7% | 50.0% | 0.0% | 22.7% | 12.5% |
| Maple Syrup | guitar | 635 of 1430 | 0.8% | 8.2% | 15.4% | 12.1% | 11.0% | 35.1% | 17.3% |
| Maple Syrup | bass | 42 of 167 | 0.0% | 66.7% | 19.0% | 0.0% | 0.0% | 7.1% | 7.1% |
| Earth Angel | bass | 143 of 322 | 0.0% | 32.2% | 14.0% | 24.5% | 2.1% | 25.9% | 1.4% |
| My Girl | guitar | 800 of 947 | 0.4% | 3.8% | 0.9% | 9.4% | 13.9% | 25.1% | 46.6% |
| My Girl | bass | 77 of 125 | 0.0% | 23.4% | 6.5% | 13.0% | 1.3% | 37.7% | 18.2% |
| La Jolla | guitar | 606 of 1131 | 0.2% | 10.7% | 8.9% | 28.4% | 8.4% | 43.4% | 0.0% |
| Bleed The Freak | guitar | 1656 of 1765 | 0.1% | 11.0% | 16.1% | 22.8% | 5.7% | 44.3% | 0.0% |
| Bleed The Freak | bass | 301 of 378 | 0.0% | 49.8% | 10.0% | 1.3% | 0.0% | 38.2% | 0.7% |
| What You Know | guitar | 559 of 1191 | 1.1% | 30.2% | 14.8% | 10.6% | 24.2% | 15.6% | 3.6% |
| What You Know | bass | 174 of 429 | 0.0% | 60.9% | 4.0% | 0.0% | 27.6% | 4.0% | 3.4% |
| **All: uploads** | guitar | 2850 of 4386 | 0.5% | 14.1% | 15.7% | 18.0% | 10.5% | 36.6% | 4.6% |
| **All: mic recordings** | guitar | 2410 of 3314 | 0.4% | 11.0% | 10.4% | 14.5% | 12.7% | 35.5% | 15.5% |
| **All: all songs** | guitar | 5260 of 7700 | 0.4% | 12.7% | 13.3% | 16.4% | 11.5% | 36.1% | 9.6% |
| **All: uploads** | bass | 517 of 974 | 0.0% | 54.9% | 8.7% | 0.8% | 9.3% | 24.2% | 2.1% |
| **All: mic recordings** | bass | 401 of 1204 | 0.0% | 22.7% | 13.0% | 31.7% | 1.5% | 23.9% | 7.2% |
| **All: all songs** | bass | 918 of 2178 | 0.0% | 40.8% | 10.6% | 14.3% | 5.9% | 24.1% | 4.4% |

## Missed notes (in the reference, not detected)

- **Near miss**: right pitch, found 50 to 150 ms off. For 13% of the guitar's, that detected note belongs to another reference note
- **Not struck again**: a detected note of the same pitch is still sounding
- **Found in another octave**
- **Not found at all**

| Song | Part | Notes | Near miss | Not struck again | Found in another octave | Not found at all |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | guitar | 807 of 1039 | 22.9% | 20.3% | 11.9% | 44.9% |
| Know Your Name | bass | 251 of 283 | 8.8% | 14.7% | 4.0% | 72.5% |
| With Rob as My Witness | bass | 102 of 646 | 23.5% | 1.0% | 43.1% | 32.4% |
| Maple Syrup | guitar | 324 of 1119 | 13.3% | 22.2% | 34.9% | 29.6% |
| Maple Syrup | bass | 55 of 180 | 45.5% | 40.0% | 0.0% | 14.5% |
| Earth Angel | bass | 123 of 302 | 30.9% | 4.1% | 22.8% | 42.3% |
| My Girl | guitar | 426 of 573 | 5.4% | 4.5% | 32.2% | 58.0% |
| My Girl | bass | 241 of 289 | 6.6% | 1.7% | 2.1% | 89.6% |
| La Jolla | guitar | 315 of 840 | 20.3% | 8.3% | 22.9% | 48.6% |
| Bleed The Freak | guitar | 1090 of 1199 | 20.8% | 10.7% | 13.2% | 55.2% |
| Bleed The Freak | bass | 341 of 418 | 43.7% | 17.0% | 0.3% | 39.0% |
| What You Know | guitar | 1433 of 2065 | 16.2% | 10.3% | 22.7% | 50.9% |
| What You Know | bass | 268 of 523 | 41.0% | 23.5% | 13.8% | 21.6% |
| **All: uploads** | guitar | 2847 of 4383 | 17.6% | 11.8% | 20.4% | 50.1% |
| **All: mic recordings** | guitar | 1548 of 2452 | 17.6% | 13.5% | 19.7% | 49.2% |
| **All: all songs** | guitar | 4395 of 6835 | 17.6% | 12.4% | 20.2% | 49.8% |
| **All: uploads** | bass | 664 of 1121 | 42.8% | 21.5% | 5.7% | 30.0% |
| **All: mic recordings** | bass | 717 of 1520 | 13.9% | 6.6% | 12.1% | 67.4% |
| **All: all songs** | bass | 1381 of 2641 | 27.8% | 13.8% | 9.1% | 49.4% |

## Which reference notes are missed

The share of each kind that is missed. Short is under 150 ms, long over 400 ms. A chord is 3 or more notes starting together.

| Song | Part | Short | Medium | Long | Single notes | In chords |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | guitar | n/a | 78.1% of 916 | 74.8% of 123 | 75.5% of 278 | 78.4% of 761 |
| Know Your Name | bass | n/a | 87.6% of 193 | 91.1% of 90 | 88.7% of 283 | n/a |
| With Rob as My Witness | bass | 29.2% of 89 | 11.2% of 517 | 45.0% of 40 | 15.8% of 646 | n/a |
| Maple Syrup | guitar | n/a | 28.9% of 1069 | 30.0% of 50 | 18.6% of 156 | 30.6% of 963 |
| Maple Syrup | bass | n/a | 31.0% of 158 | 27.3% of 22 | 30.6% of 180 | n/a |
| Earth Angel | bass | n/a | 35.8% of 134 | 44.6% of 168 | 40.7% of 302 | n/a |
| My Girl | guitar | 86.9% of 381 | 48.8% of 160 | 53.1% of 32 | 50.0% of 164 | 84.1% of 409 |
| My Girl | bass | 100.0% of 1 | 83.8% of 179 | 82.6% of 109 | 83.4% of 289 | n/a |
| La Jolla | guitar | 79.2% of 144 | 28.1% of 680 | 62.5% of 16 | 37.5% of 840 | n/a |
| Bleed The Freak | guitar | 78.8% of 33 | 90.7% of 851 | 92.7% of 315 | 89.2% of 499 | 92.1% of 700 |
| Bleed The Freak | bass | n/a | 80.2% of 262 | 84.0% of 156 | 81.6% of 418 | n/a |
| What You Know | guitar | 87.5% of 543 | 62.7% of 1427 | 66.3% of 95 | 48.3% of 333 | 73.4% of 1732 |
| What You Know | bass | 35.7% of 84 | 52.2% of 393 | 71.7% of 46 | 51.2% of 523 | n/a |
| **All: uploads** | guitar | 87.0% of 576 | 59.0% of 3347 | 80.4% of 460 | 64.3% of 988 | 65.2% of 3395 |
| **All: mic recordings** | guitar | 84.8% of 525 | 56.0% of 1756 | 69.6% of 171 | 47.3% of 1282 | 80.4% of 1170 |
| **All: all songs** | guitar | 85.9% of 1101 | 58.0% of 5103 | 77.5% of 631 | 54.7% of 2270 | 69.1% of 4565 |
| **All: uploads** | bass | 35.7% of 84 | 57.1% of 813 | 75.9% of 224 | 59.2% of 1121 | n/a |
| **All: mic recordings** | bass | 30.0% of 90 | 41.5% of 1023 | 65.1% of 407 | 47.2% of 1520 | n/a |
| **All: all songs** | bass | 32.8% of 174 | 48.4% of 1836 | 68.9% of 631 | 52.3% of 2641 | n/a |

## Confidence

The median confidence of the right notes, the wrong notes, and the notes found 50 to 150 ms from a missed one.

| Song | Part | Right | Wrong | Near a missed note |
| --- | --- | ---: | ---: | ---: |
| Know Your Name | guitar | 0.49 (232) | 0.46 (1004) | 0.48 (185) |
| Know Your Name | bass | 0.33 (32) | 0.42 (93) | 0.38 (22) |
| With Rob as My Witness | bass | 0.57 (544) | 0.73 (88) | 0.49 (24) |
| Maple Syrup | guitar | 0.55 (795) | 0.51 (635) | 0.51 (43) |
| Maple Syrup | bass | 0.58 (125) | 0.57 (42) | 0.60 (25) |
| Earth Angel | bass | 0.62 (179) | 0.64 (143) | 0.65 (38) |
| My Girl | guitar | 0.49 (147) | 0.44 (800) | 0.44 (23) |
| My Girl | bass | 0.56 (48) | 0.41 (77) | 0.53 (16) |
| La Jolla | guitar | 0.51 (525) | 0.42 (606) | 0.50 (64) |
| Bleed The Freak | guitar | 0.43 (109) | 0.43 (1656) | 0.48 (227) |
| Bleed The Freak | bass | 0.43 (77) | 0.44 (301) | 0.40 (149) |
| What You Know | guitar | 0.48 (632) | 0.42 (559) | 0.45 (232) |
| What You Know | bass | 0.30 (255) | 0.29 (174) | 0.34 (110) |
| **All: uploads** | guitar | 0.51 (1536) | 0.44 (2850) | 0.47 (502) |
| **All: mic recordings** | guitar | 0.51 (904) | 0.44 (2410) | 0.49 (272) |
| **All: all songs** | guitar | 0.51 (2440) | 0.44 (5260) | 0.47 (774) |
| **All: uploads** | bass | 0.42 (457) | 0.40 (517) | 0.39 (284) |
| **All: mic recordings** | bass | 0.57 (803) | 0.55 (401) | 0.49 (100) |
| **All: all songs** | bass | 0.51 (1260) | 0.44 (918) | 0.40 (384) |
