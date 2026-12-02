import LidoSRv3.Audit.Guarantees.PAddress1TransferAndClaim

/-!
# Kernel-checked non-vacuity witnesses

Every conditional theorem or abstract premise structure registered for Lido SRv3
must be accompanied by a concrete inhabitation witness here (with zero `sorry`
and zero `native_decide`). If a premise structure is contradictory (as the
retired `LiveRenaming` was for `a₁ ≠ a₂`), Lean's kernel refuses to build its
witness.
-/

namespace LidoSRv3.Tests.NonVacuityWitnesses

open _root_.Verity
open LidoSRv3.Audit.Verity.AddressClaimBatchTx
open LidoSRv3.Audit.Verity.AddressTransferTx
open LidoSRv3.Audit.Guarantees.PAddress1TransferAndClaim

/-- Non-vacuity witness for `P-ADDRESS-1` live transfer-and-claim:
re-exports `transfer_and_claim_concrete_witness` on concrete distinct nonzero
addresses (`alice = 1`, `bob = 2`, `recipient = 100`). -/
abbrev p_address_1_transfer_and_claim_non_vacuous :=
  transfer_and_claim_concrete_witness

end LidoSRv3.Tests.NonVacuityWitnesses
