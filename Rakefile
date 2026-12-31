require "open3"

SDK_URL = "https://github.com/espressif/esp-homekit-sdk.git"
SDK_COMMIT = "7aba0cf7804daf427142bc9be2f8285dc8f6491a"
R2P2_URL = "https://github.com/picoruby/R2P2-ESP32.git"
R2P2_COMMIT = "bdb575aeeb61292dfe5a0b007968599a63700b90"

EXAMPLE = "#{Dir.pwd}/example"
WORK = "#{EXAMPLE}/build"
SDK = "#{WORK}/esp-homekit-sdk"
R2P2 = "#{WORK}/R2P2-ESP32"
PICORUBY = "#{R2P2}/components/picoruby-esp32/picoruby"
IDF_EXPORT = ENV["IDF_EXPORT"] || "#{ENV["HOME"]}/esp/esp-idf-v5.5.4/export.sh"

def checkout(url, commit, dir)
  sh "git", "init", "-q", dir unless File.directory?("#{dir}/.git")
  _, found = Open3.capture2e("git", "-C", dir, "cat-file", "-e", "#{commit}^{commit}")
  sh "git", "-C", dir, "fetch", "-q", "--depth", "1", url, commit unless found.success?
  sh "git", "-C", dir, "checkout", "-q", "-f", "--detach", commit
end

def build(target, app, console)
  abort "run picorake setup first" unless File.directory?(PICORUBY)
  cruby = RbConfig::CONFIG["bindir"]
  env = {
    "PATH" => "#{cruby}:#{ENV["PATH"]}", "LC_ALL" => "C.UTF-8",
    "HOMEKIT_SDK" => SDK, "R2P2" => R2P2, "TARGET" => target, "PICORB_VM" => "mruby", "IDF_TARGET" => "esp32s3",
    "PICORUBY_EXTRA_GEMS" => "#{EXAMPLE}/gems.rb", "STORAGE_DIR" => "#{WORK}/#{target}.storage"
  }
  unless File.exist?("#{PICORUBY}/bin/mrbc")
    sh env, "#{cruby}/bundle", "install", chdir: PICORUBY
    sh env, "#{cruby}/rake", chdir: PICORUBY
  end
  mkdir_p "#{WORK}/#{target}.storage/home"
  sh "#{PICORUBY}/bin/mrbc", "-o", "#{WORK}/#{target}.storage/home/app.mrb", app

  rm_rf "#{PICORUBY}/build/esp32-picoruby"
  rm_f "#{WORK}/#{target}/sdkconfig"
  defaults = "#{EXAMPLE}/firmware/sdkconfig.defaults;#{EXAMPLE}/firmware/sdkconfig.#{console}"
  sh env, "bash", "-c", '. "$1" >/dev/null && shift && exec idf.py "$@"', "idf", IDF_EXPORT,
     "-C", "#{EXAMPLE}/firmware", "-B", "#{WORK}/#{target}", "-DSDKCONFIG=#{WORK}/#{target}/sdkconfig",
     "-DSDKCONFIG_DEFAULTS=#{defaults}", "-DPICORB_VM=mruby", "build"
end

desc "Download R2P2-ESP32 and esp-homekit-sdk into example/build"
task :setup do
  mkdir_p WORK
  checkout SDK_URL, SDK_COMMIT, SDK
  checkout R2P2_URL, R2P2_COMMIT, R2P2
  sh "git", "-C", R2P2, "submodule", "--quiet", "update", "--init", "--recursive", "--depth", "1", "--jobs", "8"
  config = "#{R2P2}/components/picoruby-esp32/build_config/xtensa-esp-picoruby.rb"
  unless File.read(config).include?("PICORUBY_EXTRA_GEMS")
    File.open(config, "a") { |file| file.write("\nload ENV['PICORUBY_EXTRA_GEMS'] if ENV['PICORUBY_EXTRA_GEMS']\n") }
  end
end

desc "Build the firmware with example/app.rb in it"
task :build do
  build "dualkey", "#{EXAMPLE}/app.rb", "usb"
end

desc "Write the firmware; the board keeps its Wi-Fi and pairing"
task :flash do
  ruby "example/flash.rb"
end

namespace :flash do
  desc "Erase everything on the board, then write the firmware"
  task :erase do
    ruby "example/flash.rb", "--erase"
  end
end

desc "Put the board on a Wi-Fi network that this Mac knows, or on the one you name"
task :wifi, [:network] do |_, args|
  system(RbConfig.ruby, "example/wifi.rb", *[args[:network]].compact) or exit 1
end

desc "Build the test firmware and check it in QEMU, without a board"
task :test do
  build "qemu", "test/app.rb", "qemu"
  ruby "test/check.rb"
end
