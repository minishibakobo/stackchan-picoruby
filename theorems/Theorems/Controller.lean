namespace Theorems.Controller

inductive State | released | held | quiet | busy
  deriving DecidableEq, Repr

inductive Keepalive | empty | zone | connectionError | timeout | timeoutLost
  deriving DecidableEq, Repr

inductive Call | keepalive | reset
  deriving DecidableEq, Repr

structure Link where
  state : State
  lastAction : Nat
  lastSent : Nat
  touches : Nat
  releases : Nat
  deriving DecidableEq, Repr

structure Config where
  hold : Option Nat
  keepalive : Nat
  deriving DecidableEq, Repr

structure TickIn where
  now : Nat
  expire : Bool
  drainLoses : Bool
  reply : Keepalive
  deriving DecidableEq, Repr

def lose (l : Link) : Link :=
  { l with state := .released, releases := l.releases + 1, touches := 0 }

def expired (c : Config) (i : TickIn) (l : Link) : Bool :=
  i.expire && match c.hold with
    | some hold => decide (l.lastAction + hold ≤ i.now)
    | none => false

def answer (r : Keepalive) (l : Link) : Link × List Call :=
  match r with
  | .empty => (l, [.keepalive])
  | .zone => ({ l with touches := l.touches + 1 }, [.keepalive])
  | .connectionError => (lose l, [.keepalive, .reset])
  | .timeout => ({ l with state := .quiet }, [.keepalive])
  | .timeoutLost => (lose l, [.keepalive, .reset])

def tick (c : Config) (i : TickIn) (l : Link) : Link × List Call :=
  match l.state with
  | .released => (l, [])
  | .busy => (l, [])
  | .quiet => if i.drainLoses then (lose l, [.reset]) else (l, [])
  | .held =>
    if i.drainLoses then (lose l, [.reset])
    else if expired c i l then ({ l with state := .quiet }, [])
    else if i.now < l.lastSent + c.keepalive then (l, [])
    else answer i.reply { l with lastSent := i.now }

def ticks (c : Config) : List TickIn → Link → Link × List Nat
  | [], l => (l, [])
  | i :: rest, l =>
    let (l₁, calls) := tick c i l
    let (l₂, sent) := ticks c rest l₁
    (l₂, (if Call.keepalive ∈ calls then [i.now] else []) ++ sent)

theorem tick_keeps_the_last_action (c : Config) (i : TickIn) (l : Link) :
    (tick c i l).1.lastAction = l.lastAction := by
  unfold tick
  split <;> (try split) <;> (try split) <;> (try split) <;> simp_all [lose]
  unfold answer
  split <;> simp [lose]

theorem a_keepalive_is_sent_only_inside_the_hold (c : Config) (hold : Nat) (hc : c.hold = some hold)
    (i : TickIn) (l : Link) (he : i.expire = true) (hk : Call.keepalive ∈ (tick c i l).2) :
    i.now < l.lastAction + hold := by
  unfold tick at hk
  split at hk <;> try simp at hk
  · split at hk <;> simp at hk
  · split at hk
    · simp at hk
    · split at hk
      · simp at hk
      · rename_i hx
        simp [expired, he, hc] at hx
        omega

theorem every_keepalive_is_sent_inside_the_hold (c : Config) (hold : Nat) (hc : c.hold = some hold)
    (is : List TickIn) (l : Link) (he : ∀ i ∈ is, i.expire = true) :
    ∀ s ∈ (ticks c is l).2, s < l.lastAction + hold := by
  induction is generalizing l with
  | nil => simp [ticks]
  | cons i rest ih =>
    intro s hs
    simp only [ticks, List.mem_append] at hs
    cases hs with
    | inl h =>
      split at h
      · rename_i hk
        simp only [List.mem_singleton] at h
        subst h
        exact a_keepalive_is_sent_only_inside_the_hold c hold hc i l (he i (by simp)) hk
      · simp at h
    | inr h =>
      have := ih (tick c i l).1 (fun j hj => he j (by simp [hj])) s h
      rwa [tick_keeps_the_last_action] at this

end Theorems.Controller
