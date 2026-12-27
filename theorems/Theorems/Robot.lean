namespace Theorems.Robot

inductive Packet | none | arrived | disconnected | other
  deriving DecidableEq, Repr

structure TickIn where
  now : Nat
  packet : Packet
  traffic : Bool
  sounding : Bool
  deriving DecidableEq, Repr

def onPacket (now : Nat) (active : Option Nat) : Packet → Option Nat
  | .arrived => some now
  | .disconnected => Option.none
  | _ => active

def heard (i : TickIn) (active : Option Nat) : Option Nat :=
  if i.traffic then some i.now else onPacket i.now active i.packet

def overdue (release : Option Nat) (now : Nat) : Option Nat → Bool
  | some a => match release with
    | some r => decide (a + r ≤ now)
    | Option.none => false
  | Option.none => false

def afterSound (i : TickIn) : Option Nat → Option Nat
  | some a => some (if i.sounding then i.now else a)
  | Option.none => Option.none

def tick (release : Option Nat) (i : TickIn) (active : Option Nat) : Option Nat × Bool :=
  let a := heard i active
  let cut := overdue release i.now a
  (afterSound i (if cut then Option.none else a), cut)

def ticks (release : Option Nat) : List TickIn → Option Nat → Option Nat × List Nat
  | [], a => (a, [])
  | i :: rest, a =>
    let (a₁, cut) := tick release i a
    let (a₂, cuts) := ticks release rest a₁
    (a₂, (if cut then [i.now] else []) ++ cuts)

theorem traffic_renews (r : Nat) (hr : 0 < r) (i : TickIn) (a : Option Nat) (ht : i.traffic = true)
    (hp : i.sounding = false) : tick (some r) i a = (some i.now, false) := by
  have h : decide (i.now + r ≤ i.now) = false := by simp; omega
  simp only [tick, heard, ht, ite_true, overdue, h, afterSound, hp]
  rfl

theorem a_fresh_central_stays (r : Nat) (i : TickIn) (a : Nat) (ht : i.traffic = false) (ha : i.packet ≠ .arrived)
    (hd : i.packet ≠ .disconnected) (hp : i.sounding = false) (hf : i.now < a + r) :
    tick (some r) i (some a) = (some a, false) := by
  have h : ¬ a + r ≤ i.now := by omega
  have hon : onPacket i.now (some a) i.packet = some a := by cases hq : i.packet <;> simp_all [onPacket]
  simp [tick, heard, ht, hon, overdue, h, afterSound, hp]

theorem an_overdue_central_is_cut (r : Nat) (i : TickIn) (a : Nat) (ht : i.traffic = false) (ha : i.packet ≠ .arrived)
    (hd : i.packet ≠ .disconnected) (hf : a + r ≤ i.now) : (tick (some r) i (some a)).2 = true := by
  have hon : onPacket i.now (some a) i.packet = some a := by cases hq : i.packet <;> simp_all [onPacket]
  simp [tick, heard, ht, hon, overdue, hf]

end Theorems.Robot
