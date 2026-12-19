# Scoreboard

*One page, updated at every release. Everything else in the project is judged by whether it moves these numbers.*

## The north star

> **Of the plates a person could read in real driving footage, how many does the app record correctly?**

A plate counts as readable when its clearest view is 100 pixels wide or more and a person can read every character from that view. The answer sheet is read by eye and kept off the repository, with the footage.

## The red lines

A change that crosses a red line is not adopted, whatever it does for the north star.

| Mode | What the user is promised | Red line: wrong among records |
|---|---|---|
| **Steady** (accuracy first, the default) | What is in the list can be trusted | no more than **2%** |
| **As many as possible** (fewest missed) | As few plates as possible get away; a few records will be wrong | no more than **10%** |

A wrong record is a number in the trip list that is not the number on the plate, or is not a plate at all.

## Where it stands

| Release | Date | Measured on | Steady: recorded right | Steady: wrong among records | Most: recorded right | Most: wrong among records | Phone, busy scene |
|---|---|---|---|---|---|---|---|
| v0.6.2 | 2026-12-16 | 62 readable plates, 8 unseen clips; records of 25 clips | 27% (17) | 0 of 28 | not measured | not measured | not measured |
| v0.7.0 | 2026-12-17 | the same | about 36% (39 missed) | 2% (1 of 48) | not measured | not measured | not measured |
| v0.7.3 | 2026-12-17 | the same | **48%** (30) | **2.8%** (2 of 72) | **58%** (36) | **3.5%** (3 of 85) | about 10 frames a second |

Steady is over its red line by a hair on 72 judged records; one record is 1.4 points, so this is "at the line", not "met".

## What the numbers cannot yet say

| Gap | Why it matters | What closes it |
|---|---|---|
| The answer sheet has 62 plates, 20 of them from one clip | One plate is 1.6 points; one clip decides the result | Answer sheets for all 25 clips (in progress) |
| None of the footage is from the phone | Dash cameras are wider and softer than the phone's 1x and 2x lenses | Ten minutes filmed with the phone, read by eye |
| Clips are replayed at 15 frames a second | The phone manages about 10 when many plates are in view | Replaying at the phone's measured rate; raising that rate |

## How a change earns its place

1. Before starting: what it should gain, how that will be measured, and what result means dropping it.
2. Tried on the clips used for tuning; confirmed on the clips held out and on the photographs.
3. Run on the phone.
4. Only then released, and this page updated.

Supporting figures (frame rate, time from first sight to record, what each step costs) are in the [model pages](models/README.md) and the [measurement report](reports/2026-12-m0-feasibility.md).
