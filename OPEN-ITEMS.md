# Open items

The work list between this kit and a driver someone can dose from. State as of
**2026-12-15 CET** (GS3 sections: 2026-11-29). Three product lines: the
**GS1 Eco** (GS1-ECO2) is the one on the arm and runs in Trio; the **GS3** ran
its full wear in Trio and needs one more sensor for its last confirmation; the
**GS1** has a desk-derived protocol and no hardware evidence at all, so its list
is "what to gather", not "what to confirm".

Where things live:

* **GS3 driver:** `cgm-sibionics` (Rust), built into
  `Rust/CgmSibionicsFFI.xcframework` with `Scripts/build-rust.sh`. Its README
  lists the known limitations and deliberate deviations from the official app;
  its `.docs/to-confirm.md` lists what is unconfirmed (guideline S16, items
  1–19, referred to as `#n` below).
* **GS1 driver:** the same repository, crates `gs1/` and `codec/`. Protocol
  facts: `.docs/gs1-protocol.md` (every row cites the GS1 IPA address and the
  Juggluco cross-check). Open items: `.docs/gs1-to-confirm.md` (items 1–5,
  referred to as `G1n`).
* **Protocol research:** the private `sibionics-research` repository (full
  to-confirm detail, captures, both official apps).
* **This kit:** the Trio adapter (LoopKit `CGMManager`, UI, alerts, logs).

---

## What blocks a dosing release (2026-12-15)

The kit is feature-complete for both models as far as a user sees it:
onboarding, pairing, readings, backfill, alerts, battery, trend, settings. What
is left is evidence, not code, except where marked.

**GS1 Eco** (state 2026-12-15, after the first full wear and the first pack
started from Trio):

1. **Hardware paths still to see in Trio:**
   * **End Sensor without a relaunch.** Ending a running session from Trio is
     seen (2026-12-27, a failed sensor): `0x10` was acknowledged, the link
     dropped within a second, and on the next connect the transmitter answered
     that no session runs (`F0 02` `ff`). That took a relaunch: a disconnect the
     engine asks for never reaches `handleLinkLost`, so End Sensor waited its
     full 20 s and the kit did not reconnect. It now asks CoreBluetooth whether
     the link is down, then reconnects. Still to see on hardware.
   * **The low-battery warning, the rest of it.** The alert was issued at the
     cut on 20 Dec (below, *Low battery, how the user knows*). Still to see: the
     warning on screen, a relaunch while low, the false-100 fix, and the battery
     running out (14 % on 22 Dec, left in on purpose).
   * **Bluetooth off and out of range.** Backfill works after a relaunch.
     `ecoprobe` can force a gap.
   * **A battery change partway through a wear** (item 11). A pull on an expired
     pack kept the counter and the history.
   * **A whole wear on the 15 Dec fixes**: the lost ordinal on relaunch, the
     identity-read spin, the expiry alert on relaunch, and the watermark clock.
2. **A brand-new transmitter: closed 2026-12-27**, not a separate case (below,
   *Finding and starting a transmitter*). `0x07` starts its first session, and
   Pair New Sensor sends that. The `0x05` exchange at 872 s in the first
   activation capture was a Medtrum pump reconnecting, not the transmitter.
3. **The vendor key** is one account's (item 1). A second account that is
   refused shows `.keyRejected`, and the key then becomes a setting.
4. **The derived trend arrow** has not been compared with the OEM app's.
5. **Small, code:** after a fresh pairing on an already expired pack, no
   `sensorExpired`. The pairing stores no start time, and `.expired` carries
   none.
6. **Accuracy is unresolved, so it is not safe to dose from yet.** Trio forwards
   the wire value. Over the first wear it drifted away from the OEM screen:
   −0.2 mmol/L on days 2–3, and −1.1 to −1.65 on days 10–15 (research §12).
   Against a G7 in the first days, both read low (slope 0.82). No fingerstick
   series has settled which value is right. Check with a fingerstick when
   readings and symptoms disagree.

**GS1 Eco, known limitations (documented, not blockers):**

* **No signal-loss alert while iOS has suspended the app.** Nothing keeps the
  app awake, so the alert fires when the app next runs (13 Dec: a 32-minute
  dropout, announced at the reconnect).
* **The transmitter cannot tell whether a sensor is attached.** `0x07` starts a
  session on nothing. The kit flags it from the readings instead: five live
  records in a row at 0.1 mmol/L (the empty-sensor floor) mark the sensor as
  failed, with the "Sensor failed" alert. Readings below 1.0 mmol/L are marked
  implausible by the engine and never forwarded. Two limits: the engine
  publishes nothing during warm-up, so a sensor missing from the start is
  flagged about five minutes after the warm-up ends; and the failure stays
  until End Sensor, also when the transmitter is snapped back on. Seen on
  hardware on 2026-12-27, with a transmitter that had come off mid-wear: the
  fifth record in a row (one from history, four live) marked the sensor as
  failed and issued the alert, about four minutes after Trio was opened. The
  failure was still shown after a relaunch.

**Done on 2026-12-15:** End Sensor (`0x10`) and Pair New Sensor (`0x07`) in
the Sensor section. Since 2026-12-27 only one shows at a time: End Sensor while
the transmitter has a session, also for an expired or failed sensor, and Pair
New Sensor, in bold, once it has none. Also: the transmitter's session
state on every connect, the empty-sensor plausibility check, and the Transmitter
section (Model, ID, Firmware, Battery, Replace Transmitter).

**GS3:**

1. `#1`, a factory-new sensor started by the Rust engine, when another GS3 is
   worn. `#19`'s remaining codes need a sensor that fails during its wear.
2. **Small, code:** `sensorExpired` is re-issued on every app launch (alert
   bookkeeping is in memory only). **Fixed in code:** the raised alerts are
   persisted in `CGMManagerState.raisedAlerts`; not yet run on a GS3.
3. **Small, code:** "Use an existing account ID" turned off does not generate
   an id when one is already stored. The id is in the Keychain
   (`org.loopkit.SibionicsKit.account`), which survives deleting the CGM and
   reinstalling, and pairing passes whatever is stored
   (`SibionicsOnboardingView.pair()` sets an id only when the toggle is on).
   So the toggle's footer ("Trio generates a random account ID") can be untrue,
   and `#1`'s generated-id test needs the id cleared in Settings first. Fix:
   prefill the toggle and field from a stored id, and clear it when the toggle
   is off. Runbook for items 1 and 2: research `HANDOFF-2026-12-03-GS3-final.md`.

**Both, before any release:**

1. A few days of open loop, comparing Trio's recommendations with judgement.
2. **Remove the extra diagnostic logging** (engine `b6fb12f`, kit `372b596`),
   keeping what the runbooks rely on: `sensor status`, `not forwarded:`,
   `flushing … backfilled`, `activating sensor`, `auth refused`, `glucose … ->`.
3. **Release mechanics:** `cgm-sibionics` CHANGELOG and tag; point this kit at
   the tag instead of a local checkout.
4. **Licence:** `cgm-sibionics` is AGPL-3.0-or-later, this kit MIT; whether that
   ships inside Trio on the App Store is open (cgm-sibionics README, Q8).

## The first full wear (2026-12-01 → 2026-12-15)

The GS1 Eco's whole 14-day wear in Trio, against the OEM app's final export.
Full analysis: research `GS1-ECO2-protocol.md` §12; logs and export in
research `logs/2026-12-15-eco2-final/`.

**What held.** Every record time is activation + ordinal (20,097 of 20,097).
The export runs from ordinal 60 to 20160 with no gap, so the warm-up cut and the 14-day end
match the OEM app. Trio forwarded 4,020 of 4,021 slots. At ordinal 20160
(15 Dec 10:44) `sensorExpired` was raised. The Eco keeps streaming after
the end of wear, and the engine refuses every record past it.

**Four bugs:**

1. **An ordinal lost on some relaunches. Fixed in code.** Ordinals 8512, 9029, 16616 and 16710
   were missing, each the one just before an iOS relaunch. 16710 is the one
   forwarded slot Trio missed (13 Dec 01:14). The 7 Dec 08:36 crash report
   (`Trio.test`, SIGABRT) shows `swift_deallocClassInstance` under
   `assignWithCopy for CGMManagerState` in `setState` ← `recordSample` ←
   `ingest`. That is a data race on `state`: the main actor writes it while the host
   reads `rawState` on its delegate queue. By then the engine had stored its
   watermark and the kit had saved `lastIngestedSequence`, so on relaunch both
   skipped the record. Fixes:
   * kit: `state` is guarded by a lock;
   * kit: a GS1-ECO2 reconnect asks from 5 ordinals below the watermark
     (`eco2ResumeOverlap`), and `recordSample` keeps one sample per ordinal;
   * engine: a `ReadReadings` below the engine's watermark lowers it
     (`Monitor::rewind`), so those records are published again instead of
     refused as replays.

   There were no crash reports for the other three, so their cause is assumed,
   not shown. The overlap covers them whatever the cause. The other two
   reports from the period (7 Dec 15:59, 13 Dec 15:55) are the main Trio app
   (`Adjustments.StateModel.reorderOverride`, `PluginSource.fetch`) and are
   unrelated to this kit.
2. **A hot loop when the link drops during the identity reads. Fixed in code
   (engine).** `Link::completed` returned the failure but stayed on its step,
   so the same read went out again at once: about 4,700 reads of `2A29` in 10 s (11 Dec
   20:48) and about 1,700 of `2A27` in 5 s (12 Dec 19:03). A failure now leaves the link
   idle until the next command. Test: `a_failed_identity_read_is_not_retried`.
3. **`sensorExpired` retracted on a relaunch after the end of wear. Fixed in code.** A GS1-ECO2
   reports no start time when paired, and `engineActivation` is empty after a
   relaunch, so `pair()` stored the sensor with no start. The lifecycle read
   "no sensor", the alert was retracted, and `signalLoss` followed at 11:41.
   For a live sensor the next `.active(expires)` put the start back, which is the
   "learned the sensor start time" line after every relaunch. `pair()` now falls
   back to the known start time. The persisted `raisedAlerts` (GS3 item 2
   above) does not cover this: the retraction came from the lifecycle, not
   from lost bookkeeping.
4. **No signal-loss alert while the app is suspended. Open.** On 13 Dec the link was down from
   21:50:55 to 22:23:13 (32 min). The alert was raised only when the app woke and
   was retracted 3 s later, because the alert ticker does not run while the app is
   suspended. The fix is a local notification scheduled ahead (last reading + the
   signal-loss delay, moved with every reading), so it fires without the app.

**After the end (15 Dec 12:50):** an End, a battery pull with the same used
battery, and a fresh pairing (research §12, "After the end").

5. **The engine's watermark survived the End. Fixed in code (engine
   `6c2893a`).** The fresh pairing asked from 20161, not 1. A watermark stored
   without its clock (store version 1) makes every ordinal at or below it a
   replay, so the next pack would have been refused for its whole wear. The
   store now keeps the clock (version 2), and a version 1 watermark learns it
   from the old pack's stream. Why the End did not erase it is unknown: `Unpair`
   does erase in a bench test, and the End's log was wiped.
6. **No `sensorExpired` after a fresh pairing on an expired GS1 Eco. Open,
   small.** The pairing stores no start time (none is reported, and `.expired`
   carries none), so the lifecycle does not know the pack is expired. One way:
   derive the start from a record's ordinal and clock, as the engine's monitor
   does, and report it with `.expired` too.
7. **End and start a GS1 Eco session from Trio** (`0x10`, `0x07 <time>`;
   research §13). **Built 2026-12-15:** End Sensor and Pair New Sensor. The
   first new pack was started from Trio at 13:35. The earlier idea below is
   superseded.
   Earlier note: **An "End Sensor" for the GS1 Eco that keeps the transmitter.** "Forget Transmitter" unpairs it. Ending only the pack (file it
   under Previous Sensor, keep the pairing) needs care. With the watermark
   wiped, a re-pair sweeps from ordinal 1, and the old pack's history (ordinals
   60–20160) would be published again. Since `6c2893a` a kept watermark cannot
   block a new pack, so the button should keep the watermark and end the session
   on the kit side only.

## Onboarding (2026-12-03)

Before you begin → model selector (GS1 Eco first, pictured, Placement Guide
for the selected model) → Close the Sibionics App (required for a GS1 Eco,
skippable for a GS3) → GS1 Eco: scan the transmitter's QR (full code, exact
name match) or type its last four characters, then a G7-style search screen
/ GS3: the NFC tag and account id. Back walks it in reverse. The GS1 Eco
placement guide is the GS1 Eco app's own wording and text-free drawings
(`eco_placement_step1…4`); the transmitter picture is a drawing in the kit's
style, not vendor art. Tested on the phone with one transmitter: scan and
typed code both found and paired it; deleting the CGM closes the settings
sheet; End Sensor and Delete CGM confirm with an alert.

## Finding and starting a transmitter (GS1 Eco)

**Finding needs no cloud.** The OEM app asks its server for the transmitter
(`/gs1eco/transmitter/query/transmitter/bindInfo/v2?connectionCode=…`,
`/gs1eco/transmitter/bind {connectionCode, macAddress}`), but that is account
bookkeeping: the transmitter **advertises its printed connection code as its
BLE name** (`P12345ABC1`), and the MAC the auth frame needs is read from the
device itself (`2A25`). So Trio finds it by the name pattern alone
(`SibionicsSensorGeneration.isEco2(advertisedName:)`) and authenticates with
the vendor constant — which is why it was found at once. The name pattern
alone cannot tell *your* transmitter from another one (while the OEM app holds
yours it stops advertising, so the one that answers could be a neighbour's),
which is why pairing asks for the code: scanned in full, or its last four
characters typed.

**Starting:** two different events (`sibionics-research` `GS1-ECO2-protocol.md`
§7d, §7e).

* **A new sensor pack on a known transmitter** needs two commands, and Trio
  sends neither (**corrected 2026-12-15**, research §13). The official app ends the
  old session with `0x10` (stop) and starts the new one with `0x07 <unix time>`.
  `0x07` answers `01 00` when it starts a session and `00 04` while one runs.
  The transmitter, not the pack, owns the session: it does not end at 14 days,
  start on a new pack, or reset on a battery pull. Trio does both since
  2026-12-15: **End Sensor** sends `0x10`, and **Pair New Sensor** sends
  `0x07 <now>`, and only when no session runs (since 2026-12-27; before that it
  sent `0x10` first if one ran). The kit's new-session check still takes
  over a session the official app started.
  The cloud `sensor/bind/v2` only marks the pack used.
* **A brand-new transmitter** is started by the same `0x07 <now>`, which Trio
  sends (**corrected 2026-12-27**, `eco2-to-confirm.md` item 3). In the capture
  of the official app starting an unused transmitter, `F0 02` answered `ff` (no
  session) and `0x07` was the only start command, answered `01 00`. The four
  `0x05`/`0x04` frames once taken for a separate activation belong to a Medtrum
  pump on another connection in that capture. The transmitter has no notion of
  being unused: it only knows whether a session runs, so a new one needs nothing
  special.

## GS1 Eco (GS1-ECO2): wired in, running in Trio since 2026-12-01 23:46

The generation is chosen first in onboarding (`SibionicsGenerationSelectionView`,
after OmnipodKit's pod-type screen) and kept in `CGMManagerState.generation`. It
picks the engine variant (`eco2`), the scan filter (the advertised name: `P` + 5
digits + 3 capitals + 1 digit), and a pairing path with no NFC and no account.

* **Auth key:** the vendor constant is the GS3's own (`SibionicsRegistrationKey.gs3`,
  via `SibionicsSensorGeneration.eco2AuthKey`). It is vendor-wide as far as one
  account shows (`cgm-sibionics/.docs/eco2-to-confirm.md` item 1); a second
  account's key that differs fails as `.keyRejected`, and the constant then becomes
  a setting.
* **Battery:** the transmitter reports it on the standard Battery service
  (`180F`/`2A19`, read and notify), which the engine does not read. The manager
  reads it beside the engine on connect and every 15 minutes, shows it in a
  Transmitter section as High or Low, with no percentage, as the OEM app does. Low, and its alert, only once every read for an hour was 25 % or less (at least three reads); 25 % is the OEM app's own cut (`< 26`; `eco2-to-confirm.md` item 10). The percentage stays in the log.
* **New sensor, same transmitter:** a changed activation time (more than 10
  minutes) starts a new session: the old one is ended, both watermarks cleared,
  the transmitter paired again. Untested on hardware.
* **Battery change, to test when it runs out:** the vendor's guide says data is
  not lost on a battery change; the app's strings and an earlier note say a new
  battery starts a new session. Record the ordinal, the activation time Trio
  shows and the backfill before and after (`eco2-to-confirm.md` item 11).
* **Low battery, how the user knows** (2026-12-03, as G6SensorKit PR #9): a
  time-sensitive alert once an hour of reads says low; then, until reads of 60 %
  or more are confirmed three minutes on, **Transmitter Low** on the home screen (ranked below
  every other highlight) and a red-tinted warning row under Battery in
  settings. The low state is persisted and tied to the transmitter
  (`CGMManagerState.lowBatteryTransmitter`), so a relaunch keeps it and a new
  transmitter does not inherit it.
  **Seen 2026-12-20:** issued at 04:29, after an hour of 25 %. **Fixed in code,
  not yet on hardware:** a reconnect at 07:20 and another at 09:18 read a false
  100 % seconds after a 25 %, battery untouched, and that one read withdrew the
  warning for an hour each time. 4 of 46 connects from 15 to 22 Dec read 100
  first; why is unknown (a restart of the transmitter would explain it). A high
  read is now read again after three minutes, and only a second high one clears
  the warning. Before the warning is up, a high run shorter than that, ended by
  a lower read, is left out of the hour's highest (`sustained`), so a false 100
  no longer delays the alert by an hour.
* **Trend** (2026-12-03): the sensor sends none, and the OEM app's ported rule
  cannot be fed yet (item 12), so the kit derives its own
  (`SibionicsTrendEstimator`): a least-squares slope over the newest reading and
  the one-minute readings of the five minutes before it, at least four readings
  over three minutes, else no arrow. Flat under 1 mg/dL/min, diagonal from 1,
  straight from 2. The log marks it `trend=…(derived)`. Not compared with the
  OEM app's arrow.
* **Bench:** pairing on an iPhone and readings from ordinal 60 are done (below).
  Relaunch backfill works. Still owed: a Bluetooth toggle and out of range
  (`ecoprobe` can force a gap if the phone will not).
* **Expected differences:** Trio's value sits below the OEM app's
  early in a session (about 2.4 mmol/L at the first displayed minute, decaying over
  about two hours). Accuracy is unresolved; claim nothing. The full 47 h
  against the export show the gap does **not** fade after warm-up (below).

## GS1 Eco in Trio: the first 35 hours (2026-12-01 23:46 → 2026-12-03 10:27)

From the kit's logs, the OEM export (2026-12-01 11:44 → 2026-12-03 10:24) and a
G7 worn at the same time (Nightscout). Detail and scripts are in
`sibionics-research` (`GS1-ECO2-protocol.md` §11).

**What works:**

* Pairing with the vendor key worked. The first sweep from ordinal 1 dropped
  the warm-up and forwarded every five-minute reading from 11:44.
* Ordinals 60–2863 are contiguous and on time. Trio has every five-minute
  reading from 2026-12-01 11:44 to 2026-12-03 10:24, with no gap.
* Battery reads run every 15 minutes.

**Accuracy, the dosing gate (`eco2-to-confirm.md` item 4):**

* Trio forwards the wire value. Against the OEM screen it was equal on only 34
  of 561 readings, and 130 were 1.0 mmol/L or more apart (+2.4 … −2.8). The
  gap does not fade after warm-up.
* The OEM screen overshoots on falls: it drops 2–3 mmol/L below the wire, and
  a G7 worn alongside sided with the wire each time.
* Against the G7, both GS1 Eco series read proportionally low (wire: slope
  0.82, r 0.97). The wire was closer to the G7 than the OEM screen was over the
  full 47 h. Both count more time below 70 than the G7.
* Not safe to dose from until a same-site fingerstick comparison says which
  value is right.

**Kit defects found in the logs** (fixed 2026-12-03; the fixes ran on the
phone from 11:37, see *3 December on the fixed builds* below):

* **Fixed: a reading forwarded twice** (ordinal 805, 2026-12-02 00:09). A
  GS1-ECO2 engine sends every record of a backfill as a `Reading` event *and*
  returns the first batch as the command's outcome, and `backfill(after:)`
  ingested both. `alreadyForwarded` then looked only at the 12 samples kept in
  `state`, so the oldest of a 16-record batch passed it. Now the outcome is
  ingested only for a GS3 (whose engine sends history only there), and the
  check reads the in-memory samples (up to 100).
* **Fixed: every relaunch opened a second link** (4 of 4 relaunches). The
  host's `ReadReadings` arrived while the pair's `0x08` was still out, so the
  engine began a second session on a live link; the sensor refused the request
  in flight, which was logged as `Malformed(BadLength 5)`. In cgm-sibionics
  `424d9f0` a read covered by the request already out waits for its batch, an
  earlier one asks again on the same link, and an unexpected `0x08` status
  reply is logged as one.
* **Fixed: the whole backlog was re-swept on every relaunch** (about 50
  batches on day 2, 20,000 records by day 14). A new session's `0x08` now
  starts after the stored watermark (same commit). This also removes the brief
  "warming up" state after a relaunch, which came from the old ordinal-1
  batches.
* **Retracted: "no timeout on a GATT read".** Reads and writes time out after
  8 s (`SibionicsBLEPeripheral.defaultTimeout`). During the 00:05–00:31 gap
  nothing ran at all: no 90 s stall catch-up, no 6-minute signal-loss check, no
  8 s timeout. So the app was suspended or killed, not stuck in our code.
  What remains is an iOS fact: a suspended app whose sensor sends nothing is
  not woken.
* **Fixed: battery alert debouncing.** `2A19` ranged from 51 to 75 % over
  34 h, about 20 points down in a day and back overnight. The alert now goes by
  the highest read in the last hour, and only once there are three reads in it
  (`SibionicsTransmitterBattery.sustained`). The settings row shows only High or
  Low by the same rule; the "Replace soon" tier is gone.
* **Fixed: the log printed `mmol=?`** for this generation; it now prints the
  wire value.
* **Open, small:** the GS3 path re-issues `sensorExpired` on every app
  launch.

## 3 December on the fixed builds (11:37 → 15:00)

Five relaunches (11:37, 11:45, 12:48, 14:36, 14:49) on the builds with the
fixes above:

* **No second link:** no `Malformed(BadLength 5)` after 11:37 (two before it).
* **Resume after the watermark:** each relaunch read from the next ordinal,
  one record, no re-sweep, no warm-up flash. Ordinals 2236–3109 contiguous.
* **Four readings forwarded twice at 11:37**, the first launch of the fixed
  build: the old build stopped persisting the engine's session at 10:43, so the
  engine resumed from 2879 while the kit's watermark was 2932. The kit dropped
  37 resends, but the first 16-record batch passed `alreadyForwarded`, which
  after a relaunch sees only the 12 persisted samples. Trio's own 3.5-minute
  filter (`GlucoseStorage`) kept them out of its store. **Fixed:** the kit now
  persists the indices it forwarded over the last day
  (`CGMManagerState.forwardedSequences`) and checks them.
* **`00 03` is not only "not authenticated".** At 14:36 the relaunch came 26 s
  after ordinal 3112; the read "after 3112" asked for a record that did not
  exist yet, and the sensor answered `00 03`, which the engine reported as
  `refused: notPaired`. The next live record arrived on time and nothing was
  lost. The bench saw the same `00 03` for an unauthenticated read
  (`eco2-to-confirm.md` item 6), so it is a general refusal; the engine should
  not map it to "not paired" when the auth was acknowledged
  (`eco2-to-confirm.md` item 13).
* **Battery:** 54–63 %, High throughout; no alert.
* **Open, older than these logs:** after a relaunch the engine's watermark
  comes from storage without its clock, so a new pack whose ordinals restart
  below it would read as replays until they overtake it. The kit's own
  new-session check needs a published record to see the jump. Untested on
  hardware, like the rest of the new-pack path.

---

## Done: the GS3's end of wear (2026-11-29 02:08)

Trio Test was left running over the end, and the last logs and the export settle
`#12` and the `6` in `#19`:

* the last live record — seq 20160, **exactly 14 days** after the 2026-11-15
  02:08 activation — carried `dstate 6`; the engine logged `sensor state:
  expired`, issued the `sensorExpired` alert and withheld the value
  (`not forwarded: Past wear`);
* **no live record after that**, and the official app's export also ends at
  02:08, so a sensor produces nothing past wear;
* the sensor then **streamed its stored history** (seq 16970…20160) unprompted;
  the engine ignored it (`no request of ours open`);
* `dstate` never stayed `1`: it flipped to 6 in the record that announced the
  end, so the mapping is the sensor's own, not only the engine's clock.

Across the eleven days of logs (12 070 records) only `dstate` 1 and 6 were ever
seen, so 3, 4, 5 and 7 are still unseen.

## The export compared with the logs

* **Warm-up is 60 minutes**: activation 02:08 on 15 Nov, first official value
  03:08.
* **Every forwarded reading matches the app**: 2 311 readings from the switch to
  the Rust engine (20 Nov 22:08) to 02:03 on the last day, all equal in mmol/L,
  none different (2 196 live, 115 from history).
* **41 readings were lost in a mid-wear gap** (20 Nov 23:43 → 21 Nov 03:03),
  which turned out to be a bug in that build and is **already fixed**: the app
  was closed 3½ hours; on relaunch the sensor replayed its newest record and
  that build anchored its backfill request on it, so the gap never came. The
  request now starts from the last ingested sequence
  (`CGMManager+Reconnect.swift:64`), and the 22 Nov 9½-hour quit in the same
  logs backfilled 112 readings. Recorded as closed, not as an open item.
* **No credential in the logs**: the Rust driver prints no account id, no
  credential and no raw auth frame. Reading the account id out of a log is still
  the user's own check.

## Done: the end of wear, and a re-pair of the same sensor (2026-11-29)

What that session actually did, corrected: **no factory-new sensor was started.**
The expired sensor was ended in settings, then the *same* sensor was scanned and
re-paired. So this closes the end-of-wear observation and the kit behaviour, not
`#1`:

* **End Sensor works**, the sensor moves to **Previous Sensor** with its dates
  and **Session ended**, and the row survives what comes next.
* **The sensor does not switch off at the end of its wear.** Re-pairing it
  succeeded: it still advertises and authenticates, reports `dstate 6`, and
  produces no new readings. That is a fact about the device, not just our code.
* **No activation was sent** on that re-pair — the engine read the clock, saw it
  was past wear and refused to start it. So `#1` (a *factory-new* sensor started
  by this engine) is still open, and `#2` (what the sensor answers to a second
  activation) is still unobserved.

Three kit defects came out of the session and are fixed in `SibionicsKit`
(`main`, pushed 2026-11-29):

* **No way to pair again.** After End Sensor the settings screen said "Pair a
  sensor to start reading" but had no action for it: the onboarding is the
  pairing UI and was reachable only when no manager existed. The Manage section
  now shows exactly one action — **End Sensor** when a sensor is paired,
  **Pair Sensor** when none is.
* **Re-pairing claimed a start.** Pairing a sensor that was already running
  (the just-ended one) emitted `CgmEvent .sensorStart`, which tells the host a
  new session began. It now fires only when the engine's own
  `PairReport.startedSensor` says this pairing started one.
* **Pairing wiped the Previous Sensor row**, which came from a `history` array
  that hid the active sensor and dropped same-MAC entries on adopt. The store
  now keeps one `previous` record, replaced only when a different sensor is
  adopted, so ending and re-pairing the same sensor keeps the ended session
  visible — and A → B → A keeps A's first pairing date.

## The bench items, and what the 2026-11-29 probe settled

**`#18`, the deactivate command (`E0`) — sent, and it was refused.** With the
probe now able to send it (`SIB_DEACTIVATE=1`), `03 e0 00 1d` went to the
expired sensor and it answered `e0` with payload `00 04` — a result of 0, which
in this ack form reads as a refusal (auth answers `01 00`). Nothing changed:
`F0 0F` still said `0f 06`, the sensor kept advertising for 30 s after the probe
disconnected, and it re-authenticated on the next connect. So the remaining
question needs either `E1`, or `E0` on a sensor being replaced **before** end of
wear — and the reassuring part is that the driver never sends it.

**Tearing a sensor off the body is not worth trying.** The probe showed the
sensor **stops sampling at end of wear**: a history request from index 20161
came back as a terminator with no records, while it still advertised,
authenticated and answered `F0` queries. A pulled electrode could only show up
in new records, and there are none — the failure would have nowhere to appear.

**`#1`, a factory-new sensor started by this engine.** Still open, and only worth
doing if another GS3 is worn. If the next device is a GS1, `#1` waits and the GS1
list (`G1`–`G8` below) becomes the work.

Everything else is either settled or needs a *failing* sensor while it is still
inside its wear, which no test can schedule: `#10`, `#11`, `#19`'s remaining
codes, `#8`/`#9` (a sensor sold under another app, a server-issued odd id),
`#14`–`#17` (bookkeeping), and `#2`/`#5`/`#7` (only matter if a firmware
misbehaves).

## GS3: what blocks a dosing release

Moved to *What blocks a dosing release* at the top. Trio's SibionicsKit
reference has since moved off the Swift driver to this kit's `main`.

## GS1: what is landed, and where

Desk work only — **no GS1 sensor has been probed or captured**. Protocol:
`GS1-protocol-facts.md` in the private `sibionics-research` repository (frame,
RC4, ACK, all twelve request packets with the IPA builder address and the
Juggluco cross-check, the `0x08` record group, the on-phone algorithm's role).
That document is deliberately not published: the public repository carries the
code and the open questions only. What is missing: `.docs/gs1-to-confirm.md`
`G1`1–5.

Two commits on top of `main` in `cgm-sibionics`, tagged `gs1-desk-2026-11-29`;
nothing is pushed and no release is tagged:

```
main  80f4fdf  docs: attribute Juggluco explicitly, and the GS1 crates
      de9eb11  feat(gs1): crates, codec, protocol and the algorithm contract
      920f784  fix(gs3): declare the shared contract's new nominal field
      f2401bd  (origin/main)
```

The 26 per-unit commits behind those two were squashed so that no publishable
history contains the address-cited research document; each unit's report is
still in `.dungeon/*/reports/` (gitignored), and the plans are in the research
repository's `plans/`. Tests: 20 in `cgm-sibionics-codec` (+1 doc test), 52 in
`cgm-sibionics-gs1`.

What is deliberately still missing: no `static DRIVER`, no engine, no monitor,
no simulator, no FFI. `gs1/src/algorithm` can only report "no value"; a port or
an FFI shim to the vendor algorithm is its own project.

**Known red spot:** `cargo test -p cgm-sibionics` (the GS3 crate) fails in the
dev-dependency `tester-harness` (`Action::PublicKey` arm missing, `tester` repo,
`cgm-host-loop` branch). That is upstream of this workspace and unrelated to the
GS1 work, but it means the GS3 test suite cannot run here.

## GS1: what to gather, and what each thing settles

The GS1 list is different in kind from the GS3 one: the driver is not in anyone's
hand, so none of these are "confirm what works" — they are "produce the first
evidence".

| # | Gather | Settles | How | Risk |
|---|---|---|---|---|
| G1 | A passive capture of the **official GS1 app** doing one auth, one activation, one time update, one data request, one device-info query and one backfill | The cmdId → opcode dispatch per product (`G1`1), what activation carries (`G1`2), ACK status meanings, and whether the app polls or the sensor pushes | PacketLogger or Android btsnoop, on a spare phone with a **spare** sensor | low if the sensor is not the one on the arm |
| G2 | `productType` and `boardUseType` values in the field, and which data command each uses (`0x08`, `0x0A`, `0x3E`, or the old `AA 55`) | `G1`1, `G1`5: one variant per product claimed, three data paths unassigned | Settings/about screen of the official app per product, cross-checked in the capture | none |
| G3 | The 16 bytes the app hands to RC4 from `__bss` (`0x10077c530`) | `G1`4: whether GS1's key per app family is the GS3 ASCII key (`THE544U0TYITE461`, `LQSS54U0RURUA99J`, `GKSHGDU0TYA456G4`) | Log or breakpoint on a **test** phone; or read the assembly that fills that pool | low, but it is a credential — keep it out of shared logs |
| G4 | Where `sensitivity` comes from (the box, the link code, the app) and what the app sends at activation | `G1`2, `G1`5: `activate` vs `activate+arithmetic` and the `param` value | The capture plus the app's product setup screen | none |
| G5 | The `0x08` item's `extra` and the group's `sign`, matched against `GJGS1GlucoseBoardDataModel`'s five per-reading fields | `G1`3: where trend and the three warnings sit. Desk half: read the app's `cmdAnalysisWithData:` parser | Capture + the parser read | none |
| G6 | Which algorithm version each product runs (`MyAlgorithmObjectV110/111/112/112F/116A`), plus a `getJsonAlgorithmContext` dump and the official app's mmol/L for the same indices | The algorithm port's shape and its validation corpus; the only way to check a port reading-by-reading | The capture plus an exported app log per product | none |
| G7 | Timing on hardware: index cadence, warm-up length, wear length, end-of-life behaviour, `reindex` meaning, `numOfUnreceived` | The monitor's parameters for GS1, and the "14 days / 60 min warm-up" assumptions carried over from GS3 | One worn GS1 sensor, read by the official app and by a probe | medium: a worn sensor, read-only |
| G8 | Firmware and product identification strings (V1/V2) on a real sensor | Honest `matches()` and variant picking; refusing what this crate cannot drive | Read the `180A` characteristics with a probe | low |

G1 and G3 are the two that unblock everything else: with a capture and the key,
the twelve request packets stop being "read from the app" and become evidence.

Not to be done: any activation attempt on a **worn** sensor, any `0x10` (stop)
send, and any test whose failure costs someone their sensor.

## Done

* **GS1 Eco, 1–3 Dec:** pairing with the vendor key and no cloud; contiguous
  readings from the first hour; relaunch resumes after the watermark on one
  link; persisted forwarded indices stop duplicates; derived trend; battery
  High/Low with a sustained-low alert, home-screen **Transmitter Low** and a
  settings warning; G7-style onboarding (code scanned or typed, search screen);
  per-model placement guide; the CGM listed as one "Sibionics" entry with
  GS1 Eco and GS3 as models.
* **GS3, 20–22 Nov (Rust engine):** values identical to the official app's export
  in mmol/L (mg/dL up to 1 higher on ~58 % of readings, kept on purpose);
  switch-over from the Swift driver with no gap or duplicate; a 9½-hour gap
  backfilled complete (112 readings, one batch, no duplicates); arrows are the
  sensor's own trend code; a refused account id shows **Comm. Error** and
  recovers; signal loss at 20 minutes with a 2-minute launch grace; the sensor's
  own `dstate` drives failed/expired/temporary; **Previous Sensor** kept.
* **GS1, 29 Nov (desk):** the crates and the facts document; checksum, RC4,
  frame reader; the twelve request packets and the ACK table; the `0x08` record
  group; the GATT surface; the algorithm contract with a `NotImplemented` impl;
  reply classification.

## Open, not blocking

* **A temporary-issue status** of its own (guideline Q18). GS1 needs it just as
  much: its "temporary" state is derived per reading, and today the vocabulary
  cannot express it.
* **Battery and crashes** over normal use: glance at Settings → Battery and the
  analytics crash list now and then.
* **`Cargo.lock` is gitignored** in `cgm-sibionics`, so a stale local lock hides
  dependency drift (it hid the `Variant::nominal` break until a fresh worktree
  resolved). Pin the shared crates or commit the lock.
* **The `codec` crate's home:** it is workspace-internal until `proto-util`
  exists upstream (guideline 03, recorded deviation).

## Out of scope

* **GS1 Pro / GS1-M / GS1-3E as variants** until G2 says whether they differ in
  protocol material rather than name.
* **The `AA 55` stack** (V1 class): implemented nowhere, one product class uses
  it. Decide only when a product is known (`G1`5).
* **V2 firmware** (both generations): detected and refused.
* **Calibration:** the GS3 V3 protocol has none; GS1's sensitivity is not a
  per-reading calibration.
* **Stopping a sensor:** known for both, never sent; irreversible and both end
  by themselves.

## On accuracy

The GS3 driver computes no glucose: the value is the sensor's own, passed through
unchanged, so any accuracy figure is the sensor's. GS1 inverts the problem — the
sensor sends raw current and temperature and the **phone computes the value**,
which is why its algorithm is a project of its own and why G6 exists. Until that
port exists and is checked reading-by-reading against the official app, a GS1
driver cannot report a glucose value at all, and this crate is built so that it
cannot pretend to.
