namespace Theorems.Head

inductive Order where
  | move (left right up : Option Int)
  | turn (by_ : Int)
  deriving DecidableEq, Repr

structure Written where
  yaw : Option Int
  pitch : Option Int
  deriving DecidableEq, Repr

def inside (x : Int) : Bool := 0 ≤ x && x ≤ 100

def allInside : Option Int → Bool
  | some x => inside x
  | none => true

def refused (left right up : Option Int) : Bool :=
  !(allInside (left.or right) && allInside up)

def rawYaw (left right : Option Int) : Option Int :=
  match left, right with
  | some l, _ => some (482 - l * 300 / 100)
  | none, some r => some (482 + r * 300 / 100)
  | none, none => none

def headingAfter (heading : Int) (left right : Option Int) : Int :=
  match left, right with
  | some l, _ => -l
  | none, some r => r
  | none, none => heading

def move (heading : Int) (left right up : Option Int) : Int × Written :=
  if refused left right up then (heading, ⟨none, none⟩)
  else (headingAfter heading left right, ⟨rawYaw left right, up.map (633 + · * 296 / 100)⟩)

def obey (heading : Int) : Order → Int × Written
  | .move l r u => move heading l r u
  | .turn by_ =>
    let to := max (-100) (min 100 (heading + by_))
    if to < 0 then move heading (some (-to)) none none else move heading none (some to) none

def obeyAll : Int → List Order → List Written
  | _, [] => []
  | h, o :: rest => (obey h o).2 :: obeyAll (obey h o).1 rest

def Safe (w : Written) : Prop :=
  (∀ y ∈ w.yaw, 182 ≤ y ∧ y ≤ 782) ∧ (∀ p ∈ w.pitch, 633 ≤ p ∧ p ≤ 929)

theorem a_move_is_safe (h : Int) (l r u : Option Int) : Safe (move h l r u).2 := by
  unfold move
  by_cases b : refused l r u = true
  · simp [b, Safe]
  · simp only [b]
    cases l <;> cases r <;> cases u <;>
      simp_all [refused, allInside, inside, rawYaw, Safe] <;> omega

theorem no_run_of_orders_drives_a_servo_past_its_end (orders : List Order) :
    ∀ heading : Int, ∀ w ∈ obeyAll heading orders, Safe w := by
  induction orders with
  | nil => intro h w hw; simp [obeyAll] at hw
  | cons o rest ih =>
    intro h w hw
    simp only [obeyAll, List.mem_cons] at hw
    rcases hw with rfl | hw
    · cases o with
      | move l r u => exact a_move_is_safe h l r u
      | turn by_ =>
        simp only [obey]
        split <;> exact a_move_is_safe _ _ _ _
    · exact ih _ w hw

end Theorems.Head
