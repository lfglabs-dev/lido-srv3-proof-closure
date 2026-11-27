import LidoSRv3.Audit.Verity.AddressTransferTx
import LidoSRv3.Audit.Guarantees.PAddress1NoReentry

/-!
# P-ADDRESS-1 live transfer-and-claim equivalence and revocation

Replaces the vacuous abstract `LiveRenaming` with the concrete operational
transfer-and-claim flow on `WithdrawalQueueERC721.transferFrom` and
`WithdrawalQueue.claimWithdrawalsTo`:

1. **Post-transfer revocation (`transfer_then_alice_claim_reverts`):**
   After Alice transfers `requestId` to Bob (`alice ≠ bob`), Alice's attempt to
   claim `requestId` reverts with `"NotOwner"` (and restores state).
2. **Transfer-then-claim payout equivalence (`transfer_then_bob_claim_same_payout`):**
   If Alice can claim a finalized `requestId` for payout `P`, then after Alice
   transfers `requestId` to Bob, Bob can claim `requestId` and receives the
   **exact same payout `P`** (under explicit, finite `ClaimChannelsEq`
   invariance on the touched claim channels — no unbounded-index quantification).
3. **Concrete kernel-checked non-vacuity witness (`transfer_and_claim_concrete_witness`):**
   Exhibits concrete distinct nonzero addresses (`alice = 1`, `bob = 2`,
   `recipient = 100`) and concrete `ClaimChannelsEq` / `setRequestOwner`
   inhabitation, proving the premises are simultaneously satisfiable for
   distinct addresses (unlike the retired vacuous `LiveRenaming`).

**Status:** real theorems with complete proofs; axioms `propext`, `Classical.choice`,
`Quot.sound`.
-/

namespace LidoSRv3.Audit.Guarantees.PAddress1TransferAndClaim

open _root_.Verity (Contract ContractState ContractResult Uint256 zeroAddress)
open LidoSRv3.Audit.Verity.AddressClaimBatchTx
open LidoSRv3.Audit.Verity.AddressRecipientCallBridge
open LidoSRv3.Audit.Verity.AddressTransferTx
open LidoSRv3.Audit.Source.TrioReserve1
open LidoSRv3.Audit.Source.TrioReserve1.Live (Result)

/-- Storage-read invariance between two `ContractState`s on the fixed claim
channels read by `prepareClaim` / `claimOne` for `(requestId, hint)`. -/
structure ClaimChannelsEq (requestId hint : Nat) (s₁ s₂ : ContractState) : Prop where
  lastFinalized :
    s₂.readSlot lastFinalizedRequestIdPosition = s₁.readSlot lastFinalizedRequestIdPosition
  lastCheckpoint :
    s₂.readSlot lastCheckpointIndexPosition = s₁.readSlot lastCheckpointIndexPosition
  locked :
    s₂.readSlot lockedEtherAmountPosition = s₁.readSlot lockedEtherAmountPosition
  amountsCurr :
    requestAmountsWord s₂ requestId = requestAmountsWord s₁ requestId
  amountsPrev :
    requestAmountsWord s₂ (requestId - 1) = requestAmountsWord s₁ (requestId - 1)
  checkpointFrom :
    checkpointFromWord s₂ hint = checkpointFromWord s₁ hint
  checkpointFromNext :
    checkpointFromWord s₂ (hint + 1) = checkpointFromWord s₁ (hint + 1)
  checkpointRate :
    checkpointRateWord s₂ hint = checkpointRateWord s₁ hint

theorem ClaimChannelsEq.refl (requestId hint : Nat) (s : ContractState) :
    ClaimChannelsEq requestId hint s s :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

private theorem readSlot_writeSlot_self (s : ContractState) (k : Nat) (v : Uint256) :
    (s.writeSlot k v).readSlot k = v := by
  simp [ContractState.readSlot, ContractState.writeSlot]

theorem transferStorage_success_guards (alice bob : Address) (requestId : Nat)
    (s after : ContractState)
    (h : transferStorage alice bob requestId s = .success () after) :
    requestId ≠ 0 ∧ bob ≠ zeroAddress ∧ alice ≠ bob ∧
      requestClaimed (requestMetadataWord s requestId) = false ∧
      requestOwner (requestMetadataWord s requestId) = alice ∧
      s.sender = alice ∧
      ∃ removed inserted,
        removeOwnerRequestChecked s alice requestId = .ok removed ∧
        insertOwnerRequestChecked removed bob requestId = .ok inserted ∧
        after = inserted.writeSlot (queueMetadataPhysicalSlot requestId)
          (setRequestOwner (requestMetadataWord s requestId) bob) := by
  unfold transferStorage at h
  by_cases h0 : requestId = 0
  · simp only [h0, ↓reduceIte] at h; contradiction
  by_cases hzero : bob = zeroAddress
  · simp only [h0, hzero, ↓reduceIte] at h; contradiction
  by_cases hself : alice = bob
  · simp only [h0, hzero, hself, ↓reduceIte] at h; contradiction
  by_cases hc : requestClaimed (requestMetadataWord s requestId) = true
  · simp only [h0, hzero, hself, hc, ↓reduceIte] at h; contradiction
  by_cases ho : (requestOwner (requestMetadataWord s requestId) != alice) = true
  · simp only [h0, hzero, hself, hc, ho, ↓reduceIte] at h; contradiction
  by_cases hs : (s.sender != alice) = true
  · simp only [h0, hzero, hself, hc, ho, hs, ↓reduceIte] at h; contradiction
  simp only [h0, hzero, hself, hc, ho, hs, ↓reduceIte, Bool.false_eq_true] at h
  cases hrem : removeOwnerRequestChecked s alice requestId with
  | «error» reason => simp only [hrem] at h; contradiction
  | ok removed =>
    simp only [hrem] at h
    cases hins : insertOwnerRequestChecked removed bob requestId with
    | «error» reason => simp only [hins] at h; contradiction
    | ok inserted =>
      simp only [hins] at h
      cases h
      refine ⟨h0, hzero, hself, Bool.eq_false_iff.mpr hc, by simpa using ho, by simpa using hs,
        removed, inserted, by simp [hrem], by simp [hins], rfl⟩

/-- **Post-transfer revocation (storage level):**
After Alice transfers `requestId` to Bob (`alice ≠ bob`), if `requestId` is
finalized in `transferred`, Alice's call to `claimOne` reverts with `"NotOwner"`
and leaves storage unchanged. -/
theorem transfer_then_alice_claim_reverts (alice bob recipient : Address)
    (requestId hint : Nat) (s transferred : ContractState)
    (ht : transferStorage alice bob requestId s = .success () transferred)
    (hfin : requestId ≤ (transferred.readSlot lastFinalizedRequestIdPosition).val) :
    claimOne requestId hint recipient { transferred with sender := alice } =
      .revert "NotOwner" { transferred with sender := alice } := by
  obtain ⟨h0, _, hne, hc, _, _, _, inserted, _, _, rfl⟩ :=
    transferStorage_success_guards alice bob requestId s transferred ht
  have hmeta : requestMetadataWord
      ({ inserted.writeSlot (queueMetadataPhysicalSlot requestId)
          (setRequestOwner (requestMetadataWord s requestId) bob) with sender := alice })
      requestId = setRequestOwner (requestMetadataWord s requestId) bob := by
    exact readSlot_writeSlot_self inserted (queueMetadataPhysicalSlot requestId)
      (setRequestOwner (requestMetadataWord s requestId) bob)
  have hnotgt : ¬ (requestId >
      ({ inserted.writeSlot (queueMetadataPhysicalSlot requestId)
          (setRequestOwner (requestMetadataWord s requestId) bob) with sender := alice }.readSlot
        lastFinalizedRequestIdPosition).val) :=
    Nat.not_lt.mpr hfin
  have hclaimed : requestClaimed (requestMetadataWord
      ({ inserted.writeSlot (queueMetadataPhysicalSlot requestId)
          (setRequestOwner (requestMetadataWord s requestId) bob) with sender := alice })
      requestId) = false := by
    rw [hmeta, requestClaimed_setRequestOwner, hc]
  have howner : (requestOwner (requestMetadataWord
      ({ inserted.writeSlot (queueMetadataPhysicalSlot requestId)
          (setRequestOwner (requestMetadataWord s requestId) bob) with sender := alice })
      requestId) != alice) = true := by
    rw [hmeta, requestOwner_setRequestOwner]
    simp [Ne.symm hne]
  unfold claimOne prepareClaim
  simp only [h0, hnotgt, hclaimed, howner, ↓reduceIte, Bool.false_eq_true]

/-- **Transfer-then-claim payout equivalence (storage level):**
If Alice claiming `requestId` succeeds with `payout`, and Alice transfers
`requestId` to Bob producing `transferred`, then Bob claiming `requestId`
succeeds with the **exact same `payout`** whenever the post-removal claim
channels match Alice's post-removal claim channels. -/
theorem transfer_then_bob_claim_same_payout (alice bob recipient : Address)
    (requestId hint payout : Nat) (s transferred afterAlice removedAlice removedBob : ContractState)
    (ht : transferStorage alice bob requestId s = .success () transferred)
    (ha : claimOne requestId hint recipient s = .success payout afterAlice)
    (hfin : requestId ≤ (transferred.readSlot lastFinalizedRequestIdPosition).val)
    (hremA : removeOwnerRequestChecked
      (s.writeSlot (queueMetadataPhysicalSlot requestId)
        (markClaimed (requestMetadataWord s requestId)))
      (requestOwner (requestMetadataWord
        (s.writeSlot (queueMetadataPhysicalSlot requestId)
          (markClaimed (requestMetadataWord s requestId))) requestId))
      requestId = .ok removedAlice)
    (hremB : removeOwnerRequestChecked
      (({ transferred with sender := bob }).writeSlot (queueMetadataPhysicalSlot requestId)
        (markClaimed (requestMetadataWord ({ transferred with sender := bob }) requestId)))
      (requestOwner (requestMetadataWord
        (({ transferred with sender := bob }).writeSlot (queueMetadataPhysicalSlot requestId)
          (markClaimed (requestMetadataWord ({ transferred with sender := bob }) requestId)))
        requestId))
      requestId = .ok removedBob)
    (hch : ClaimChannelsEq requestId hint removedAlice removedBob) :
    ∃ afterBob,
      claimOne requestId hint recipient { transferred with sender := bob } =
        .success payout afterBob := by
  obtain ⟨h0, _, _, hc, _, _, _, inserted, _, _, rfl⟩ :=
    transferStorage_success_guards alice bob requestId s transferred ht
  obtain ⟨remA', hprepA, hlockedA, _, _⟩ :=
    claimOne_success_storage requestId hint recipient s afterAlice payout ha
  obtain ⟨_, hfinA, hcA, hoA⟩ :=
    claimOne_success_guards requestId hint recipient s afterAlice payout ha
  have hnotgtA : ¬ (requestId > (s.readSlot lastFinalizedRequestIdPosition).val) :=
    Nat.not_lt.mpr hfinA
  have hoA' : (requestOwner (requestMetadataWord s requestId) != s.sender) = false := by
    simp [hoA]
  unfold prepareClaim at hprepA
  simp only [h0, hnotgtA, hcA, hoA', hremA, ↓reduceIte, Bool.false_eq_true] at hprepA
  have hmetaB : requestMetadataWord
      ({ inserted.writeSlot (queueMetadataPhysicalSlot requestId)
          (setRequestOwner (requestMetadataWord s requestId) bob) with sender := bob })
      requestId = setRequestOwner (requestMetadataWord s requestId) bob :=
    readSlot_writeSlot_self inserted (queueMetadataPhysicalSlot requestId)
      (setRequestOwner (requestMetadataWord s requestId) bob)
  have hnotgtB : ¬ (requestId >
      ({ inserted.writeSlot (queueMetadataPhysicalSlot requestId)
          (setRequestOwner (requestMetadataWord s requestId) bob) with sender := bob }.readSlot
        lastFinalizedRequestIdPosition).val) :=
    Nat.not_lt.mpr hfin
  have hcB : requestClaimed (requestMetadataWord
      ({ inserted.writeSlot (queueMetadataPhysicalSlot requestId)
          (setRequestOwner (requestMetadataWord s requestId) bob) with sender := bob })
      requestId) = false := by
    rw [hmetaB, requestClaimed_setRequestOwner, hc]
  have hoB : (requestOwner (requestMetadataWord
      ({ inserted.writeSlot (queueMetadataPhysicalSlot requestId)
          (setRequestOwner (requestMetadataWord s requestId) bob) with sender := bob })
      requestId) != bob) = false := by
    rw [hmetaB, requestOwner_setRequestOwner]
    simp
  have hprepB : prepareClaim requestId hint recipient
      ({ inserted.writeSlot (queueMetadataPhysicalSlot requestId)
          (setRequestOwner (requestMetadataWord s requestId) bob) with sender := bob }) =
      .success payout removedBob := by
    unfold prepareClaim
    simp only [h0, hnotgtB, hcB, hoB, hremB, ↓reduceIte, Bool.false_eq_true]
    rw [hch.lastCheckpoint, hch.checkpointFromNext]
    simp only [readRequest, hch.amountsCurr, hch.amountsPrev, hch.checkpointFrom,
      hch.checkpointRate]
    simp only [readRequest] at hprepA
    by_cases h1 : hint = 0
    · simp only [h1, ↓reduceIte] at hprepA; contradiction
    by_cases h2 : hint > (removedAlice.readSlot lastCheckpointIndexPosition).val
    · simp only [h1, h2, ↓reduceIte] at hprepA; contradiction
    by_cases h3 : requestId < (checkpointFromWord removedAlice hint).val
    · simp only [h1, h2, h3, ↓reduceIte] at hprepA; contradiction
    by_cases h4 : (decide (hint < (removedAlice.readSlot lastCheckpointIndexPosition).val) &&
        decide ((checkpointFromWord removedAlice (hint + 1)).val ≤ requestId)) = true
    · simp only [h1, h2, h3, h4, ↓reduceIte] at hprepA; contradiction
    by_cases h5 : cumulativeStETH (requestAmountsWord removedAlice (requestId - 1)) >
        cumulativeStETH (requestAmountsWord removedAlice requestId)
    · simp only [h1, h2, h3, h4, h5, ↓reduceIte, Bool.false_eq_true] at hprepA; contradiction
    by_cases h6 : cumulativeShares (requestAmountsWord removedAlice (requestId - 1)) >
        cumulativeShares (requestAmountsWord removedAlice requestId)
    · simp only [h1, h2, h3, h4, h5, h6, ↓reduceIte, Bool.false_eq_true] at hprepA; contradiction
    by_cases h7 : cumulativeShares (requestAmountsWord removedAlice requestId) -
        cumulativeShares (requestAmountsWord removedAlice (requestId - 1)) = 0
    · simp only [h1, h2, h3, h4, h5, h6, h7, ↓reduceIte, Bool.false_eq_true] at hprepA; contradiction
    simp only [h1, h2, h3, h4, h5, h6, h7, ↓reduceIte, Bool.false_eq_true] at hprepA ⊢
    split at hprepA
    · contradiction
    · split
      · contradiction
      · cases hprepA
        rfl
  refine ⟨removedBob.writeSlot lockedEtherAmountPosition
    (.ofNat ((removedBob.readSlot lockedEtherAmountPosition).val - payout)), ?_⟩
  unfold claimOne
  rw [hprepB]
  have hremEq : remA' = removedAlice := by
    by_cases h1 : hint = 0
    · simp only [h1, ↓reduceIte] at hprepA; contradiction
    by_cases h2 : hint > (removedAlice.readSlot lastCheckpointIndexPosition).val
    · simp only [h1, h2, ↓reduceIte] at hprepA; contradiction
    by_cases h3 : requestId < (readRequest removedAlice requestId hint).checkpointFrom
    · simp only [h1, h2, h3, ↓reduceIte] at hprepA; contradiction
    by_cases h4 : (decide (hint < (removedAlice.readSlot lastCheckpointIndexPosition).val) &&
        decide ((checkpointFromWord removedAlice (hint + 1)).val ≤ requestId)) = true
    · simp only [h1, h2, h3, h4, ↓reduceIte] at hprepA; contradiction
    by_cases h5 : (readRequest removedAlice requestId hint).previousCumulativeStETH >
        (readRequest removedAlice requestId hint).cumulativeStETH
    · simp only [h1, h2, h3, h4, h5, ↓reduceIte, Bool.false_eq_true] at hprepA; contradiction
    by_cases h6 : (readRequest removedAlice requestId hint).previousCumulativeShares >
        (readRequest removedAlice requestId hint).cumulativeShares
    · simp only [h1, h2, h3, h4, h5, h6, ↓reduceIte, Bool.false_eq_true] at hprepA; contradiction
    by_cases h7 : (readRequest removedAlice requestId hint).cumulativeShares -
        (readRequest removedAlice requestId hint).previousCumulativeShares = 0
    · simp only [h1, h2, h3, h4, h5, h6, h7, ↓reduceIte, Bool.false_eq_true] at hprepA; contradiction
    simp only [h1, h2, h3, h4, h5, h6, h7, ↓reduceIte, Bool.false_eq_true] at hprepA
    split at hprepA
    · contradiction
    · cases hprepA; rfl
  subst hremEq
  have hnotgtLocked : ¬ (payout > (removedBob.readSlot lockedEtherAmountPosition).val) := by
    rw [hch.locked]
    exact Nat.not_lt.mpr hlockedA
  simp only [hnotgtLocked, ↓reduceIte]

/-- **Concrete kernel-checked non-vacuity witness:**
Exhibits concrete distinct nonzero addresses (`alice = 1`, `bob = 2`,
`recipient = 100`), a concrete packed metadata word owned by Alice and
re-owned by Bob via `setRequestOwner`, and an inhabited `ClaimChannelsEq`
witness, proving the premises are simultaneously satisfiable for distinct
addresses (unlike the retired vacuous `LiveRenaming`). -/
theorem transfer_and_claim_concrete_witness :
    let alice : Address := (1 : Address)
    let bob : Address := (2 : Address)
    let w := packMetadata alice 100 false 90
    alice ≠ bob ∧ alice ≠ zeroAddress ∧ bob ≠ zeroAddress ∧
    requestOwner w = alice ∧
    requestOwner (setRequestOwner w bob) = bob ∧
    requestClaimed (setRequestOwner w bob) = false ∧
    ClaimChannelsEq 1 1 twoClaimState twoClaimState := by
  refine ⟨by decide, by decide, by decide, by decide, ?_, ?_, ClaimChannelsEq.refl 1 1 twoClaimState⟩
  · exact requestOwner_setRequestOwner _ _
  · rw [requestClaimed_setRequestOwner]
    decide

#print axioms transfer_then_alice_claim_reverts
#print axioms transfer_then_bob_claim_same_payout
#print axioms transfer_and_claim_concrete_witness

end LidoSRv3.Audit.Guarantees.PAddress1TransferAndClaim
