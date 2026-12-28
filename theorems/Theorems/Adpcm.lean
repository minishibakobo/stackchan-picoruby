namespace Theorems.Adpcm

structure Code where
  down : Bool
  four : Bool
  two : Bool
  one : Bool
  deriving DecidableEq, Repr

structure State where
  predicted : Int
  index : Nat
  deriving DecidableEq, Repr

def steps : List Nat :=
  [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107,
   118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963,
   1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894,
   6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794,
   32767]

def stepAt (index : Nat) : Int := steps.getD index 0

def clamp (low high x : Int) : Int := max low (min high x)

def change (step : Int) (c : Code) : Int :=
  step / 8 + (if c.four then step else 0) + (if c.two then step / 2 else 0) + (if c.one then step / 4 else 0)

def jump (c : Code) : Int :=
  match c.four, c.two, c.one with
  | false, _, _ => -1
  | true, false, false => 2
  | true, false, true => 4
  | true, true, false => 6
  | true, true, true => 8

def move (s : State) (c : Code) (by_ : Int) : State :=
  ⟨clamp (-32768) 32767 (if c.down then s.predicted - by_ else s.predicted + by_),
   (clamp 0 88 (s.index + jump c)).toNat⟩

def decode (s : State) (c : Code) : State := move s c (change (stepAt s.index) c)

def encode (s : State) (sample : Int) : Code × State :=
  let step := stepAt s.index
  let diff := sample - s.predicted
  let down := decide (diff < 0)
  let d₀ := if diff < 0 then -diff else diff
  let four := decide (step ≤ d₀)
  let d₁ := if step ≤ d₀ then d₀ - step else d₀
  let by₁ := if step ≤ d₀ then step / 8 + step else step / 8
  let two := decide (step / 2 ≤ d₁)
  let d₂ := if step / 2 ≤ d₁ then d₁ - step / 2 else d₁
  let by₂ := if step / 2 ≤ d₁ then by₁ + step / 2 else by₁
  let one := decide (step / 4 ≤ d₂)
  let by₃ := if step / 4 ≤ d₂ then by₂ + step / 4 else by₂
  let c : Code := ⟨down, four, two, one⟩
  (c, move s c by₃)

def encodeAll : State → List Int → List Code × List State
  | _, [] => ([], [])
  | s, sample :: rest =>
    let (c, next) := encode s sample
    let (codes, states) := encodeAll next rest
    (c :: codes, next :: states)

def decodeAll : State → List Code → List State
  | _, [] => []
  | s, c :: rest => decode s c :: decodeAll (decode s c) rest

theorem encode_moves_as_decode (s : State) (sample : Int) : (encode s sample).2 = decode s (encode s sample).1 := by
  simp only [encode, decode, change]
  congr 1
  simp only [decide_eq_true_eq]
  split <;> split <;> split <;> omega

theorem the_listener_holds_what_the_sender_holds (samples : List Int) :
    ∀ s : State, decodeAll s (encodeAll s samples).1 = (encodeAll s samples).2 := by
  induction samples with
  | nil => intro s; rfl
  | cons sample rest ih =>
    intro s
    simp only [encodeAll, decodeAll, ← encode_moves_as_decode, ih]

def Fits (s : State) : Prop := -32768 ≤ s.predicted ∧ s.predicted ≤ 32767 ∧ s.index < steps.length

theorem every_code_leaves_a_state_that_fits (codes : List Code) :
    ∀ s : State, ∀ t ∈ decodeAll s codes, Fits t := by
  induction codes with
  | nil => intro s t h; simp [decodeAll] at h
  | cons c rest ih =>
    intro s t h
    simp only [decodeAll, List.mem_cons] at h
    rcases h with rfl | h
    · have : steps.length = 89 := by decide
      simp only [Fits, decode, move, clamp, this]
      omega
    · exact ih _ t h

theorem a_sample_in_reach_is_heard_within_an_eighth_of_the_step (s : State) (sample : Int)
    (loud : -32768 ≤ sample ∧ sample ≤ 32767)
    (near : sample - s.predicted < 2 * stepAt s.index ∧ s.predicted - sample < 2 * stepAt s.index) :
    sample - (encode s sample).2.predicted ≤ stepAt s.index / 8 + 3 ∧
      (encode s sample).2.predicted - sample ≤ stepAt s.index / 8 + 3 := by
  simp only [encode, move, clamp, decide_eq_true_eq]
  generalize stepAt s.index = step at *
  split <;> split <;> split <;> split <;> omega

end Theorems.Adpcm
