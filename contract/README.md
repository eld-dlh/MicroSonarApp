# MicroSonarApp — Acoustic Data Contract

This directory contains the versioned JSON data contract between the
**MicroSonarApp Android acoustic engine** (`SonarEngine.kt` / `GameAcousticApi.kt`)
and a future **Godot game consumer**.

---

## Directory structure

```
contract/
├── README.md                          ← this file
├── acoustic_data_contract.schema.json ← JSON Schema draft-07 (authoritative)
├── validate_fixtures.py               ← Python validation helper script
└── fixtures/
    ├── 01_normal_reliable_scan.json         ← success, healthy baseline
    ├── 02_low_confidence_material.json      ← success, uncertain ML material
    ├── 03_failed_scan_silent_mic.json       ← failure: SILENT_MIC
    ├── 04_insufficient_rt60_decay.json      ← success, unreliable RT60
    └── 05_diagnostic_clipping_warnings.json ← success, three quality warnings
```

For full field documentation see [`ACOUSTIC_DATA_CONTRACT.md`](../ACOUSTIC_DATA_CONTRACT.md) in the repo root.

---

## Contract version

**Current: `1.0.0`** (semantic versioning)

| Change type | Version bump | Rule |
|---|---|---|
| Adding an optional field | PATCH | `1.0.x` |
| Adding a required field | MINOR | `1.x.0` |
| Removing or renaming a field | MAJOR | `x.0.0` |

> [!IMPORTANT]
> The Godot consumer **must** reject any payload whose MAJOR version differs from
> its own compiled version. MINOR/PATCH differences are backward compatible.

---

## How to validate

Requires Python 3.8+ and the `jsonschema` library.

**Install once:**
```powershell
pip install jsonschema
```

**Validate all fixtures:**
```powershell
cd <repo-root>
python contract/validate_fixtures.py
```

Expected output:
```
OK   contract/fixtures/01_normal_reliable_scan.json
OK   contract/fixtures/02_low_confidence_material.json
OK   contract/fixtures/03_failed_scan_silent_mic.json
OK   contract/fixtures/04_insufficient_rt60_decay.json
OK   contract/fixtures/05_diagnostic_clipping_warnings.json
```

Exit code `0` = all pass. Exit code `1` = one or more failures (errors printed inline).

**Validate a single file:**
```powershell
python -m jsonschema -i contract/fixtures/01_normal_reliable_scan.json contract/acoustic_data_contract.schema.json
```

---

## Fixtures

| File | Scenario | `scan_status.outcome` | Notable feature |
|---|---|---|---|
| `01_normal_reliable_scan.json` | Bedroom, good signal | `success` | Baseline — `is_reliable: true` |
| `02_low_confidence_material.json` | Unknown surface mix | `success` | `material_confidence: 0.23` (near random) |
| `03_failed_scan_silent_mic.json` | Mic too quiet | `failure` | `signal_quality` present; all measurements `null` |
| `04_insufficient_rt60_decay.json` | Heavily damped room | `success` | `rt60_status: "insufficient_decay"`, `is_reliable: false` |
| `05_diagnostic_clipping_warnings.json` | Clipping + peak at start | `success` | `rt60_clipped: true`, `dims_plausible: false` |

> [!NOTE]
> `_fixture_description` keys in fixture files are human documentation only.
> They are permitted by the schema (`additionalProperties: false` applies only
> to fields that production code generates — `_fixture_description` is explicitly
> listed as an optional string in `properties`). Do **not** include
> `_fixture_description` in production payloads.

---

## Adding a new fixture

1. Copy the closest existing fixture as a starting point.
2. Fill all required fields per the schema.
3. Run `python contract/validate_fixtures.py` — it must exit `0`.
4. Describe the scenario in the `_fixture_description` key.
5. Add a row to the fixtures table above.

---

## Suggested additional fixtures (not yet written)

| Priority | Scenario | Key fields |
|---|---|---|
| High | `HARDWARE_INIT_FAILED` failure | `signal_quality: null`, all measurement sections `null` |
| Medium | `TIGHT_CORRIDOR` environment tier | `rt60_seconds < 0.2`, `environment_tier: "TIGHT_CORRIDOR"` |
| Medium | `LARGE_HALL` environment tier | `rt60_seconds` 0.8–1.5, `environment_tier: "LARGE_HALL"` |
| Low | `NO_REFLECTION` failure | matched filter returned < 1e-6; `signal_quality` present |

---

## Transport (not specified here)

This contract defines the **JSON payload shape only**. The transport mechanism
(Android Intent extra, HTTP POST, file polling, Bluetooth, Godot HTTP client)
is intentionally left to the integration layer and is not constrained by this
schema.

---

## Limitations

- The schema's `if/then` block requires `signal_quality`, `dsp_features`,
  `acoustic_characteristics`, `ml_estimates`, and `game_profile` to be **non-null**
  when `scan_status.outcome = "success"`. JSON Schema draft-07 `if/then` without
  `else` does not constrain failure payloads — they may leave all measurement
  sections `null` without schema error.
- `volume_m3` is not independently constrained by the schema; it is derived
  as `width_m * length_m * height_m` by the Android serialiser. The schema
  does not enforce this arithmetic relationship.
