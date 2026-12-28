# Model and rule changelog

Newest first. One line per change to a model or to a rule that decides what is recorded. App releases are on GitHub; the number in brackets is the first release that carries the change.

## v0.10.0 · 2026-12-28
Released as a pre-release, together with everything since v0.7.3; not yet tried on a drive. All figures below are replays exactly as the app runs (same settings, same code), 35 clips, on the Mac's Neural Engine.

**What a plate says no longer decides whether it is one**
- Numbers of two to eight characters are read; until now four to eight, which shut out personal plates of two and three letters. The rules that refused some numbers by their pattern, tried on 2026-12-25, were taken out again before they were ever released. Still there, and up to the owner: the list of road words, four digits that make a recent year, and the digit asked of a number read from pictures alone.
- The visible end of a covered plate can now be two characters long, and is joined to its plate as longer ends were.

**The corrected baseline**
- The bench had been asking one picture for a number read after a plate has left where the app asks two. With two: "As many as possible" 88 of 134 tuning plates (66%), 7 of 125 judged records wrong (5.6%); fresh clips 28 of 48 (58%), 3 of 34 wrong (8.8%). Steady 69 (51%), 2 of 82 wrong (2.4%); fresh 15 (31%), none wrong. App and bench now take their settings from one place and share the code that follows a plate, so this kind of difference cannot come back unseen.

**Tried and not adopted: more looks at plates that are gone quickly** ("As many as possible", with one picture for numbers read afterwards)

| | Tuning plates found | Wrong among records, tuning | Wrong, fresh |
|---|---|---|---|
| Look again at once after a poor look | 93 | 9.9% | 16.7% |
| Wait at most 3 frames | 92 | 6.2% | 14.7% |
| Wait at most 1 frame | 92 | 7.5% | 16.7% |
| Look again at once, and believe the reader from 0.7 | 92 | 11.3% | 16.2% |

- Every one crosses the 10% red line on the clips nothing was tuned on. Of the 46 tuning plates missed, 27 are looked at often enough and not read rightly often enough; only 12 are gone too soon. The limit is the reader, not the waiting.

**Tried and not adopted: training the plate reader further** on road views of 50 plates. 44 plates of a possible 49 for 43 on the held-out clips, which is chance; not replayed. Figures and lessons in [plate-reader.md](plate-reader.md).

**Tried and not adopted: adding up what every view says**, unsure ones too, instead of counting three sure ones (offline, on saved views, `Training/reader/fuse.py`). Thirty settings: the best finds 35 plates for 33 on the tuning clips and 40 for 43 on the held-out ones, with 9 tracks recorded wrongly for 5 and 7 or more for 3. The views in which the reader errs err the same way, so adding them makes the error surer.

**Tried and taken back: following more plates in a crowd**
- Plates past the four that are followed were kept alive in shared windows. Boxes of plates that had moved on lived too long: 10 and 11 plates fewer on the two walls (of 177 and 123).

**Small corrections in following and reading**, each replayed alone on nine clips; together no tuning plate gained or lost, two records fewer that match no readable plate, two more plates on the walls
- Waits after a poor look are measured in time, not frames, so that a slow phone does not wait longer than a fast one.
- A plate still too small to read does not use up one of the frame's reading turns.
- A followed box is not handed to a plate more than 1.8 times as wide or narrow.

**Fixed**
- A save the phone refuses (no room) is taken back, so that it is not saved many times over later; the screen says when plates cannot be saved, and when the camera is paused, and the camera is started again until it runs.
- Ending a trip waits for the frame in hand; memory over a long trip no longer grows with pictures not read; the pictures of a plate that has left are stored at once, before they are read.
- An exported trip holds every picture kept of a plate not read (file format 3), and a file too large to be read back is not written.

## 2026-12-20, late evening (0.9.2)
Not released. From a 14-minute drive at dusk with 0.9.1 ("As many as possible", 2× lens): 12 numbers, none wrong, none with another plate's picture; of 14 pictures not read, four a person can read and two street signs ("LEASING", "Lakeside"). Measured on the Mac's CPU against the same day's runs.
- A picture goes into the list only when the text made out on it holds a digit; a number is read from pictures alone only when it holds one. Signs and street names read as plate-like as plates. A plate of letters only is still recorded from the live frames.
- "As many as possible": a picture read surely is backed by another read at 0.5 or more as the same number but for one character put in place of another (862AWM1 at 1.00 and 862AMM1 at 0.72, left unread on the phone where the system's recogniser read neither). Not for a character more or less, not for words, not in Steady: there it recorded the ALL WAY sign under a stop sign.
- Neither mode reads a number from pictures when a less sure picture reads it with one character more: 5KC200 at 0.97 beside 5KC3200 at 0.76 (the plate is 5KC3200).
- A picture not read joins the plate already recorded with exactly its number from 0.8 (was 0.9): a picture of 9UFY525 at 0.83 stayed beside 9UFY525.
- On the eight fresh clips: the same plates found (29 and 15 of 48); "As many as possible" one wrong record fewer (the ALL WAY sign: 4 of 35, still over its red line), Steady unchanged (1 wrong). On the drawn walls the same within a plate or two. The drive's own pictures read again on the Mac: 862AWM1 and BWP8600 read, 5KC200 no longer.

## 2026-12-20, evening (0.9.1)
Not released. From two runs on the phone with 0.9.0 pointed at a video of a wall of plates: in "As many as possible", of 28 plates that went into the list as a picture and then got their number from the frames, 22 showed another plate in the picture than the number (13 of 38 numbers in Steady). A followed outline had slid onto a neighbouring plate, or across a cut in the video onto whatever plate sat where it was, and the number was given to the first plate's picture. The bench never saw it: it scored numbers only. It now also reads the picture each record would show with the system's recogniser, and a plate wall it draws itself (`plate-bench wall-video`: 672 made-up plates side by side, 4 s shots with cuts) measures it.
- Every kept picture of a plate is read, and the plate is read again every 0.4 s between pictures. A reading at 0.8 or more of another plate (more than one character apart, two for numbers of six or more, and not one end of the other) means the outline has slid: what was followed until then is finished as if it had left, and the outline starts over as a new plate, its readings dropped. The same for a plate already recorded: it is read again every 0.4 s, and starts over when it reads surely as another plate (until now it went on being shown, counted and searched for a state as the plate it had settled as).
- A number given to a picture already in the list must agree with that plate's pictures. Surely another plate: the picture stays an entry of its own and the number is a new one. Cannot be told: the picture gives way to the view the number was read from. A number read from the kept pictures is shown with a picture that reads as it.
- A picture not read joins the plate already in the trip that its pictures read as surely (0.9 or more, and no picture sure of another plate), and two pictures not read that read surely as one number are read together and, if that still settles nothing, become one entry. A picture not read also joins its plate when the number is recorded later.
- Every picture of a plate not read is kept (until 0.9.0, one), and an ended trip's pictures not read can be read again from the trip's page; it says while the last pictures are still being read, and the app asks iOS for time in the background to finish them when a trip ends.
- On the drawn wall, replayed as the phone runs: Steady 208 of 616 readable plates for 143, pictures not read 137 for 366, a picture of another plate 0 of 233 records for 39 of 145 (26.9%); "As many as possible" 314 for 288, pictures not read 25 for 38, a picture of another plate 1 of 379 for 55 of 322 (17.1%). Wrong records on the wall: only plates beginning with a 0 that both readers take for an O (a few either way, run to run). Read again on the phone's own run (one picture each, from 0.9.0): 17 of 32 pictures not read became plates, 8 of them joined to plates already in the trip, all 17 right by eye.

## 2026-12-20
Not released: in the code, waiting for a run on the phone. Figures are replays as the phone runs in traffic (ten frames a second), on the Mac's CPU and GPU: its Neural Engine compiler was stuck that night, and one clip checked both ways gave the same records.
- A plate goes into the trip list as a picture as soon as it is known to be a plate, and its number fills in when the frames settle it or, after it has gone, from its kept pictures. Known to be a plate: the verifier says so, and the plate reader makes out a plate number on one of its pictures (five characters or more, the least sure at 0.3 or more, a length and words a plate can have). Median time from first sight to the list: 0.7 s in "As many as possible", 1.0 s in Steady, where a number took 2.0 s and 3.2 s. Right records unchanged by it (92 and 67 of 134).
- The verifier alone was tried first: 0.2 s to the list, but about 54 regions a clip went in that were never read, and of 48 wide ones looked at, 24 were guardrails, road signs, banners and stickers. With the plate number asked for, 286 such pictures in 25 clips where there were 1,337.
- A departing plate's pictures are read with the plate reader, as frames are read, and two of them must agree (Steady also asks the system's recogniser to agree with one, as before). In "As many as possible" one picture is enough when the system's recogniser read the same number from it and no other picture was sure of another. With one picture always enough, "As many as possible" recorded 91 of 134 for 81 but 11 wrong records in 145 (7.6%), and on eight fresh clips 3 more plates for 3 more wrong records (15.6%, over its red line). As adopted: 84 of 134 and 4.2% wrong; on the fresh clips 23 of 48 for 22, wrong records unchanged. The same single endorsed picture in Steady gave 3 more plates and one record of something that was no plate (2.2%), and was left out. Asking the system's recogniser to agree with every picture was tried and dropped: it agreed with 2 of about 45.
- Clearance signs ("15FT4IN", half read as "15FT4N" or "T3IN") and a few more sign words ("PARK", "MUST", "TURN") are refused.
- Hot phone: the search is made smaller (three detector runs a frame instead of five, two plates followed between searches), plates are read as when cool, and frames keep coming; only at critical heat does the app pause, 120 ms, as it did before at any heat. Replayed at the same ten frames a second the smaller search costs 2 plates of 92 in "As many as possible" and 2 of 67 in Steady (one more wrong record there, 2 of 76). Also reading only two plates a frame was tried: 3 and 11. What the smaller search wins back in frames a second can only be measured on the phone.
- Steady, tried and not adopted: reading a departing plate's pictures without asking the system's recogniser to agree (two pictures must agree instead). 72 of 134 for 67, and 2 wrong records in 90 (2.2%), over the red line.
- Tried and not built: reading in a background queue (reading is 5–8% of a frame's time on the phone; finding plates is the rest); merging records one character apart within a few seconds (no wrong record was near a right one in time).

## 2026-12-19
Not released: these are in the code and wait for a run on the phone.
- First run on the phone (Steady, 137 frames in traffic): no stall, and about 6 frames a second where v0.7.3 managed 10. Finding plates took 86 ms a frame for 48: 6.9 detector runs a frame where the replays had said 4.3. Each call to the system's recogniser took 80 ms for 53, with the roomier picture at 400 pixels high. Two changes for it, both checked as the phone runs: that picture is 300 pixels high (64 of 134 recorded for 62), and on the frames between full searches only the four largest known plates are followed (65 for 64; two loses eight).
- The app keeps a debug log with each trip when asked (Settings, About): one line per frame, one per look at a plate, and where the time went. Text only, kept with the trip, deleted with it.
- Measurement: answer sheets for all 25 clips, 134 plates a person can read where there were 62. Steady as released records 43% of them, "As many as possible" 51%. The [scoreboard](../SCOREBOARD.md) now leads.
- Detector: on the frames between its full searches it still follows the plates it knows, with a budget of five looks a frame instead of eight. Replayed as the phone runs in traffic (ten frames a second), 56 of the 134 recorded where there were 32, for the same number of detector runs.
- Steady and "Confirmed only": the system's recogniser is shown the plate with 12% of room on every side; four agreeing frames settle a plate instead of five; eight readings that all say the same settle a plate that never gets its three endorsements; a doubtful number (all digits, or with an I, O or Q) settles only with the endorsements. 76 of 134 for 57, 2 wrong records in 93 for 2 in 72. As the phone runs in traffic, with the detector's change: 62 for 32.
- "As many as possible": three agreeing frames, no endorsement asked for except one for a doubtful number, the system's recogniser not asked where none is needed, and plates read from 80 pixels wide. 91 of 134 for 68, 8 wrong records in 151 (5.3%) for 3 in 86. As the phone runs in traffic: 83 for 32, 5 wrong records in 113. A third fewer calls to the system's recogniser.
- Tried and held back for Steady: reading from 80 or 90 pixels. As the phone runs, three to six more plates and no more wrong records at ten frames a second; at nineteen, and on the bench, a wrong record more for 80 and for 90 on the bench.
- Tried and not adopted: the detector's full search on every third or fourth frame (a fifth to a third fewer runs, two or three plates either way); for "As many as possible", believing the reader at 0.8 (three plates, three wrong records).
- Looked at in a replay and not built: adding the plate reader's probabilities over a plate's frames instead of counting whole readings. One more plate in 84, two fewer wrong records.
- Tried and not adopted for Steady: three agreeing frames (one more wrong record, nothing gained); a wait of at most two frames after a failed look (one plate, one wrong record, a third more time); reading from 80 pixels (three plates, one wrong record); asking the system's recogniser less after four failures running (same records, 8% fewer calls); counting its second to fifth offers as agreement (the right number is almost never among them).

## 2026-12-18
- Fix: v0.7.2 froze on the phone two seconds into a trip. With the reader leading, the verifier is asked first, for every plate in view at once; six requests at once (the phone has six cores) never came back. The verifier now takes one request at a time. Found from a record the app writes of which step is under way; the same record now gives time per step. [v0.7.3]

## 2026-12-17
- Steady and "Confirmed only": PlateReader leads here too, with three of the five frames read the same by the system's recogniser. 25 clips: 70 right records, 2 wrong, 4 not judged (47, 1, 3 with agreement on every frame). 112 photographs: 93 right, none wrong (84). Chosen by the owner knowing it adds one wrong record, `8MQB188`, on a plate whose picture does not settle O or Q. [v0.7.2]
- "As many as possible" mode: PlateReader leads (0.9 on every character), five frames agree, the system's recogniser has read the same number at least once; plates under 100 pixels are no longer read. 25 clips: 82 right records, 3 wrong, 8 not judged (Steady: 47, 1, 3). 112 photographs: 95 right, none wrong (92 and 7 before). [v0.7.1]
- Tried and not adopted for Steady: the same lead with one or two endorsements. Two more wrong records either way.
- Tried and not adopted: PlateReader first, the system's recogniser only when it is 0.4 sure (one right record lost, no time gained on the Mac); at most four reads a frame, taken in turn (four lost).
- PlateReader (fast-plate-ocr `cct-s-v2-global`, converted to Core ML) is in the app. Steady mode counts a frame when it and the system's recogniser read the same number, in place of three readings by the system's. [v0.7.0]
- Rule: a detection continues a followed plate within 1.2 plate-widths instead of 0.6. [v0.7.0] Together on 25 clips: 47 right records and 1 wrong, where there were 28 and 0; on 112 photographs 84 and 0, where there were 82 and 2.
- Tried on the bench, not in the app: an open-source plate reader (fast-plate-ocr) beside the system's. Both agreeing, with plates followed more loosely: 48 right records for 28 on 25 clips, none wrong. Alone: 93 right, 5 wrong.
- Tried on the bench, not adopted yet: a detection continues a followed plate within 1.2 plate-widths instead of 0.6. 33 right for 28, one wrong.
- App: a "Short exposure" setting caps exposure at 1/500 s. Off by default; not yet tried on a phone.

## 2026-12-16
- Rule: a plate still too small to read is no longer made to wait before the next look. [v0.6.2]
- Rule tried and not adopted: looking again at once after a frame whose readings disagree. 37 right records for 28 on 25 clips, and 6 wrong for none.
- Rule tried and not adopted: settling a plate only while 70% of its looks were clean. Best result on photographs, worse than the app on clips.
- Measurement: every clip is read at about 15 frames a second from now on. Earlier clip figures mixed 12 to 30.
- Verifier v3: road cut-outs from 17 clips added, hidden layer of 256. Non-plates let through on unseen clips 8.8% to 2.4%. [v0.6.1]
- Rule: readings that are words of the road (`EXIT 12`, `CAUTION`, `22ND`, `U-HAUL`) are refused. [v0.6.0]
- Rule: starting to read at 90 pixels instead of 100 was tried and dropped: one more right record, one more wrong.
- Rule: box shape loosened to 1.05 to 3.0, and the wider second reading given its own limits. 67 to 73 right of 112, wrong unchanged. [v0.6.0]

## 2026-12-15
- Rule: Steady mode reads a plate only once it is 100 pixels wide. Removes misreadings of small plates; costs plates. [v0.6.0]
- Verifier v2: five times the non-plate examples. First verifier in the app, at 0.7. [v0.5.0]
- Verifier v0 and v1: trained, not shipped.
- Rule: four digits that make a year (`2024`) are a sticker, not a plate, and are refused. [v0.5.0]
- State model v0 and v1, character reader v0 to v2: trained, not shipped. [experimental.md](experimental.md)

## 2026-12-14
- Reader: the plate is flattened before reading; three readings of one frame must agree in Steady mode. [v0.3.0]
- Detector v1: all 7,363 photographs. [v0.2.0]
- Detector v0: 2,039 photographs. First trained model, replacing the system's rectangle detector. [v0.1.0]
