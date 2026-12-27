namespace Theorems.Stream

inductive Phase where
  | waiting
  | playing
  | trailing
  deriving DecidableEq, Repr

inductive Result where
  | over
  | sound
  | silence
  deriving DecidableEq, Repr

structure Stream where
  phase : Phase
  want : Nat
  kept : Nat
  seen : Nat
  quietMs : Nat
  silences : Nat
  trail : Nat
  finished : Bool
  stopped : Bool
  deriving DecidableEq, Repr

def waitFor (bytes : Nat) (s : Stream) : Stream :=
  { s with phase := .waiting, want := bytes, seen := s.kept, quietMs := 0, silences := 0 }

def count (s : Stream) : Stream :=
  if s.silences = 0 then s
  else if s.kept ≠ s.seen then { s with seen := s.kept, quietMs := 0 }
  else { s with quietMs := s.quietMs + 16 }

def wait (s : Stream) : Stream :=
  let c := count s
  if 5000 ≤ c.quietMs ∧ 0 < s.silences then { c with phase := .trailing }
  else if c.want ≤ c.kept ∨ c.finished then { c with phase := .playing }
  else { c with silences := c.silences + 1 }

def trail (s : Stream) : Stream × Result :=
  if s.trail = 14 then (s, .over) else ({ s with trail := s.trail + 1 }, .silence)

def play (s : Stream) : Stream × Result :=
  if s.stopped ∨ (s.kept = 0 ∧ s.finished) then trail { s with phase := .trailing }
  else if s.kept < 64 ∧ ¬s.finished then
    let w := wait (waitFor 2048 s)
    (w, .silence)
  else ({ s with kept := s.kept - min s.kept 64 }, .sound)

def step (s : Stream) : Stream × Result :=
  match s.phase with
  | .trailing => trail s
  | .playing => play s
  | .waiting =>
    let w := wait s
    match w.phase with
    | .waiting => (w, .silence)
    | .playing => play w
    | .trailing => trail w

def after : Nat → Stream → Stream
  | 0, s => s
  | n + 1, s => after n (step s).1

def Good (s : Stream) : Prop := s.kept ≤ 32768 ∧ s.trail ≤ 14 ∧ 2048 ≤ s.want ∧ (s.phase = .waiting → s.quietMs < 5000)

def patience (s : Stream) : Nat :=
  (5000 - s.quietMs) / 16 + 2 + (if s.silences = 0 then 1 else 0) + (if s.kept ≠ s.seen then 330 else 0)

def left (s : Stream) : Nat :=
  match s.phase with
  | .trailing => 14 - s.trail
  | .playing => (s.kept + 63) / 64 + 340 + (14 - s.trail)
  | .waiting =>
    if s.want ≤ s.kept ∨ s.finished then (s.kept + 63) / 64 + 341 + 14 - s.trail else patience s + 14 - s.trail

theorem waiting_ends_or_loses_patience (s : Stream) (g : Good s) (w : s.phase = .waiting) :
    ((wait s).phase = .waiting ∧ Good (wait s) ∧ left (wait s) < left s) ∨
    ((wait s).phase = .playing ∧ Good (wait s) ∧ left (wait s) < left s) ∨
    ((wait s).phase = .trailing ∧ Good (wait s) ∧ left (wait s) < left s) := by
  obtain ⟨phase, want, kept, seen, quietMs, silences, tr, finished, stopped⟩ := s
  obtain ⟨g₁, g₂, g₃, g₄⟩ := g
  simp only at g₁ g₂ g₃ g₄ w
  subst w
  have g₅ := g₄ rfl
  by_cases a : silences = 0 <;> by_cases b : kept = seen <;> by_cases c : 5000 ≤ quietMs + 16 <;>
    by_cases d : want ≤ kept <;> cases finished <;>
    simp [wait, count, left, patience, Good, a, b, c, d] <;> (repeat' split) <;> simp_all <;> omega

theorem trailing_ends (s : Stream) (g : s.trail ≤ 14) :
    (trail s).2 = .over ∨ ((trail s).1 = { s with trail := s.trail + 1 } ∧ s.trail < 14) := by
  unfold trail
  split
  · exact Or.inl rfl
  · exact Or.inr ⟨rfl, by omega⟩

theorem a_trailing_stream_ends (s : Stream) (g : Good s) (t : s.phase = .trailing) :
    (trail s).2 = .over ∨ (Good (trail s).1 ∧ left (trail s).1 < left s) := by
  rcases trailing_ends s g.2.1 with h | ⟨h, lt⟩
  · exact Or.inl h
  · refine Or.inr ?_
    rw [h]
    obtain ⟨g₁, g₂, g₃, g₄⟩ := g
    refine ⟨⟨g₁, by simp only; omega, g₃, g₄⟩, ?_⟩
    simp only [left, t]
    omega

theorem a_playing_stream_ends (s : Stream) (g : Good s) (p : s.phase = .playing) :
    (play s).2 = .over ∨ (Good (play s).1 ∧ left (play s).1 < left s) := by
  unfold play
  split
  · rcases trailing_ends { s with phase := .trailing } g.2.1 with h | ⟨h, lt⟩
    · exact Or.inl h
    · refine Or.inr ?_
      rw [h]
      obtain ⟨g₁, g₂, g₃, g₄⟩ := g
      refine ⟨⟨g₁, by simp only at *; omega, g₃, by simp⟩, ?_⟩
      simp only [left, p] at *
      omega
  · rename_i going
    obtain ⟨g₁, g₂, g₃, g₄⟩ := g
    split
    · rename_i dry
      refine Or.inr ?_
      have short : ¬ (2048 ≤ s.kept) := by omega
      simp [wait, waitFor, count, Good, left, patience, p, short, dry.2]
      omega
    · rename_i enough
      refine Or.inr ⟨⟨by simp only; omega, g₂, g₃, by simp [p]⟩, ?_⟩
      have some_kept : 0 < s.kept := by
        rcases Nat.eq_zero_or_pos s.kept with z | z
        · simp_all
        · exact z
      simp only [left, p]
      omega

theorem a_step_ends_the_sound_or_leaves_less (s : Stream) (g : Good s) :
    (step s).2 = .over ∨ (Good (step s).1 ∧ left (step s).1 < left s) := by
  unfold step
  cases ph : s.phase with
  | trailing => exact a_trailing_stream_ends s g ph
  | playing => exact a_playing_stream_ends s g ph
  | waiting =>
    rcases waiting_ends_or_loses_patience s g ph with ⟨h, g', lt⟩ | ⟨h, g', lt⟩ | ⟨h, g', lt⟩
    · simp only [h]
      exact Or.inr ⟨g', lt⟩
    · simp only [h]
      rcases a_playing_stream_ends _ g' h with o | ⟨g'', lt'⟩
      · exact Or.inl o
      · exact Or.inr ⟨g'', by omega⟩
    · simp only [h]
      rcases a_trailing_stream_ends _ g' h with o | ⟨g'', lt'⟩
      · exact Or.inl o
      · exact Or.inr ⟨g'', by omega⟩

theorem a_sound_ends (n : Nat) : ∀ s : Stream, Good s → left s < n → ∃ k, k < n ∧ (step (after k s)).2 = .over := by
  induction n with
  | zero => intro s _ h; omega
  | succ n ih =>
    intro s g h
    rcases a_step_ends_the_sound_or_leaves_less s g with o | ⟨g', lt⟩
    · exact ⟨0, by omega, o⟩
    · obtain ⟨k, hk, o⟩ := ih _ g' (by omega)
      exact ⟨k + 1, by omega, o⟩

theorem an_abandoned_speaker_is_free_within_22_seconds (s : Stream) (g : Good s) :
    ∃ k, k * 16 < 22000 ∧ (step (after k s)).2 = .over := by
  have bound : left s < 1375 := by
    obtain ⟨g₁, g₂, g₃, g₄⟩ := g
    unfold left patience
    cases ph : s.phase <;> simp only [] <;> (repeat' split) <;> omega
  obtain ⟨k, hk, o⟩ := a_sound_ends 1375 s g bound
  exact ⟨k, by omega, o⟩

end Theorems.Stream
