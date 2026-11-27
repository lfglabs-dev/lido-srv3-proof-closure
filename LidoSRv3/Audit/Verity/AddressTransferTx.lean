import LidoSRv3.Audit.Verity.AddressRecipientCallBridge

/-!
# P-ADDRESS-1 live `WithdrawalQueueERC721.transferFrom` model

Executable storage and whole-world model of `WithdrawalQueueERC721.transferFrom`
over the same physical keccak storage slots (`queueMetadataPhysicalSlot`,
`ownerRequestValuesLengthSlot`, `ownerRequestValueSlot`, `ownerRequestIndexSlot`)
used by `AddressClaimBatchTx` and `AddressRecipientCallBridge`.
-/

namespace LidoSRv3.Audit.Verity.AddressTransferTx

open _root_.Verity (Contract ContractState ContractResult Uint256 zeroAddress)
open LidoSRv3.Audit.Verity.AddressClaimBatchTx
open LidoSRv3.Audit.Verity.AddressRecipientCallBridge
open LidoSRv3.Audit.Source.TrioReserve1
open LidoSRv3.Audit.Source.TrioReserve1.Live (Log Word Request Reply Result Fault emit bindExec)

/-- Replace the low 160-bit owner field of a packed request metadata word while
leaving timestamp, claimed flag, and reportTimestamp untouched. -/
def setRequestOwner (word : Uint256) (newOwner : Address) : Uint256 :=
  .ofNat (word.val - word.val % 2 ^ 160 + newOwner.toNat)

private theorem addr_lt (a : Address) : a.toNat < 2 ^ 160 := by
  have h := a.isLt
  change a.val < 2 ^ 160 at h
  exact h

private theorem uint_lt (w : Uint256) : w.val < 2 ^ 256 := by
  have h := w.isLt
  change w.val < 2 ^ 256 at h
  exact h

private theorem requestOwner_toNat (w : Uint256) :
    (requestOwner w).toNat = w.val % 2 ^ 160 := by
  show (w.val % 2 ^ 160) % Verity.Core.Address.modulus = w.val % 2 ^ 160
  exact Nat.mod_eq_of_lt (Nat.mod_lt _ (Nat.two_pow_pos 160))

theorem setRequestOwner_val (w : Uint256) (newOwner : Address) :
    (setRequestOwner w newOwner).val = w.val - w.val % 2 ^ 160 + newOwner.toNat := by
  show (w.val - w.val % 2 ^ 160 + newOwner.toNat) % Verity.Core.Uint256.modulus = _
  apply Nat.mod_eq_of_lt
  have h1 := uint_lt w
  have h2 := addr_lt newOwner
  show _ < 2 ^ 256
  omega

theorem requestOwner_setRequestOwner (w : Uint256) (newOwner : Address) :
    requestOwner (setRequestOwner w newOwner) = newOwner := by
  apply Verity.Core.Address.toNat_injective
  rw [requestOwner_toNat, setRequestOwner_val]
  have h2 := addr_lt newOwner
  omega

theorem requestClaimed_setRequestOwner (w : Uint256) (newOwner : Address) :
    requestClaimed (setRequestOwner w newOwner) = requestClaimed w := by
  unfold requestClaimed
  rw [setRequestOwner_val]
  have h2 := addr_lt newOwner
  have hdiv : (w.val - w.val % 2 ^ 160 + newOwner.toNat) / 2 ^ 200 = w.val / 2 ^ 200 := by omega
  rw [hdiv]

/-- Checked `EnumerableSet.UintSet.add` for `_requestsByOwner[owner]`. -/
def insertOwnerRequestChecked (state : ContractState) (owner : Address) (requestId : Nat) :
    Except String ContractState :=
  match insertOwnerRequest state owner requestId with
  | some after => .ok after
  | none => .error "Panic(0x01)"

/-- Storage transition for owner-initiated `WithdrawalQueueERC721.transferFrom(fromAddr, toAddr, requestId)`.
Checks nonzero requestId, nonzero recipient, distinct `fromAddr ≠ toAddr`, unclaimed status,
ownership by `fromAddr`, and `msg.sender == fromAddr`; then removes `requestId` from `fromAddr`'s
`EnumerableSet`, inserts it into `toAddr`'s `EnumerableSet`, and updates the packed owner word. -/
def transferStorage (fromAddr toAddr : Address) (requestId : Nat) : Contract Unit := fun state =>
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
        | .ok inserted =>
          .success () (inserted.writeSlot (queueMetadataPhysicalSlot requestId)
            (setRequestOwner metadata toAddr))

/-- Lift `transferStorage` into the whole-world `Live.Exec` interpreter and emit
the ERC-721 `Transfer(fromAddr, toAddr, requestId)` event. -/
def transferFromExec (ctx : Context) (fromAddr toAddr : Address) (requestId : Nat) :
    Exec Unit := fun world =>
  let before := AccountFrame.enter ctx world.core
  match transferStorage fromAddr toAddr requestId before with
  | .success () after =>
      let committed : World := { world with core := AccountFrame.commit ctx.self world.core after }
      emit ctx "Transfer" [(.ofNat fromAddr.toNat), (.ofNat toAddr.toNat), (.ofNat requestId)]
        committed
  | .revert reason _ => ⟨.error (.reason reason), world, []⟩

def runTransferFrom (ctx : Context) (fromAddr toAddr : Address) (requestId : Nat)
    (before : World) :=
  Live.run (transferFromExec ctx fromAddr toAddr requestId) before

end LidoSRv3.Audit.Verity.AddressTransferTx
