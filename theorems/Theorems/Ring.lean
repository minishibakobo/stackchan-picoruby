namespace Theorems.Ring

def size : Nat := 32768

structure Ring where
  cell : Nat → Nat
  at_ : Nat
  kept : Nat

def Ring.good (r : Ring) : Prop := r.at_ < size ∧ r.kept ≤ size

def empty : Ring := ⟨fun _ => 0, 0, 0⟩

def contents (r : Ring) : List Nat := (List.range r.kept).map fun i => r.cell ((r.at_ + i) % size)

def push (r : Ring) (bytes : List Nat) : Option Ring :=
  if size - r.kept < bytes.length then none
  else
    let to := (r.at_ + r.kept) % size
    let first := min bytes.length (size - to)
    some { r with
      cell := fun i =>
        if to ≤ i ∧ i < to + first then bytes.getD (i - to) 0
        else if i < bytes.length - first then bytes.getD (i + first) 0
        else r.cell i
      kept := r.kept + bytes.length }

def play (r : Ring) : List Nat × Ring :=
  let take := min r.kept 64
  ((List.range take).map fun i => r.cell ((r.at_ + i) % size), { r with at_ := (r.at_ + take) % size, kept := r.kept - take })

inductive Event where
  | push (bytes : List Nat)
  | play

structure Heard where
  taken : List Nat
  played : List Nat

def run : Ring → List Event → Heard × Ring
  | r, [] => (⟨[], []⟩, r)
  | r, .push bytes :: rest =>
    match push r bytes with
    | none => run r rest
    | some r₁ => let (h, last) := run r₁ rest; (⟨bytes ++ h.taken, h.played⟩, last)
  | r, .play :: rest =>
    let (block, r₁) := play r
    let (h, last) := run r₁ rest
    (⟨h.taken, block ++ h.played⟩, last)

theorem at_index (bytes : List Nat) (i : Nat) (h : i < bytes.length) : bytes.getD i 0 = bytes[i] := by
  simp [List.getD, h]

theorem push_appends (r r₁ : Ring) (g : r.good) (bytes : List Nat) (h : push r bytes = some r₁) :
    r₁.good ∧ contents r₁ = contents r ++ bytes := by
  unfold push at h
  split at h
  · simp at h
  · rename_i room
    simp only [Option.some.injEq] at h
    subst h
    obtain ⟨ga, gk⟩ := g
    refine ⟨⟨ga, by simp only; omega⟩, ?_⟩
    apply List.ext_getElem
    · simp [contents]
    · intro i h₁ h₂
      simp only [contents, List.length_map, List.length_range, List.length_append] at h₁ h₂
      simp only [contents, List.getElem_map, List.getElem_range, List.getElem_append, List.length_map, List.length_range]
      unfold size at *
      by_cases old : i < r.kept
      · simp only [old, dite_true]
        split
        · omega
        · split
          · omega
          · rfl
      · simp only [old, dite_false]
        have hi : i - r.kept < bytes.length := by omega
        split
        · rename_i c
          have : (r.at_ + i) % 32768 - (r.at_ + r.kept) % 32768 = i - r.kept := by omega
          rw [this, at_index bytes _ hi]
        · split
          · rename_i c d
            have : (r.at_ + i) % 32768 + min bytes.length (32768 - (r.at_ + r.kept) % 32768) = i - r.kept := by omega
            rw [this, at_index bytes _ hi]
          · omega

theorem play_takes_the_oldest (r : Ring) (g : r.good) :
    (play r).2.good ∧ contents r = (play r).1 ++ contents (play r).2 := by
  obtain ⟨ga, gk⟩ := g
  refine ⟨⟨by simp only [play, size]; omega, by simp only [play]; omega⟩, ?_⟩
  apply List.ext_getElem
  · simp [play, contents]; omega
  · intro i h₁ h₂
    simp only [contents, List.length_map, List.length_range] at h₁
    simp only [play, contents, List.getElem_map, List.getElem_range, List.getElem_append, List.length_map, List.length_range]
    split
    · rfl
    · congr 1
      unfold size
      omega

theorem every_byte_taken_is_played_once_and_in_order (events : List Event) :
    ∀ r : Ring, r.good → contents r ++ (run r events).1.taken = (run r events).1.played ++ contents (run r events).2 := by
  induction events with
  | nil => intro r _; simp [run]
  | cons e rest ih =>
    intro r g
    cases e with
    | push bytes =>
      simp only [run]
      split
      · exact ih r g
      · rename_i r₁ h
        obtain ⟨g₁, c⟩ := push_appends r r₁ g bytes h
        have := ih r₁ g₁
        rw [c, List.append_assoc] at this
        exact this
    | play =>
      obtain ⟨g₁, c⟩ := play_takes_the_oldest r g
      have := ih _ g₁
      simp only [run]
      rw [c, List.append_assoc, this, List.append_assoc]

end Theorems.Ring
