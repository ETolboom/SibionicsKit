# Open items

The work list between this kit and a driver someone can dose from. State as of
**2026-11-29 02:20 CET** (GS1 Eco sections: 2026-12-03), two generations at once: the **GS3** is the one on the
arm and still needs its last hardware confirmations; the **GS1** has a full
desk-derived protocol and no hardware evidence at all, so its list is "what to
gather", not "what to confirm".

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
* **Bench:** pairing on an iPhone and readings from ordinal 60 are done (below).
  Still owed: a Bluetooth toggle to exercise reconnect and backfill. The
  relaunches so far did backfill, but they forwarded one reading twice (below).
* **Expected differences:** no trend arrow; Trio's value sits below the OEM app's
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

**Kit defects found in the logs** (fixed 2026-12-03, unit-tested; not yet run
on a phone):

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

1. `#1` if another GS3 is worn; `#19`'s remaining codes need a sensor that fails
   *during* its wear. `#18` has an answer, just not the last one.
2. A few days of open loop on the new sensor, comparing Trio's recommendations
   with the official app and judgement, before closing the loop.
3. **Remove the extra diagnostic logging** once these tests are done: the
   engine logs every record, history page and ack (`b6fb12f`), and this kit
   logs every reading with its decision (`372b596`). Keep what the runbook
   relies on: `sensor status`, `not forwarded:`, `flushing … backfilled`,
   `activating sensor`, `auth refused`.
4. **Release mechanics:** write `cgm-sibionics`' CHANGELOG and tag `main`; point
   this kit at the tag instead of a local checkout; move Trio's SibionicsKit
   reference off the Swift driver (`c73dbda`) to the Rust kit's `main`.
5. **Licence:** `cgm-sibionics` is AGPL-3.0-or-later, this kit MIT. Whether that
   ships inside Trio on the App Store is open (cgm-sibionics README, Q8).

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
