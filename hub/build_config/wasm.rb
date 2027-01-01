# PicoRuby for the browser with picoruby-hap, after picoruby's own picoruby-wasm.rb. The values are explained there.
# It has only the gems that the hub and its rules need, which makes it a quarter smaller.
MRuby::CrossBuild.new("picoruby-hub") do |conf|
  conf.toolchain :clang
  conf.ports :posix

  conf.cc.command = "emcc"
  conf.linker.command = "emcc"
  conf.archiver.command = "emar"
  conf.cc.flags << "-fwasm-exceptions"
  conf.cc.defines.push(
    "PICORB_PLATFORM_POSIX", "PICORB_PLATFORM_WASM", "MRB_TICK_UNIT=4", "MRB_TIMESLICE_TICK_COUNT=1",
    "MRB_32BIT", "MRB_INT32", "MRB_WORD_BOXING", "MRB_UTF8_STRING",
    "MRB_STR_LENGTH_MAX=0", "MRB_METHOD_CACHE_SIZE=1024", "MRB_SYMBOL_MAX=0", "MRB_ARY_LENGTH_MAX=0"
  )

  conf.picoruby(alloc_estalloc: false)
  %w[
    task proc-ext error binding eval toplevel-ext object-ext numeric-ext kernel-ext string-ext encoding array-ext hash-ext
    sprintf metaprog pack fiber enum-ext enumerator bigint
  ].each { |name| conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-#{name}" }
  conf.gem core: "picoruby-regexp"
  # JWT brings all of Mbed TLS, and MIDI is for its synthesizer. The hub uses neither.
  conf.gem core: "picoruby-wasm" do |spec|
    spec.dependencies.delete_if { |one| %w[picoruby-jwt picoruby-midibase].include?(one[:gem]) }
  end
  conf.gem gemdir: File.expand_path("../mrbgems/picoruby-hap", __dir__)
end
