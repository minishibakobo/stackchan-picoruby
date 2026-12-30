module Muse
  class Error < StandardError; end

  POLL_MS = 20
  TIMEOUT_MS = 10_000

  def self.command(name, description, required: {}, optional: {}, timeout_ms: TIMEOUT_MS, &block)
    raise ArgumentError, "#{name}: no block" unless block
    id = _add_command(name, description, _types(required), _types(optional), timeout_ms)
    raise Error, "#{name}: a command of that name, too many commands or too much text" unless id
    (@blocks ||= {})[id] = block
    nil
  end

  def self.process
    while request = _take
      slot, id, params = request
      _answer(slot, @blocks[id], params)
    end
  end

  def self.run
    _ready
    while true
      process
      sleep_ms POLL_MS
    end
  end

  def self._types(params)
    types = {}
    params.each { |name, type| types[name.to_s] = { "type" => type.to_s } }
    types
  end

  def self._answer(slot, block, params)
    result = block.call(params)
    raise TypeError, "the block returned #{result.class}, not Hash" unless result.is_a?(Hash)
    _reply(slot, result)
  rescue Exception => e
    puts "muse: #{e.class}: #{e.message}"
    _fail(slot, "ruby_error", "#{e.class}: #{e.message}")
  end
end
