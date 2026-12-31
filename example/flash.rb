require "json"
require_relative "board"

begin
  arguments = JSON.parse(File.read("#{Board::BUILD}/flasher_args.json"))
  port = Board.find
  files = arguments["flash_files"].flat_map { |offset, file| [offset, "#{Board::BUILD}/#{file}"] }
  erase = ARGV.include?("--erase") ? ["--erase-all"] : []
  puts "writing to #{port}"
  output, ok = Board.esptool(port, "--baud", "460800", "write_flash", *erase, *arguments["write_flash_args"], *files)
  abort output unless ok
  puts "done"
rescue => e
  abort e.message
end
