# Builds the firmware of the test with the build of the repository's Rakefile, into hub/build/qemu.
require "rake"

hub = File.expand_path("..", __dir__)
Dir.chdir(File.dirname(hub))
load "Rakefile"
Object.send(:remove_const, :WORK)
WORK = "#{hub}/build"
build "qemu", "#{hub}/test/app.rb", "#{BOARDLESS}/firmware/sdkconfig.qemu"
