MRuby::Gem::Specification.new('picoruby-hap') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'The controller side of HomeKit (HAP), free of any transport'

  mruby_gems = "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems"
  %w[mruby-bigint mruby-numeric-ext mruby-string-ext mruby-array-ext mruby-enum-ext mruby-pack].each do |name|
    spec.add_dependency name, gemdir: "#{mruby_gems}/#{name}"
  end
  spec.add_dependency 'picoruby-json'
  spec.add_dependency 'picoruby-random'

  monocypher = "#{dir}/lib/monocypher"
  spec.cc.include_paths << monocypher
  spec.objs += Dir["#{monocypher}/*.c"].map { |file| file.relative_path_from(dir).pathmap("#{build_dir}/%X.o") }
end
