# PicoRuby for this computer with picoruby-hap. It runs the relay and the tests of the mrbgem.
load "#{MRUBY_ROOT}/build_config/picoruby-test.rb"

MRuby::Build.new("picoruby-test") do |conf|
  %w[bigint signal struct errno process].each do |name|
    conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-#{name}"
  end
  conf.gem core: "picoruby-socket"
  conf.gem core: "picoruby-digest"
  conf.gem gemdir: File.expand_path("../mrbgems/picoruby-hap", __dir__)
end
