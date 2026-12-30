# The blocks check.rb calls.
require "muse"

count = 0

Muse.command("bench.add", "a + b", required: { "a" => "integer", "b" => "integer" }) do |params|
  { "sum" => params["a"] + params["b"] }
end

Muse.command("bench.echo", "Returns its params.") { |params| { "params" => params } }

Muse.command("bench.count", "Counts its calls.") { { "count" => (count += 1) } }

Muse.command("bench.raise", "Raises.") { raise ArgumentError, "from the block" }

Muse.command("bench.not_hash", "Returns an Integer.") { 42 }

Muse.command("bench.not_json", "Returns an object JSON has no form for.") { { "object" => Object.new } }

Muse.command("bench.sleep", "Sleeps ms.", required: { "ms" => "integer" }, timeout_ms: 1000) do |params|
  sleep_ms params["ms"]
  { "slept" => params["ms"] }
end

refused = nil
Muse.command("bench.refused", "Why the ninth command was refused.") { { "why" => refused } }

begin
  Muse.command("bench.ninth", "One command too many.") { {} }
rescue Muse::Error => e
  refused = e.message
end

Muse.run
