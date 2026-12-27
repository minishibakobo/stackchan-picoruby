import Lean
import Theorems.Adpcm
import Theorems.Ring
import Theorems.Stream
import Theorems.HandOff
import Theorems.Goals
import Theorems.Head

open Lean Elab Command

elab "#every_theorem_is_proved" : command => do
  let env ← getEnv
  for (name, info) in env.constants.toList do
    let ours := (env.getModuleIdxFor? name).any fun i => (`Theorems).isPrefixOf (env.header.moduleNames[i]!)
    if ours && info matches ConstantInfo.thmInfo _ then
      for used in ← collectAxioms name do
        unless [``propext, ``Quot.sound, ``Classical.choice].contains used do
          logError m!"{name} rests on {used}"

#every_theorem_is_proved
