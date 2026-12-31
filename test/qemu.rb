require "json"

class Qemu
  PATH = ENV["QEMU"] || Dir[File.join(ENV["IDF_TOOLS_PATH"] || File.expand_path("~/.espressif"), "tools/qemu-xtensa/*/qemu/bin/qemu-system-xtensa")].max ||
         abort("no QEMU; run idf_tools.py install qemu-xtensa")
  EFUSE = Array.new(1024, 0).tap { |bytes| bytes[37] = 0x0c; bytes[64] = 0x01 }.pack("C*")

  attr_reader :host, :port

  def initialize(build)
    @build = build
    @host = "127.0.0.1"
    @port = Integer(ENV.fetch("HAP_PORT", "18080"))
  end

  def boot(fresh: true)
    stop
    merge_flash if fresh
    File.binwrite("#{@build}/qemu_efuse.bin", EFUSE)
    keyboard, @terminal = IO.pipe
    @pid = Process.spawn(PATH, "-M", "esp32s3", "-m", "8M", "-display", "none", "-monitor", "none", "-serial", "stdio",
                         "-drive", "file=#{@build}/qemu_flash.bin,if=mtd,format=raw",
                         "-drive", "file=#{@build}/qemu_efuse.bin,if=none,format=raw,id=efuse",
                         "-global", "driver=nvram.esp32s3.efuse,property=drive,value=efuse",
                         "-global", "driver=timer.esp32s3.timg,property=wdt_disable,value=true",
                         "-nic", "user,id=net,model=open_eth,hostfwd=tcp:#{@host}:#{@port}-:80",
                         "-object", "filter-dump,id=dump,netdev=net,file=#{@build}/qemu.pcap",
                         in: keyboard, %i[out err] => "#{@build}/qemu.log")
  end

  def stop
    return unless @pid
    Process.kill("TERM", @pid)
    Process.wait(@pid)
    @pid = nil
  end

  def log = File.binread("#{@build}/qemu.log")

  def announced?(flag) = announced("sf") == flag.to_s

  def announced(key) = File.binread("#{@build}/qemu.pcap").scan(/_hap.*?\b#{key}=(\d+)/mn).last&.first

  private

  def merge_flash
    arguments = JSON.parse(File.read("#{@build}/flasher_args.json"))
    size = Integer(arguments["flash_settings"]["flash_size"].delete_suffix("MB")) * 1024 * 1024
    flash = "\xFF".b * size
    arguments["flash_files"].each do |offset, file|
      image = File.binread("#{@build}/#{file}")
      flash[Integer(offset), image.bytesize] = image
    end
    raise "the images do not fit in the flash" if flash.bytesize != size
    File.binwrite("#{@build}/qemu_flash.bin", flash)
  end
end
