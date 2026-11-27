#!/usr/bin/env python3
"""Validate all contract fixtures against the JSON Schema."""
import json
import sys

SCHEMA_PATH = "contract/acoustic_data_contract.schema.json"
FIXTURES = [
    "contract/fixtures/01_normal_reliable_scan.json",
    "contract/fixtures/02_low_confidence_material.json",
    "contract/fixtures/03_failed_scan_silent_mic.json",
    "contract/fixtures/04_insufficient_rt60_decay.json",
    "contract/fixtures/05_diagnostic_clipping_warnings.json",
]


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


try:
    import jsonschema
except ImportError:
    print("ERROR: 'jsonschema' not installed. Run: pip install jsonschema")
    sys.exit(2)

schema = load(SCHEMA_PATH)
validator = jsonschema.Draft7Validator(schema)

all_ok = True
for path in FIXTURES:
    data = load(path)
    errors = list(validator.iter_errors(data))
    if errors:
        all_ok = False
        print("FAIL " + path)
        for e in errors:
            loc = ".".join(str(p) for p in e.absolute_path) or "(root)"
            print("  - [" + loc + "] " + e.message)
    else:
        print("OK   " + path)

sys.exit(0 if all_ok else 1)
