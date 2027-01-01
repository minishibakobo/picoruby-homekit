module HAP
  # The switches of an accessory, on a verified connection
  class Accessory
    SUFFIX = "-0000-1000-8000-0026BB765291"
    NAME = "23"
    ON = "25"

    def initialize(connection)
      @connection = connection
    end

    # [{ aid:, iid:, name:, on: }, ...]
    def switches
      found = []
      request("GET", "/accessories")["accessories"].each do |accessory|
        accessory["services"].each do |service|
          on = characteristic(service, ON)
          next unless on
          name = characteristic(service, NAME)
          found << { aid: accessory["aid"], iid: on["iid"], name: name ? name["value"] : "#{accessory["aid"]}.#{on["iid"]}",
                     on: on?(on["value"]) }
        end
      end
      found
    end

    def write(aid, iid, on)
      put("aid" => aid, "iid" => iid, "value" => on)
    end

    def read(aid, iid)
      on?(request("GET", "/characteristics?id=#{aid}.#{iid}")["characteristics"][0]["value"])
    end

    # From now on the accessory tells when somebody else changes the switch.
    def subscribe(aid, iid)
      put("aid" => aid, "iid" => iid, "ev" => true)
    end

    # What the accessory has told since the last call: [[aid, iid, on], ...]
    def changes
      @connection.take_events.flat_map do |body|
        JSON.parse(body)["characteristics"].map { |change| [change["aid"], change["iid"], on?(change["value"])] }
      end
    end

    private

    def put(characteristic)
      request("PUT", "/characteristics", JSON.generate("characteristics" => [characteristic]))
    end

    def request(method, path, body = nil)
      status, answer = @connection.request(method, path, body)
      raise Error, "#{method} #{path}: #{status} #{answer}" unless status == 200 || status == 204
      answer.empty? ? nil : JSON.parse(answer)
    end

    # A type is written short, or as the whole UUID.
    def characteristic(service, type)
      service["characteristics"].find do |characteristic|
        characteristic["type"].upcase.delete_suffix(SUFFIX).sub(/\A0+/, "") == type
      end
    end

    def on?(value)
      value == true || value == 1
    end
  end
end
