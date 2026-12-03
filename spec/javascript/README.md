# JavaScript specs

Tests for the library scripts in `app/assets/library_javascripts/`:

- `library_label_print.js` (direct Web Bluetooth label printing, window-level singleton, Turbo-safe delegated wiring)
- `library_turbo.js` (keeps Turbo Drive inside `/admin/inventories`)
- syntax guard for all three scripts, including `library_inventory_scans.js` (the production Uglifier runs with `harmony: true`,
  which rejects `?.`, `??`, class fields and optional catch binding)

Run from the repo root with Node 20+ (host Node, not Docker; built-in `node:test` only, no npm packages needed):

```sh
/opt/homebrew/bin/node --test spec/javascript/
```

- The real `public/vendor/niimbluelib-0.49.1.min.js` is evaluated in a `node:vm` context.
- The printer is a D110_M / protocol v4 simulator: a subclass of the library's `NiimbotVirtualClient` that overrides
  `virtualSend()` to answer the print protocol, so the library's real `D110M_V4` print task runs end to end.
- The DOM layer runs against a small fake DOM (events bubble up to a fake `document`; `swap` simulates a Turbo body swap).
- Turbo itself (`public/vendor/turbo-<version>.js`) is NOT loaded here; the Turbo events are simulated. A real-browser
  check of Turbo navigation was done once by hand (Playwright, Chromium + WebKit) and is not part of this suite.
- No real printer and no real Bluetooth are involved; physical label orientation and Web Bluetooth behaviour in
  Bluefy / Chrome still have to be checked by hand.
