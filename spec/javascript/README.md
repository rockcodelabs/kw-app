# JavaScript specs

Tests for `app/assets/library_javascripts/library_label_print.js` (direct Web Bluetooth label printing).

Run from the repo root with Node 20+ (host Node, not Docker; built-in `node:test` only, no npm packages needed):

```sh
/opt/homebrew/bin/node --test spec/javascript/
```

- The real `public/vendor/niimbluelib-0.49.1.min.js` is evaluated in a `node:vm` context.
- The printer is a D110_M / protocol v4 simulator: a subclass of the library's `NiimbotVirtualClient` that overrides
  `virtualSend()` to answer the print protocol, so the library's real `D110M_V4` print task runs end to end.
- The DOM layer runs against a small fake DOM.
- No real printer and no real Bluetooth are involved; physical label orientation and Web Bluetooth behaviour in
  Bluefy / Chrome still have to be checked by hand.
