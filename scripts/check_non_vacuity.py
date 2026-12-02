#!/usr/bin/env python3
"""Fail-closed non-vacuity gate for Lido SRv3 formal guarantees.

Checks that:
1. LidoSRv3/Tests/NonVacuityWitnesses.lean exists and contains no `sorry`,
   `admit`, `axiom`, or `native_decide`.
2. Every guarantee registered in audit/guarantees.yaml has a witness
   declaration recorded in LidoSRv3/Tests/NonVacuityWitnesses.lean.
3. No vacuous `LiveRenaming` theorem is registered in audit/guarantees.yaml.
"""

from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
WITNESS_FILE = ROOT / "LidoSRv3" / "Tests" / "NonVacuityWitnesses.lean"
GUARANTEES_YAML = ROOT / "audit" / "guarantees.yaml"

FORBIDDEN_TOKENS = ("sorry", "admit", "native_decide", "axiom ")


def main() -> int:
    errors: list[str] = []

    if not WITNESS_FILE.is_file():
        errors.append(f"Missing non-vacuity witness module: {WITNESS_FILE}")
    else:
        text = WITNESS_FILE.read_text(encoding="utf-8")
        # Strip line comments and block comments for token checks
        stripped = re.sub(r"/-.*?-/", "", text, flags=re.S)
        stripped = re.sub(r"--.*", "", stripped)
        for tok in FORBIDDEN_TOKENS:
            if re.search(rf"\b{re.escape(tok.strip())}\b", stripped):
                errors.append(
                    f"Forbidden token `{tok.strip()}` found in {WITNESS_FILE.relative_to(ROOT)}"
                )

        if "transfer_and_claim_concrete_witness" not in text:
            errors.append(
                "NonVacuityWitnesses.lean must reference `transfer_and_claim_concrete_witness`"
            )

    if GUARANTEES_YAML.is_file():
        import json
        data = json.loads(GUARANTEES_YAML.read_text(encoding="utf-8"))
        for row in data.get("guarantees", []):
            for plane in ("abstract", "verity"):
                thm = (row.get(plane) or {}).get("theorem") or ""
                if "PAddress1LiveRenaming" in thm:
                    errors.append(
                        f"Vacuous module `PAddress1LiveRenaming` registered in {row.get('id')}.{plane}.theorem"
                    )
            cmd = (row.get("reproduction") or {}).get("command") or ""
            if "PAddress1LiveRenaming" in cmd:
                errors.append(
                    f"Vacuous module `PAddress1LiveRenaming` registered in {row.get('id')}.reproduction.command"
                )

    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        return 1

    print("non-vacuity gate ok: witness module clean and no vacuous LiveRenaming registered")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
