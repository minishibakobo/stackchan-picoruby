module StackChan
  class Controller
  end
end
load "#{ARGV[0]}/mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller/mind.rb"
puts StackChan::Controller::Mind.sight(ARGV[1]).to_s
