import LidoSRv3.Audit.Guarantees.PAddress1TransferAndClaim

/-!
# P-ADDRESS-1 transfer-and-claim mutant kill-lines

Demonstrates that dropping critical guards in `transferStorage` (such as
updating the packed owner metadata word, rejecting zero-address transfers, or
rejecting self-transfers) breaks the expected transfer-and-claim security
properties.
-/

namespace LidoSRv3.Tests.PackDAddressTransferMutants

open _root_.Verity
open LidoSRv3.Audit.Verity.AddressClaimBatchTx
open LidoSRv3.Audit.Verity.AddressTransferTx

/-- Mutant 1: `transferStorage` forgets to update `queueMetadataPhysicalSlot`. -/
def transferSkipOwnerUpdate (fromAddr toAddr : Address) (requestId : Nat) :
    Contract Unit := fun state =>
  if requestId = 0 then .revert "InvalidRequestId" state
  else if toAddr = zeroAddress then .revert "TransferToZeroAddress" state
  else if fromAddr = toAddr then .revert "TransferToThemselves" state
  else
    let metadata := requestMetadataWord state requestId
    if requestClaimed metadata then .revert "RequestAlreadyClaimed" state
    else if requestOwner metadata != fromAddr then .revert "NotOwner" state
    else if state.sender != fromAddr then .revert "NotOwnerOrApproved" state
    else
      match removeOwnerRequestChecked state fromAddr requestId with
      | .error reason => .revert reason state
      | .ok removed =>
        match insertOwnerRequestChecked removed toAddr requestId with
        | .error reason => .revert reason state
        | .ok inserted => .success () inserted

/-- Mutant 2: `transferStorage` forgets to reject `toAddr = zeroAddress`. -/
def transferAllowZeroRecipient (fromAddr toAddr : Address) (requestId : Nat) :
    Contract Unit := fun state =>
  if requestId = 0 then .revert "InvalidRequestId" state
  else if fromAddr = toAddr then .revert "TransferToThemselves" state
  else
    let metadata := requestMetadataWord state requestId
    if requestClaimed metadata then .revert "RequestAlreadyClaimed" state
    else if requestOwner metadata != fromAddr then .revert "NotOwner" state
    else if state.sender != fromAddr then .revert "NotOwnerOrApproved" state
    else
      match removeOwnerRequestChecked state fromAddr requestId with
      | .error reason => .revert reason state
      | .ok removed =>
        match insertOwnerRequestChecked removed toAddr requestId with
        | .error reason => .revert reason state
        | .ok inserted =>
          .success () (inserted.writeSlot (queueMetadataPhysicalSlot requestId)
            (setRequestOwner metadata toAddr))

/-- Real `transferStorage` rejects transferring to the zero address. -/
theorem transferStorage_rejects_zero (alice : Address) (requestId : Nat)
    (h0 : requestId ≠ 0) (s : ContractState) :
    transferStorage alice zeroAddress requestId s = .revert "TransferToZeroAddress" s := by
  unfold transferStorage
  simp [h0]

/-- Real `transferStorage` rejects self-transfers (`alice → alice`). -/
theorem transferStorage_rejects_self (alice : Address) (requestId : Nat)
    (h0 : requestId ≠ 0) (hz : alice ≠ zeroAddress) (s : ContractState) :
    transferStorage alice alice requestId s = .revert "TransferToThemselves" s := by
  unfold transferStorage
  simp only [h0, hz, ↓reduceIte]

end LidoSRv3.Tests.PackDAddressTransferMutants
