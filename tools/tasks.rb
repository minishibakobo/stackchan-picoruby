TASKS = {}
INVOKED = {}

def task(name, needs = [], &body)
  TASKS[name] = [needs, body]
end

def invoke(name)
  return if INVOKED[name]
  INVOKED[name] = true
  needs, body = TASKS.fetch(name)
  needs.each { |need| invoke(need) }
  body.call
end

def run_named_task(prefixes)
  name = ARGV.fetch(0) { abort "usage: #{$PROGRAM_NAME} TASK" }
  abort "#{$PROGRAM_NAME} does not run #{name}" unless name.start_with?(*prefixes) && TASKS.key?(name)
  invoke(name)
end

def sh(*cmd)
  env = cmd.first.is_a?(Hash) ? cmd.shift : {}
  $stderr.puts [*env.map { |k, v| "#{k}=#{v}" }, *cmd].join(" ")
  system(env, *cmd) or abort "Command failed with status (#{$?.exitstatus}): [#{cmd.join(' ')}]"
end
