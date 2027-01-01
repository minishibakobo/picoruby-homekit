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

## Try it on a Mac

You need [picorake](https://github.com/minishibakobo/picorake), CRuby 4 with Bundler, and these:

```sh
brew install emscripten brotli openssl
```

Build it in this directory:

```sh
picorake setup
picorake build
```

### With an accessory in QEMU

This needs no board, but ESP-IDF as the [example](../example/README.md) uses it, and the libraries of QEMU:

```sh
brew install libgcrypt glib pixman sdl2 libslirp
(cd .. && picorake setup)
picorake build:firmware
picorake demo
```

Open <http://localhost:8877/>, choose a passphrase, and pair with the code `111-22-333`. Turn on **Lamp**: the rule turns
on **Heater**. Turn off **Fan**: the board turns off **Lamp** by itself, and the rule follows.

### With your own accessory

```sh
picorake "serve[192.168.1.20:80]"    # separate more with spaces
```

`dns-sd -B _hap._tcp` lists the names of accessories, and `dns-sd -L "NAME" _hap._tcp` tells the host and the port of
one. An accessory has one owner: remove it from the Home app first.

About once in 256 times an accessory of picoruby-homekit refuses the right code. Enter it again.

## Rules

[`app/automation.rb`](app/automation.rb) holds your rules. Save it and reload the page.

```ruby
on("Lamp")  { turn_on "Heater" }
off("Lamp") { turn_off "Heater" }
```

A block runs when the switch changes, whoever changed it. `on?("Lamp")` tells how a switch is now. When two accessories
have a switch of the same name, a rule moves the one that you paired first. Rules run only while the page is open.

## The keys

Pairing makes a long-term key for each accessory. The page keeps them in the `localStorage` of the browser, sealed with
ChaCha20-Poly1305 and a key that Argon2id makes from your passphrase. Neither the passphrase nor that key is stored, so
the page asks for the passphrase each time you open it, and no rule runs before. The password manager of your browser can
remember it.

### Touch ID

After you unlock the hub, **Unlock with Touch ID next time** adds a passkey of this computer. Enter asks for the finger
when the page opens. It is your choice, and the passphrase always works too: type it when the finger fails, when the lid
is closed, or when the passkey is gone.

The passkey makes a secret (the PRF extension of WebAuthn) for this page and for one input. That secret seals the key that
the passphrase makes. Only the sealed key, the input and the name of the passkey are stored. The secret is not.

- There is no button when the browser has no such sensor. When its passkeys cannot make a secret, the page says so and adds
  nothing.
- It works at `http://localhost:8877/` only, because browsers have no passkeys for an address such as `127.0.0.1`. The
  browser keeps the keys of the two apart: **Remove** an accessory that you paired at `127.0.0.1` there, then pair it at
  `localhost`.
- It is a second door. Who can use the passkey opens the hub without the passphrase: on a Mac that may be who knows its
  password, and with a synced passkey also who can enter the account that syncs it.
- **Stop using Touch ID** removes the sealed key from the page. The passkey stays on the computer until you delete it in
  the settings, and until then it still opens an older copy of the browser's files.

### What this protects

- This protects a copy of the browser's files. It does not protect an open page from the extensions of your browser.
- There is no way back from a forgotten passphrase, and the hub cannot change it. **Forget all keys**
  starts over; reset each accessory then, because it still knows the old key.
- **Remove** ends the pairing on both sides.
- Keys that the first version of this prototype stored unsealed are sealed when you choose a passphrase. The browser may
  keep the old bytes in its files for a while. To be sure, remove the accessory and pair it again.

The relay listens on `127.0.0.1` only, refuses requests from other web pages, and connects only to the addresses that you
named.

## Tests

```sh
picorake test:gem        # the mrbgem, with the published test values of its cryptography
picorake test:relay      # the relay
picorake test:browser    # everything: a headless Chrome, the relay, and the firmware in QEMU
```

`test:browser` opens no window. It needs Chrome, or the path of another Chromium in `BROWSER_PATH`, and the firmware that
`picorake build:firmware` builds from [`test/app.rb`](test/app.rb).

They are tested on Linux, with Emscripten 7.0.5, Chromium and CRuby 4.0.6. The Mac, Safari, and real accessories are
untested. So is a real Touch ID: the tests use a pretend sensor in Chromium.
