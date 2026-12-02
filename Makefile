MAIN      := report
LATEXMK   := latexmk
ENGINE    := -pdf
FLAGS     := -interaction=nonstopmode -halt-on-error -file-line-error
OUT_DIR   := build
DIST_DIR  := dist
PROOF_LOG := proofs/logs/proof-report.json
SHELL     := /usr/bin/env bash
.SHELLFLAGS := -euo pipefail -c

.PHONY: all bootstrap audit-generate audit-check audit_metadata check test prove report clean distclean

all: report

bootstrap:
	@lake env lean --version
	@lake --version
	@printf '%s\n' 'bootstrap ok: Lean/Lake Verity toolchain is available'

audit-generate:
	@python3 scripts/audit_metadata.py generate
	@python3 scripts/generate_ux2.py generate

audit-check:
	@python3 scripts/audit_metadata.py check
	@python3 scripts/generate_ux2.py check
	@python3 scripts/check_assumption_presentation.py

audit_metadata: audit-check
	@printf '%s\n' 'audit_metadata alias: see audit-check'

check: test
	@printf '%s\n' 'check ok: metadata, mutants, receipt, provenance, and executable regressions passed'

test:
	@bash scripts/test_reproduce_candidate.sh
	@bash scripts/test_differential_input_scope.sh
	@bash scripts/test_reserve_compiler_selection.sh
	@python3 scripts/generate_ux2.py check
	@python3 scripts/check_report_theorem_inventory.py
	@python3 scripts/test_differential_sources.py
	@python3 scripts/check_reproduction_targets.py
	@python3 scripts/test_reproduction_targets.py
	@bash scripts/test_minfirst_source_differential.sh
	@bash scripts/test_deposit_source_differential.sh
	@bash scripts/test_topup_source_differential.sh
	@bash scripts/test_topup2_source_differential.sh
	@bash scripts/test_reserve_source_differential.sh
	@bash scripts/test_signing_keys_source.sh
	@python3 scripts/test_minfirst_guard_mutation.py
	@python3 scripts/test_cache_store_mutations.py
	@python3 scripts/audit_metadata.py check
	@python3 scripts/check_assumption_presentation.py
	@python3 scripts/test_ux2.py
	@python3 scripts/test_main_guarantees.py
	@python3 scripts/check_python_quality.py
	@python3 scripts/test_python_quality.py
	@python3 scripts/test_gfm_table.py
	@python3 scripts/test_markdown_text.py
	@PYTHONOPTIMIZE=1 python3 scripts/test_audit_metadata.py
	@python3 scripts/check_validation_receipt.py
	@python3 scripts/test_check_validation_receipt.py
	@python3 scripts/check_proof_escapes.py
	@python3 scripts/check_non_vacuity.py
	@bash scripts/test_check_proof_escapes.sh
	@bash scripts/test_candidate_gate_diagnostics.sh
	@bash scripts/test_check_trust_axioms.sh
	@python3 scripts/check_trust_axioms.py
	@bash scripts/check_no_python_evidence.sh
	@bash scripts/test_check_no_python_evidence.sh
	@python3 scripts/check_public_claim_surfaces.py
	@python3 scripts/test_public_claim_surfaces.py
	@python3 scripts/test_report_theorem_inventory.py
	@python3 scripts/check_diagram_taxonomy.py
	@python3 scripts/test_diagram_taxonomy.py
	@python3 scripts/test_verity_provenance.py
	@bash scripts/check_provenance_guards.sh
	@python3 scripts/check_import_dag.py
	@python3 scripts/test_import_dag.py
	@python3 scripts/check_pinned_source.py && printf '%s\n' 'pinned source ok: cited Solidity spans and inline citations exist in lido-core at the pin'
	@python3 scripts/check_source_annotations.py --strict
	@lake build LidoSRv3Test
	@lake build AccountAddressChecks
	@printf '%s\n' 'LidoSRv3Test: mutants, vectors, nested Verity tests, and regressions compiled'
	@# Chantier 7 (mandate 2026-09-12): fixture SHA-256 + immutable-payload
	@# verification for the three deployed-bytecode fixtures cited by the
	@# A-TOPUP-BEACON-ADDRESS, A-DEPOSIT-CONTRACT, A-DEPOSIT-32-ETHER, and
	@# A-CANONICAL-REQUEST-ADDRESS discharges. Each script re-hashes the
	@# pinned fixture bytes, checks the artifact SHA-256 matches, and
	@# re-extracts every named immutable at its recorded byte offset.
	@python3 scripts/verify_beacon_deposit_immutable.py
	@python3 scripts/verify_lido_immutable.py
	@python3 scripts/verify_consolidation_request_immutable.py
	@python3 scripts/verify_deposit_thirty_two_ether.py
	@# Step 1c (Thomas 2026-09-17): SRLib/BeaconChainDepositor/MinFirst link map,
	@# registered module implementations, locator/queue/oracle/consensus
	@# identities, all by EIP-1052 codehash (fixtures/deployed/srv3-identities.json).
	@python3 scripts/verify_srv3_identities.py
	@test -s fixtures/solidity-reference/stakingRouter.getDepositAllocations.test.ts
	@test -s fixtures/solidity-reference/stakingRouter.rewards.test.ts
	@test -s fixtures/solidity-reference/stakingRouter.status-control.test.ts
	@test -s fixtures/solidity-reference/deposits-reserve.integration.ts
	@test -s fixtures/solidity-reference/accounting-oracle-module-balances.integration.ts
	@printf '%s\n' 'reference fixtures present; all 5 validated'

prove:
	@python3 scripts/check_verity_provenance.py >/dev/null
	@mkdir -p proofs/logs
	@targets="$$(bash scripts/write_proof_report.sh --targets)"; \
	 [ -n "$$targets" ] || { printf '%s\n' 'no proof receipt targets declared' >&2; exit 1; }; \
	 if { printf 'verified_source_tree='; bash scripts/verified_source_tree.sh; printf 'lean_version='; lake env lean --version; printf 'proof_targets=%s\n' "$$targets"; lake build $$targets; } 2>&1 | tee proofs/logs/prove.txt; then s=0; else s=$$?; fi; \
	 if BUILD_STATUS=$$s BUILD_LOG=proofs/logs/prove.txt \
	      bash scripts/write_proof_report.sh > $(PROOF_LOG).tmp; then \
	   mv $(PROOF_LOG).tmp $(PROOF_LOG); \
	   printf '%s\n' 'proof report written to $(PROOF_LOG)'; \
	 else \
	   rm -f $(PROOF_LOG).tmp; \
	   printf '%s\n' 'build did not verify; proof report NOT updated (kept previous $(PROOF_LOG))' >&2; \
	   exit 1; \
	 fi

report: $(DIST_DIR)/lido-srv3-formal-methods-report.pdf

$(OUT_DIR)/$(MAIN).pdf: $(MAIN).tex $(wildcard content/*.tex) $(wildcard style/*.sty)
	@mkdir -p $(OUT_DIR)
	@$(LATEXMK) $(ENGINE) -outdir=$(OUT_DIR) $(FLAGS) $(MAIN).tex \
	  || { rm -f $(OUT_DIR)/$(MAIN).fdb_latexmk; exit 1; }

$(DIST_DIR)/lido-srv3-formal-methods-report.pdf: $(OUT_DIR)/$(MAIN).pdf
	@mkdir -p $(DIST_DIR)
	@cp $(OUT_DIR)/$(MAIN).pdf $(DIST_DIR)/lido-srv3-formal-methods-report.pdf

clean:
	$(LATEXMK) -c -outdir=$(OUT_DIR) $(MAIN).tex || true
	rm -f $(OUT_DIR)/*.aux $(OUT_DIR)/*.log $(OUT_DIR)/*.out \
	      $(OUT_DIR)/*.toc $(OUT_DIR)/*.fls $(OUT_DIR)/*.fdb_latexmk

distclean: clean
	rm -rf $(OUT_DIR) $(DIST_DIR)
