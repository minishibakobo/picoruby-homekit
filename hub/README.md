# hub

A prototype of a HomeKit controller in PicoRuby, in your browser. It pairs with an accessory, turns its switches on and
off, shows what changes, and runs your rules between switches.

It is not one of Apple's home hubs, and the Home app does not see it.

| Part | What it does | Runs on |
| --- | --- | --- |
| [`mrbgems/picoruby-hap`](mrbgems/picoruby-hap/README.md) | HAP, the protocol of HomeKit, and its cryptography. It opens no socket | Any PicoRuby on the mruby VM |
| `app` | The page, the switches, the rules and the keys | PicoRuby.wasm |
| `relay` | Serves the page, and carries bytes between it and the accessories that you name | PicoRuby on your computer |

A browser can neither open a TCP connection nor look for accessories. The relay does the first; you do the second, by
giving the address. What passes through the relay is encrypted after pairing, and it does not look at it.

## Try it

You need [picorake](https://github.com/minishibakobo/picorake), CRuby 4 with Bundler,
[Emscripten](https://emscripten.org/docs/getting_started/downloads.html) and `brotli`. On a Mac:
`brew install emscripten brotli openssl`.

```sh
cd hub
picorake setup
picorake build
picorake "serve[192.168.1.20:80]"    # the address of your accessory; separate more with spaces
```

Open the address that it prints, choose the accessory, and enter its setup code. An accessory has one owner: one that is
in the Home app must be removed there first.

Without an accessory, `picorake demo` runs one in QEMU. It needs the firmware of the [tests](#tests). Its code is
`111-22-333`.

On a Mac, `dns-sd -B _hap._tcp` lists the names of accessories, and `dns-sd -L "NAME" _hap._tcp` tells the host and the
port of one.

## Rules

[`app/automation.rb`](app/automation.rb) holds your rules. Save it and reload the page.

```ruby
on("Lamp")  { turn_on "Heater" }
off("Lamp") { turn_off "Heater" }
```

A block runs when the switch changes, whoever changed it. `on?("Lamp")` tells how a switch is now. When two accessories
have a switch of the same name, a rule moves the one that you paired first. Rules run only while the page is open.

## The keys

Pairing makes a long-term key. The page keeps it in the `localStorage` of the browser, unencrypted, and nowhere else.
Anyone who can use your browser profile can read it. If you clear the data of the site, the accessory still knows the
lost key: reset it before you pair it again. **Remove** ends the pairing on both sides.

The relay listens on `127.0.0.1` only, refuses requests from other web pages, and connects only to the addresses that you
named.

## Tests

```sh
picorake test:gem        # the mrbgem, with the published test values of its cryptography
picorake test:relay      # the relay
picorake test:browser    # everything: a headless Chrome, the relay, and the firmware in QEMU
```

`test:browser` needs Chrome, and the firmware of [`test/app.rb`](test/app.rb). Build that once, with ESP-IDF as the
[example](../example/README.md) needs it:

```sh
(cd .. && picorake setup)
picorake build:firmware
```
