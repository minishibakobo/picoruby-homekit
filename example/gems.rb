MRuby::CrossBuild.new('esp32-picoruby') do |conf|
  conf.gem gemdir: File.expand_path('..', __dir__)
end
