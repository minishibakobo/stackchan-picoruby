import Theorems

open Theorems

def bit (b : Bool) : Int := if b then 1 else 0

def opt (x : Int) : Option Int := if x = -1000 then none else some x

def shown (x : Option Int) : Int := x.getD (-1000)

def codeOf (n : Int) : Adpcm.Code := ⟨n / 8 % 2 = 1, n / 4 % 2 = 1, n / 2 % 2 = 1, n % 2 = 1⟩

def nibble (c : Adpcm.Code) : Int := 8 * bit c.down + 4 * bit c.four + 2 * bit c.two + bit c.one

def phases : Array Stream.Phase := #[.waiting, .playing, .trailing]

def results : Array Stream.Result := #[.over, .sound, .silence]

def indexIn [BEq α] (xs : Array α) (x : α) : Int := (xs.idxOf? x).elim (-1) (·)

def streamRow : Stream.Stream → Stream.Result → List Int
  | s, r => [indexIn results r, indexIn phases s.phase, s.want, s.kept, s.seen, s.quietMs, s.silences, s.trail]

def states : Array Controller.State := #[.released, .held, .quiet, .busy]

def replies : Array Controller.Keepalive := #[.empty, .zone, .connectionError, .timeout, .timeoutLost]

def packets : Array Robot.Packet := #[.none, .arrived, .disconnected, .other]

def ringEvents : List Int → List Ring.Event
  | [] => []
  | 0 :: rest => .play :: ringEvents rest
  | n :: rest =>
    let count := n.toNat
    .push ((rest.take count).map Int.toNat) :: ringEvents (rest.drop count)
termination_by xs => xs.length
decreasing_by all_goals simp_all <;> omega

def model (kind : String) (args : List Int) : Option (List Int) :=
  match kind, args with
  | "decode", [p, i, c] =>
    let s := Adpcm.decode ⟨p, i.toNat⟩ (codeOf c)
    some [s.predicted, s.index]
  | "encode", [p, i, sample] =>
    let (c, s) := Adpcm.encode ⟨p, i.toNat⟩ sample
    some [nibble c, s.predicted, s.index]
  | "ring", start :: events =>
    let (heard, last) := Ring.run ⟨fun _ => 0, start.toNat, 0⟩ (ringEvents events)
    some (heard.played.map Int.ofNat ++ [Int.ofNat last.at_, Int.ofNat last.kept])
  | "stream", [phase, want, kept, seen, quiet, silences, trail, finished, stopped] => do
    let (s, r) := Stream.step ⟨← phases[phase.toNat]?, want.toNat, kept.toNat, seen.toNat, quiet.toNat, silences.toNat,
      trail.toNat, finished = 1, stopped = 1⟩
    some (streamRow s r)
  | "controller", [hold, now, expire, lost, reply, state, action, sent, touches] => do
    let (l, calls) := Controller.tick ⟨(opt hold).map Int.toNat, Goals.keepalive⟩ ⟨now.toNat, expire = 1, lost = 1, ← replies[reply.toNat]?⟩
      ⟨← states[state.toNat]?, action.toNat, sent.toNat, touches.toNat, 0⟩
    some [indexIn states l.state, l.lastAction, l.lastSent, l.touches, l.releases, bit (calls.contains .keepalive), bit (calls.contains .reset)]
  | "robot", [release, now, packet, traffic, sounding, active] => do
    let (a, cut) := Robot.tick ((opt release).map Int.toNat) ⟨now.toNat, ← packets[packet.toNat]?, traffic = 1, sounding = 1⟩ ((opt active).map Int.toNat)
    some [shown (a.map Int.ofNat), bit cut]
  | "head", heading :: orders =>
    let rec read : List Int → List Head.Order
      | 0 :: l :: r :: u :: rest => .move (opt l) (opt r) (opt u) :: read rest
      | 1 :: by_ :: rest => .turn by_ :: read rest
      | _ => []
    some ((Head.obeyAll heading (read orders)).flatMap fun w => [shown w.yaw, shown w.pitch])
  | "numbers", [] => some [Goals.hold, Goals.keepalive, Goals.controllerTick, Goals.answerTimeout, Goals.releaseAfter]
  | _, _ => none

def kinds : List String := ["decode", "encode", "ring", "stream", "controller", "robot", "head", "numbers"]

partial def compare (input : IO.FS.Stream) (counts : List (String × Nat)) (wrong : Nat) : IO (List (String × Nat) × Nat) := do
  let line ← input.getLine
  if line.isEmpty then return (counts, wrong)
  let fields := (line.trimAscii.toString.splitOn " ").filter (· ≠ "")
  let kind := fields.headD ""
  let args := (fields.drop 1).takeWhile (· ≠ "=>")
  let seen := (fields.dropWhile (· ≠ "=>")).drop 1
  let numbers := fun xs => xs.map fun (x : String) => x.toInt!
  let expected := model kind (numbers args)
  let ok := expected == some (numbers seen)
  if !ok && wrong < 10 then
    IO.eprintln s!"the code and the model differ\n  {line.trimAscii}\n  model: {expected}"
  compare input (counts.map fun (k, n) => (k, if k == kind then n + 1 else n)) (if ok then wrong else wrong + 1)

def main : IO UInt32 := do
  let (counts, wrong) ← compare (← IO.getStdin) (kinds.map (·, 0)) 0
  let missing := counts.filter (·.2 = 0)
  IO.println s!"{counts.foldl (· + ·.2) 0 - wrong} cases agree: {String.intercalate ", " (counts.map fun (k, n) => s!"{k} {n}")}"
  for (k, _) in missing do IO.eprintln s!"no case of {k} was compared"
  if wrong > 0 then IO.eprintln s!"{wrong} cases differ"
  return if wrong = 0 && missing.isEmpty then 0 else 1
