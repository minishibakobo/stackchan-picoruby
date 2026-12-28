import Theorems.HandOff

namespace Theorems.Goals

def hold : Nat := 10000
def keepalive : Nat := 1000
def controllerTick : Nat := 250
def answerTimeout : Nat := 3000
def releaseAfter : Nat := 15000

def config : Controller.Config := ⟨some hold, keepalive⟩

theorem a_quiet_controller_hands_the_robot_over (delivery gap t₀ : Nat) (cs : List Controller.TickIn)
    (l : Controller.Link) (rs : List Robot.TickIn) (a : Nat)
    (q : HandOff.Quietness hold delivery gap t₀ config cs l releaseAfter rs a) :
    ∃ t, HandOff.letGo (some releaseAfter) rs (some a) t ∧ t < t₀ + 25000 + delivery + gap := by
  obtain ⟨t, h, lt⟩ := HandOff.the_robot_is_handed_over hold delivery gap t₀ config rfl cs l releaseAfter (by decide) rs a q
  exact ⟨t, h, by simp only [hold, releaseAfter] at lt; omega⟩

theorem a_holding_controller_keeps_the_robot (delivery : Nat) (prompt : delivery ≤ answerTimeout)
    (cs : List Controller.TickIn) (l : Controller.Link) (p : Nat) (rs : List Robot.TickIn) (a : Nat)
    (h : HandOff.Holding delivery controllerTick config cs l p rs a) :
    (Robot.ticks (some releaseAfter) rs (some a)).2 = [] :=
  HandOff.a_holding_controller_is_never_cut delivery controllerTick config (by decide) cs l p releaseAfter rs a
    (by simp only [config, keepalive, controllerTick, releaseAfter, answerTimeout] at *; omega) h

def heldLink : Controller.Link := ⟨.held, 5000, 5000, 0, 0⟩

def oneKeepalive : List Controller.TickIn := [⟨6000, true, false, .empty⟩]

theorem quietness_happens : HandOff.Quietness hold 20 25000 5000 config oneKeepalive heldLink releaseAfter
    [⟨6010, .none, true, false⟩, ⟨31000, .none, false, false⟩] 5010 where
  lastActionAt := by decide
  noFurtherAction := by simp [oneKeepalive]
  robotTicks := by simp [HandOff.Paced]
  robotHeardTheAction := by decide
  noNewCentralNoAudio := by simp
  everythingHeardWasSent := by
    intro i hi ht
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hi
    rcases hi with rfl | rfl
    · exact Or.inr ⟨6000, by decide, by decide⟩
    · exact absurd ht (by decide)
  robotStaysUp := ⟨⟨31000, .none, false, false⟩, by simp, by decide⟩

theorem holding_happens : HandOff.Holding 20 1000 config oneKeepalive heldLink 5000 [⟨6010, .none, true, false⟩] 5010 where
  held := rfl
  spokeBefore := by decide
  controllerTicks := by simp [HandOff.Paced, oneKeepalive]
  linkAlive := by simp [oneKeepalive, heldLink, config, hold]
  robotHeardTheLast := by decide
  robotTicks := by simp [HandOff.Increasing, heldLink]
  noNewCentralNoAudio := by simp
  everythingSentIsHeard := by
    intro s hs
    have : s = 6000 := by
      have e : (Controller.ticks config oneKeepalive heldLink).2 = [6000] := by decide
      rw [e] at hs
      simpa using hs
    subst this
    exact ⟨6010, by decide, by decide, Or.inr ⟨⟨6010, .none, true, false⟩, by simp, rfl, rfl⟩⟩
  whileTicking := by
    intro i hi
    simp only [List.mem_singleton] at hi
    subst hi
    decide

end Theorems.Goals
