# Runs the firmware of test/app.rb in QEMU, and the relay to it, until you press Ctrl-C.
# ruby test/demo.rb PICORUBY_COMMAND PORT
hub = File.expand_path("..", __dir__)
$LOAD_PATH << "#{hub}/../example/build/boardless/lib"
require "boardless"

picoruby, port = ARGV
abort "run picorake build:firmware first" unless File.directory?("#{hub}/build/qemu")
board = Boardless.new("#{hub}/build/qemu", forward: { 18080 => 80 })
board.boot
board.wait_for("HAP Started")
puts "The setup code is 111-22-333"
begin
  system(picoruby, "#{hub}/relay/relay.rb", port, "#{Boardless::HOST}:18080")
rescue Interrupt
  nil
end
