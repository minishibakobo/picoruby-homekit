# Runs the tests of the mrbgem on PicoRuby.
# ruby test/picotest.rb PICORUBY_SOURCE PICORUBY_COMMAND
require "json"
require "tmpdir"

source, ENV["RUBY"] = ARGV
require "#{source}/mrbgems/picoruby-picotest/mrblib/picotest"

Dir.mktmpdir do |directory|
  runner = Picotest::Runner.new(File.expand_path("../mrbgems/picoruby-hap/test", __dir__), tmpdir: directory)
  exit 1 unless runner.run.zero?
end
