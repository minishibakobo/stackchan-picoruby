# Chain DualKey: KEY1 (GPIO0) is the SDK's setup button, KEY2 (GPIO17) and this counter are Ruby's.
require "muse"
require "gpio"

key2 = GPIO.new(17, GPIO::IN | GPIO::PULL_UP)
count = 0

Muse.command("dualkey.key2", "Whether KEY2 of the Chain DualKey is held down now. Returns pressed.") do
  { "pressed" => key2.low? }
end

Muse.command("dualkey.count", "Add to a counter kept in the gadget's RAM. Returns count.",
             optional: { "by" => "integer" }) do |params|
  count += params["by"] || 1
  { "count" => count }
end

Muse.run
