// Run: node --test spec/javascript/   (see spec/javascript/README.md)
//
// The REAL niimbluelib build (public/vendor/niimbluelib-0.49.1.min.js) is evaluated in a vm context. The print protocol is
// answered by a small D110 / protocol v4 simulator built on the library's own NiimbotVirtualClient (see makeSimClass).
import { describe, it, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..', '..');
const modulePath = path.join(root, 'app/assets/library_javascripts/library_label_print.js');
const libPath = path.join(root, 'public/vendor/niimbluelib-0.49.1.min.js');
const require = createRequire(import.meta.url);

// ---------------------------------------------------------------------------------------------
// Loading the real library and our module

function loadLib() {
  const quiet = { log() {}, info() {}, debug() {}, warn() {}, error() {} };
  const sandbox = {
    console: quiet, navigator: {}, setTimeout, clearTimeout, setInterval, clearInterval,
    TextEncoder, TextDecoder, Uint8Array, DataView, ArrayBuffer, Promise, Symbol, Map, Set, Error
  };
  vm.createContext(sandbox);
  vm.runInContext(fs.readFileSync(libPath, 'utf8'), sandbox, { filename: libPath });
  return sandbox.niimbluelib;
}

const lib = loadLib();
const api = require(modulePath); // loaded without document/window: no DOM wiring happens here

function freshModule() {
  delete require.cache[require.resolve(modulePath)];
  return require(modulePath);
}

// ---------------------------------------------------------------------------------------------
// Synthetic images

const W = 320;
const H = 96;

function makeImageData(width, height, isBlack) {
  const data = new Uint8ClampedArray(width * height * 4);
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const v = isBlack(x, y) ? 0 : 255;
      const i = (y * width + x) * 4;
      data[i] = v; data[i + 1] = v; data[i + 2] = v; data[i + 3] = 255;
    }
  }
  return { data, width, height };
}

// Asymmetric black/white pattern standing in for a rendered label: edge bars, a diagonal, a block, stripes,
// empty columns (void rows once rotated) and one column (x=310) with a single black pixel so the library
// emits "indexed" row packets for it.
function patternBlack(x, y) {
  if (x < 3 || x >= W - 3) return true;
  if (x === 310) return y === 5;
  if (x >= 30 && x <= 290 && Math.round((x * (H - 1)) / (W - 1)) === y) return true;
  if (x >= 20 && x < 60 && y >= 20 && y < 40) return true;
  if (x >= 100 && x < 280 && y >= 50 && y < 80 && y % 8 < 3) return true;
  return false;
}

function rotate180(imageData) {
  const out = new Uint8ClampedArray(imageData.data.length);
  const total = imageData.width * imageData.height;
  for (let i = 0; i < total; i++) {
    const j = total - 1 - i;
    for (let k = 0; k < 4; k++) { out[j * 4 + k] = imageData.data[i * 4 + k]; }
  }
  return { data: out, width: imageData.width, height: imageData.height };
}

function plain(rowsData) {
  return rowsData.map((r) => ({
    dataType: r.dataType, rowNumber: r.rowNumber, repeat: r.repeat, blackPixelsCount: r.blackPixelsCount,
    rowDataBlack: r.rowDataBlack ? Array.from(r.rowDataBlack) : null
  }));
}

// Expands an EncodedImage back into grid[row][col] (true = black).
function decodeEncoded(encoded) {
  const grid = Array.from({ length: encoded.rows }, () => new Array(encoded.cols).fill(false));
  for (const r of encoded.rowsData) {
    if (r.dataType !== 'pixels') { continue; }
    for (let rep = 0; rep < r.repeat; rep++) {
      for (let col = 0; col < encoded.cols; col++) {
        grid[r.rowNumber + rep][col] = (r.rowDataBlack[col >> 3] & (1 << (7 - (col & 7)))) !== 0;
      }
    }
  }
  return grid;
}

// ---------------------------------------------------------------------------------------------
// D110 (model id 2320 = D110_M, protocol v4) printer simulator on top of the library's NiimbotVirtualClient.
// The virtual client normally replays a hex dump; here virtualSend() is overridden to answer programmatically,
// because the whole print conversation depends on the image and page count.

function packetBytes(cmd, payload) {
  let checksum = cmd ^ payload.length;
  payload.forEach((b) => { checksum ^= b; });
  return new Uint8Array([0x55, 0x55, cmd, payload.length, ...payload, checksum, 0xaa, 0xaa]);
}

function makeSimClass(L) {
  return class Sim extends L.NiimbotVirtualClient {
    constructor(opts = {}) {
      super();
      this.opts = opts;
      this.log = []; // every packet the library sent: { cmd, data }
      this.unknown = [];
      this.pageSizes = 0;
      this.pagesEnded = 0;
      this.setPacketInterval(0);
      this.setFetchRfidOnPrintEnd(false);
    }

    count(cmd) { return this.log.filter((e) => e.cmd === cmd).length; }

    virtualSend(bytes) {
      const off = bytes[0] === 3 ? 1 : 0; // Connect is prefixed with 0x03
      const cmd = bytes[off + 2];
      const data = bytes.slice(off + 4, off + 4 + bytes[off + 3]);
      this.log.push({ cmd, data });
      if (this.opts.onCommand) { this.opts.onCommand(cmd, data); }

      // Answers must arrive after the library registered its waiter, hence the timeout (like the library's own virtual client).
      const reply = (respCmd, payload) => setTimeout(() => this.processRawPacket(packetBytes(respCmd, payload)), 1);
      const ok = (respCmd) => reply(respCmd, [1]);

      switch (cmd) {
        case 0xc1: return reply(0xc2, [3]); // ConnectedV3
        case 0xa5: return reply(0xb5, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 1]); // v3.01 -> protocol version 4
        case 0x40:
          if (data[0] === 8) { return reply(0x48, [0x09, 0x10]); } // PrinterModelId 2320 = D110_M
          return reply(0x00, [1]); // not supported (the library tolerates it for optional info)
        case 0x23: return ok(0x33); // SetLabelType
        case 0x21: return ok(0x31); // SetDensity
        case 0x01: this.pagesEnded = 0; return ok(0x02); // PrintStart (a real printer counts pages per print task)
        case 0x13: // SetPageSize
          this.pageSizes++;
          if (this.opts.failOnPage === this.pageSizes) { return reply(0xdb, [1]); } // PrintError: cover open
          return ok(0x14);
        case 0xe3: // PageEnd
          this.pagesEnded++;
          return ok(0xe4);
        case 0xa3: return reply(0xb3, [this.pagesEnded >> 8, this.pagesEnded & 255, 100, 100]); // PrintStatus
        case 0xf3: return ok(0xf4); // PrintEnd
        case 0x83: case 0x84: case 0x85: return undefined; // bitmap rows are one-way
        case 0xdc: if (data[0] === 1) { return undefined; } // one-way heartbeat sent after PrintEnd
        // falls through
        default:
          this.unknown.push(cmd);
          return reply(0x00, [1]);
      }
    }
  };
}

const Sim = makeSimClass(lib);

// Rebuilds grid[row][col] from the bitmap packets the library sent to the printer.
function decodeWire(sim, rows, cols) {
  const grid = Array.from({ length: rows }, () => new Array(cols).fill(false));
  const kinds = new Set();
  for (const { cmd, data } of sim.log) {
    if (cmd !== 0x83 && cmd !== 0x84 && cmd !== 0x85) { continue; }
    kinds.add(cmd);
    const pos = (data[0] << 8) | data[1];
    if (cmd === 0x84) { continue; } // empty rows
    const repeat = data[5];
    for (let rep = 0; rep < repeat; rep++) {
      if (cmd === 0x85) {
        for (let col = 0; col < cols; col++) {
          if (data[6 + (col >> 3)] & (1 << (7 - (col & 7)))) { grid[pos + rep][col] = true; }
        }
      } else {
        for (let i = 6; i < data.length; i += 2) { grid[pos + rep][(data[i] << 8) | data[i + 1]] = true; }
      }
    }
  }
  return { grid, kinds };
}

// ---------------------------------------------------------------------------------------------
// Test harness: globals the module looks up lazily (window.location, document meta, fetch)

function setGlobal(name, value) {
  const had = Object.prototype.hasOwnProperty.call(globalThis, name);
  const desc = Object.getOwnPropertyDescriptor(globalThis, name);
  Object.defineProperty(globalThis, name, { value, configurable: true, writable: true, enumerable: true });
  return () => {
    if (had) { Object.defineProperty(globalThis, name, desc); } else { delete globalThis[name]; }
  };
}

let restores = [];
function installGlobals(extra = {}) {
  const location = { href: 'https://panel.test/library/books/1', origin: 'https://panel.test' };
  const meta = { getAttribute: (n) => (n === 'content' ? 'tok123' : null) };
  const globals = Object.assign({
    window: { location },
    document: { querySelector: (sel) => (sel === 'meta[name="csrf-token"]' ? meta : null) }
  }, extra);
  restores = Object.keys(globals).map((name) => setGlobal(name, globals[name]));
  return globals;
}
function uninstallGlobals() {
  restores.reverse().forEach((r) => r());
  restores = [];
}

function makeFetch(events, failStatusByUrl = {}) {
  const calls = [];
  const fn = async (url, init) => {
    calls.push({ url, init });
    events.push('mark:' + url);
    if (failStatusByUrl[url]) { return { ok: false, status: failStatusByUrl[url], url }; }
    return { ok: true, status: 200, url: url + '#redirected' };
  };
  fn.calls = calls;
  return fn;
}

function labelJob(n, mark) {
  return { png: `/labels/${n}.png`, title: `Etykieta ${n}`, mark: mark === undefined ? null : mark };
}
function markFor(n) {
  return { url: `/library/marks/${n}`, params: { printed: 'label', return_to: 'book' } };
}

// Runs printJobs against a freshly connected simulator and records everything.
async function simulate({ jobs, flip = false, simOpts = {}, failStatusByUrl = {}, image = patternBlack }) {
  const events = [];
  const fetchFn = makeFetch(events, failStatusByUrl);
  const globals = installGlobals({ fetch: fetchFn });
  const sim = new Sim(Object.assign({}, simOpts, {
    onCommand: (cmd) => { if ([0x01, 0x13, 0xe3, 0xf3].includes(cmd)) { events.push('wire:' + cmd.toString(16)); } }
  }));
  await sim.connect();
  sim.unknown.length = 0; // connect-time optional queries (sound, rfid, ...) are answered "not supported"; only print-time matters

  const counts = { printInit: 0, printPage: 0, waitForPageFinished: 0, waitForFinished: 0, printEnd: 0 };
  const taskCalls = [];
  const originalNewPrintTask = sim.protocol.newPrintTask.bind(sim.protocol);
  sim.protocol.newPrintTask = (name, options) => {
    taskCalls.push({ name, options });
    const task = originalNewPrintTask(name, options);
    Object.keys(counts).forEach((method) => {
      const original = task[method].bind(task);
      task[method] = (...args) => { counts[method]++; events.push(method); return original(...args); };
    });
    return task;
  };

  const statuses = [];
  const getClientCalls = [];
  const loaded = [];
  try {
    const result = await api.printJobs({
      jobs, lib, flip,
      getClient: async () => { getClientCalls.push(1); return sim; },
      loadImage: async (url) => { loaded.push(url); return makeImageData(W, H, image); },
      onStatus: (code, detail) => statuses.push({ code, detail })
    });
    return { result, sim, events, counts, taskCalls, statuses, getClientCalls, loaded, fetchFn, location: globals.window.location };
  } finally {
    uninstallGlobals();
  }
}

const codes = (statuses) => statuses.map((s) => s.code);

// ---------------------------------------------------------------------------------------------

describe('simulated printer', () => {
  it('is detected as D110_M protocol 4 and picks the D110M_V4 print task', async () => {
    const sim = new Sim();
    await sim.connect();
    assert.equal(sim.getModelMetadata().model, 'D110_M');
    assert.equal(sim.getModelMetadata().printheadPixels, 96);
    assert.equal(sim.getPrinterInfo().protocolVersion, 4);
    assert.equal(sim.getPrintTaskType(), 'D110M_V4');
  });
});

describe('image encoding', () => {
  it('(a) rotates 320x96 to cols 96 / rows 320 and puts a pixel where the "left" math says', () => {
    const image = makeImageData(W, H, (x, y) => x === 5 && y === 10);
    const encoded = api.encodeLabel(image, { lib });

    assert.equal(encoded.cols, 96);
    assert.equal(encoded.rows, 320);

    // 'left': source (x=5, y=10) -> row = x = 5, col = height-1-y = 85 -> byte 10, bit (7 - 85 % 8) = 2
    const pixelRows = encoded.rowsData.filter((r) => r.dataType === 'pixels');
    assert.equal(pixelRows.length, 1);
    assert.equal(pixelRows[0].rowNumber, 5);
    assert.equal(pixelRows[0].repeat, 1);
    assert.equal(pixelRows[0].blackPixelsCount, 1);
    assert.equal(pixelRows[0].rowDataBlack.length, 12);
    assert.equal(pixelRows[0].rowDataBlack[10], 1 << 2);
    assert.equal(pixelRows[0].rowDataBlack.filter((b) => b !== 0).length, 1);
    assert.equal(decodeEncoded(encoded)[5][85], true);
  });

  it('(a) makeImageSource matches the library CanvasImageSource index math', () => {
    const image = makeImageData(W, H, patternBlack);
    const source = api.makeImageSource(image, false);
    assert.equal(source.width, W);
    assert.equal(source.height, H);
    for (const [x, y] of [[0, 0], [95, 319], [10, 5], [50, 100], [85, 5]]) {
      const idx = ((H - 1 - x) * W + y) * 4;
      const expected = image.data[idx + 2] | (image.data[idx + 1] << 8) | (image.data[idx] << 16);
      assert.equal(source.getPixelColor(x, y, 'left'), expected);
    }
    assert.equal(source.getPixelColor(310, 5, 'top'), 0x000000);
    assert.equal(source.getPixelColor(311, 5, 'top'), 0xffffff);
  });

  it('(b) flip=true is the 180 degree rotation of flip=false', () => {
    const image = makeImageData(W, H, patternBlack);
    const flipped = api.encodeLabel(image, { lib, flip: true });
    const rotatedThenPlain = api.encodeLabel(rotate180(image), { lib, flip: false });
    const plainEncoded = api.encodeLabel(image, { lib, flip: false });

    assert.deepEqual(plain(flipped.rowsData), plain(rotatedThenPlain.rowsData));
    assert.notDeepEqual(plain(flipped.rowsData), plain(plainEncoded.rowsData));
    assert.equal(flipped.cols, 96);
    assert.equal(flipped.rows, 320);

    // single pixel: source (5,10) lands at (W-1-5, H-1-10) = (314, 85) -> row 314, col = H-1-85 = 10
    const one = api.encodeLabel(makeImageData(W, H, (x, y) => x === 5 && y === 10), { lib, flip: true });
    assert.equal(decodeEncoded(one)[314][10], true);
  });

  it('treats transparent pixels as white', () => {
    const image = makeImageData(W, H, () => false);
    for (let i = 0; i < W * H; i++) { image.data[i * 4] = 0; image.data[i * 4 + 1] = 0; image.data[i * 4 + 2] = 0; image.data[i * 4 + 3] = 0; }
    const encoded = api.encodeLabel(image, { lib });
    // (the encoder interleaves a 'check' marker every 200 rows)
    const rows = encoded.rowsData.filter((r) => r.dataType !== 'check');
    assert.ok(rows.every((r) => r.dataType === 'void'));
    assert.equal(rows.reduce((sum, r) => sum + r.repeat, 0), 320);
  });

  it('(f) round-trips a 320x96 black/white test pattern through the real ImageEncoder', () => {
    const image = makeImageData(W, H, patternBlack);
    const encoded = api.encodeLabel(image, { lib });
    const grid = decodeEncoded(encoded);

    let sourceBlack = 0;
    let gridBlack = 0;
    for (let y = 0; y < H; y++) {
      for (let x = 0; x < W; x++) {
        const black = patternBlack(x, y);
        if (black) { sourceBlack++; }
        assert.equal(grid[x][H - 1 - y], black, `pixel (${x},${y})`);
      }
    }
    grid.forEach((row) => row.forEach((v) => { if (v) { gridBlack++; } }));
    assert.equal(gridBlack, sourceBlack);
    assert.ok(sourceBlack > 500);
    assert.ok(encoded.rowsData.some((r) => r.dataType === 'void'));
    assert.ok(encoded.rowsData.some((r) => r.dataType === 'pixels' && r.blackPixelsCount <= 6));
  });

  it('rejects images taller than the print head and unusable image data', () => {
    assert.throws(() => api.encodeLabel(makeImageData(40, 97, () => false), { lib }), (e) => e.kwCode === 'bad_image');
    assert.throws(() => api.encodeLabel(null, { lib }), (e) => e.kwCode === 'bad_image');
  });
});

describe('printJobs with the simulated D110 (real library print task)', () => {
  it('(c) prints 2 jobs in one task, marks both after their page, then navigates to the last mark URL', async () => {
    const r = await simulate({ jobs: [labelJob(1, markFor(1)), labelJob(2, markFor(2))] });

    assert.equal(r.result.ok, true);
    assert.deepEqual(r.counts, { printInit: 1, printPage: 2, waitForPageFinished: 2, waitForFinished: 1, printEnd: 1 });
    assert.equal(r.getClientCalls.length, 1);
    assert.deepEqual(r.loaded, ['/labels/1.png', '/labels/2.png']);

    // one task with the documented options
    assert.equal(r.taskCalls.length, 1);
    assert.equal(r.taskCalls[0].name, 'D110M_V4');
    assert.deepEqual(r.taskCalls[0].options, {
      totalPages: 2, statusPollIntervalMs: 100, statusTimeoutMs: 8000,
      pageColor: lib.PageColorType.SingleColor, density: 3, labelType: lib.LabelType.WithGaps
    });

    // what the printer really received
    assert.equal(r.sim.count(0x01), 1);
    assert.deepEqual(Array.from(r.sim.log.find((e) => e.cmd === 0x01).data.slice(0, 2)), [0, 2]); // totalPages
    assert.deepEqual(Array.from(r.sim.log.find((e) => e.cmd === 0x21).data), [3]); // density
    assert.deepEqual(Array.from(r.sim.log.find((e) => e.cmd === 0x23).data), [lib.LabelType.WithGaps]);
    assert.equal(r.sim.count(0x13), 2);
    assert.deepEqual(Array.from(r.sim.log.find((e) => e.cmd === 0x13).data.slice(0, 4)), [0x01, 0x40, 0x00, 96]); // rows 320, cols 96
    assert.equal(r.sim.count(0xe3), 2);
    assert.equal(r.sim.count(0xf3), 1);
    assert.deepEqual(r.sim.unknown, []);

    assert.deepEqual(codes(r.statuses), ['connecting', 'connected', 'preparing', 'printing', 'marking', 'printing', 'marking', 'done']);
    assert.deepEqual(r.statuses.filter((s) => s.code === 'printing').map((s) => s.detail), [{ page: 1, total: 2 }, { page: 2, total: 2 }]);
    assert.deepEqual(r.statuses[r.statuses.length - 1].detail, { printed: 2, marked: 2, redirectUrl: '/library/marks/2#redirected' });

    // marks after their own page finished, before the next page is sent
    const ev = r.events;
    const idx = (name, nth = 0) => ev.map((e, i) => (e === name ? i : -1)).filter((i) => i >= 0)[nth];
    assert.ok(idx('wire:e3', 0) < idx('waitForPageFinished', 0));
    assert.ok(idx('waitForPageFinished', 0) < idx('mark:/library/marks/1'));
    assert.ok(idx('mark:/library/marks/1') < idx('wire:13', 1));
    assert.ok(idx('wire:e3', 1) < idx('waitForPageFinished', 1));
    assert.ok(idx('waitForPageFinished', 1) < idx('mark:/library/marks/2'));
    assert.ok(idx('mark:/library/marks/2') < idx('waitForFinished'));
    assert.ok(idx('waitForFinished') < idx('printEnd'));

    // request shape
    assert.equal(r.fetchFn.calls.length, 2);
    const first = r.fetchFn.calls[0];
    assert.equal(first.url, '/library/marks/1');
    assert.equal(first.init.method, 'PATCH');
    assert.deepEqual(first.init.headers, { 'Accept': 'text/html', 'X-CSRF-Token': 'tok123' });
    assert.equal(first.init.credentials, 'same-origin');
    assert.equal(first.init.redirect, 'follow');
    assert.deepEqual(Object.fromEntries(new URLSearchParams(first.init.body.toString())), { printed: 'label', return_to: 'book' });

    // navigation to the LAST mark response URL
    assert.equal(r.location.href, '/library/marks/2#redirected');
  });

  it('(c) never marks when mark is null and does not navigate', async () => {
    const r = await simulate({ jobs: [labelJob(1), labelJob(2, null)] });
    assert.equal(r.result.ok, true);
    assert.equal(r.fetchFn.calls.length, 0);
    assert.equal(r.location.href, 'https://panel.test/library/books/1');
    assert.deepEqual(codes(r.statuses), ['connecting', 'connected', 'preparing', 'printing', 'printing', 'done']);
    assert.deepEqual(r.statuses[r.statuses.length - 1].detail, { printed: 2, marked: 0, redirectUrl: null });
    assert.equal(r.counts.printEnd, 1);
  });

  it('(c) marks exactly the jobs that have a mark', async () => {
    const r = await simulate({ jobs: [labelJob(1), labelJob(2, markFor(2)), labelJob(3)] });
    assert.equal(r.result.ok, true);
    assert.deepEqual(r.fetchFn.calls.map((c) => c.url), ['/library/marks/2']);
    assert.deepEqual(codes(r.statuses), ['connecting', 'connected', 'preparing', 'printing', 'printing', 'marking', 'printing', 'done']);
    assert.equal(r.counts.printPage, 3);
    assert.equal(r.location.href, '/library/marks/2#redirected');
  });

  it('(c) calls printEnd exactly once even when the 2nd page throws, and does not mark/navigate for it', async () => {
    const r = await simulate({ jobs: [labelJob(1, markFor(1)), labelJob(2, markFor(2))], simOpts: { failOnPage: 2 } });

    assert.equal(r.result.ok, false);
    assert.equal(r.counts.printInit, 1);
    assert.equal(r.counts.printPage, 2);
    assert.equal(r.counts.waitForFinished, 0);
    assert.equal(r.counts.printEnd, 1);
    assert.equal(r.sim.count(0xf3), 1);
    assert.deepEqual(r.fetchFn.calls.map((c) => c.url), ['/library/marks/1']); // only the page that really printed
    assert.equal(r.location.href, 'https://panel.test/library/books/1');

    const last = r.statuses[r.statuses.length - 1];
    assert.equal(last.code, 'error');
    assert.equal(last.detail.code, 'print_failed');
    assert.match(last.detail.message, /^Nie udało się wydrukować: .+\. Sprawdź, czy drukarka jest włączona i zamknij aplikację NIIMBOT\.$/);
    assert.ok(!/\bat \w+.*\(/.test(last.detail.message), 'no stack trace');
    assert.ok(!codes(r.statuses).includes('done'));
  });

  it('(d) a failed mark says the label WAS printed, still prints the rest, and does not navigate', async () => {
    const r = await simulate({
      jobs: [labelJob(1, markFor(1)), labelJob(2, markFor(2))],
      failStatusByUrl: { '/library/marks/1': 422 }
    });

    assert.equal(r.result.ok, false);
    assert.equal(r.counts.printPage, 2);
    assert.equal(r.counts.waitForFinished, 1);
    assert.equal(r.counts.printEnd, 1);
    assert.equal(r.fetchFn.calls.length, 2);
    assert.equal(r.location.href, 'https://panel.test/library/books/1');

    const last = r.statuses[r.statuses.length - 1];
    assert.equal(last.code, 'error');
    assert.equal(last.detail.code, 'mark_failed');
    assert.match(last.detail.message, /Etykieta została wydrukowana, ale nie udało się zapisać oznaczenia wydruku/);
    assert.match(last.detail.message, /HTTP 422/);
  });

  it('(f) sends the 320x96 test pattern to the printer pixel-for-pixel (wire-level check)', async () => {
    const r = await simulate({ jobs: [labelJob(1)] });
    assert.equal(r.result.ok, true);

    const { grid, kinds } = decodeWire(r.sim, 320, 96);
    assert.deepEqual(Array.from(kinds).sort(), [0x83, 0x84, 0x85], 'bitmap, indexed and empty row packets all used');
    for (let y = 0; y < H; y++) {
      for (let x = 0; x < W; x++) {
        assert.equal(grid[x][H - 1 - y], patternBlack(x, y), `pixel (${x},${y})`);
      }
    }
  });

  it('flip=true reaches the printer as the 180 degree rotated image', async () => {
    const r = await simulate({ jobs: [labelJob(1)], flip: true });
    const { grid } = decodeWire(r.sim, 320, 96);
    for (let y = 0; y < H; y++) {
      for (let x = 0; x < W; x++) {
        assert.equal(grid[W - 1 - x][H - 1 - (H - 1 - y)], patternBlack(x, y), `pixel (${x},${y})`);
      }
    }
  });
});

describe('error mapping', () => {
  async function runWithGetClient(getClient) {
    installGlobals();
    const statuses = [];
    try {
      const result = await api.printJobs({
        jobs: [labelJob(1, markFor(1))], lib, getClient,
        loadImage: async () => makeImageData(W, H, patternBlack),
        onStatus: (code, detail) => statuses.push({ code, detail })
      });
      return { result, statuses };
    } finally {
      uninstallGlobals();
    }
  }
  const named = (name, message) => { const e = new Error(message || name); e.name = name; return e; };

  it('(d) picker cancel (NotFoundError) -> "Nie wybrano drukarki."', async () => {
    const { result, statuses } = await runWithGetClient(async () => { throw named('NotFoundError', 'User cancelled the requestDevice() chooser.'); });
    assert.equal(result.ok, false);
    assert.deepEqual(codes(statuses), ['connecting', 'error']);
    assert.deepEqual(statuses[1].detail, { code: 'no_device', message: 'Nie wybrano drukarki.' });
  });

  it('AbortError -> "Nie wybrano drukarki."; SecurityError/NotAllowedError -> Bluetooth not allowed', () => {
    assert.equal(api.mapError(named('AbortError')).message, 'Nie wybrano drukarki.');
    assert.equal(api.mapError(named('SecurityError')).message, 'Przeglądarka nie zezwoliła na Bluetooth.');
    assert.equal(api.mapError(named('NotAllowedError')).message, 'Przeglądarka nie zezwoliła na Bluetooth.');
    assert.equal(api.mapError(named('NotAllowedError')).code, 'not_allowed');
  });

  it('a GATT "No Services matching UUID found" NotFoundError is not reported as a cancelled picker', () => {
    const mapped = api.mapError(named('NotFoundError', 'No Services matching UUID e7810a71 found in Device.'));
    assert.equal(mapped.code, 'print_failed');
  });

  it('timeouts and other errors get the generic Polish message with a short reason', () => {
    const mapped = api.mapError(new Error('Timeout waiting response (waited for 0x2)\n    at Foo.bar (file.js:1:1)'));
    assert.equal(mapped.code, 'print_failed');
    assert.equal(mapped.message,
      'Nie udało się wydrukować: Timeout waiting response (waited for 0x2). Sprawdź, czy drukarka jest włączona i zamknij aplikację NIIMBOT.');
    assert.ok(api.mapError('boom').message.includes('boom'));
    assert.ok(api.mapError(undefined).message.startsWith('Nie udało się wydrukować: '));
  });

  it('(d) missing navigator.bluetooth -> Bluefy hint (via the real client provider)', async () => {
    const provider = api.createClientProvider({ lib, navigator: {} });
    const { result, statuses } = await runWithGetClient(provider.getClient);
    assert.equal(result.ok, false);
    assert.equal(statuses[statuses.length - 1].detail.code, 'unsupported');
    assert.equal(statuses[statuses.length - 1].detail.message,
      'Ta przeglądarka nie obsługuje Bluetooth. Na iPhonie otwórz stronę w przeglądarce Bluefy.');
    assert.equal(api.isSupported({}), false);
    assert.equal(api.isSupported({ bluetooth: {} }), false);
    assert.equal(api.isSupported({ bluetooth: { requestDevice() {} } }), true);
  });

  it('a throwing onStatus callback cannot abort printing', async () => {
    const events = [];
    installGlobals({ fetch: makeFetch(events) });
    try {
      const sim = new Sim();
      await sim.connect();
      const result = await api.printJobs({
        jobs: [labelJob(1)], lib, getClient: async () => sim,
        loadImage: async () => makeImageData(W, H, patternBlack),
        onStatus: () => { throw new Error('ui exploded'); }
      });
      assert.equal(result.ok, true);
    } finally {
      uninstallGlobals();
    }
  });
});

describe('job guards', () => {
  async function refused(jobs, extra = {}) {
    installGlobals();
    const statuses = [];
    let touched = 0;
    try {
      const result = await api.printJobs(Object.assign({
        jobs, lib,
        getClient: async () => { touched++; throw new Error('must not be called'); },
        loadImage: async () => { touched++; },
        onStatus: (code, detail) => statuses.push({ code, detail })
      }, extra));
      return { result, statuses, touched };
    } finally {
      uninstallGlobals();
    }
  }

  it('(e) refuses an empty job list', async () => {
    for (const jobs of [[], undefined, null, 'x']) {
      const { result, statuses, touched } = await refused(jobs);
      assert.equal(result.ok, false);
      assert.equal(statuses[0].code, 'error');
      assert.equal(statuses[0].detail.code, 'no_jobs');
      assert.equal(touched, 0);
    }
  });

  it('(e) refuses more than 50 jobs but accepts exactly 50', async () => {
    const many = Array.from({ length: 51 }, (_, i) => labelJob(i));
    const { result, statuses, touched } = await refused(many);
    assert.equal(result.ok, false);
    assert.equal(statuses.length, 1);
    assert.equal(statuses[0].detail.code, 'too_many_jobs');
    assert.equal(touched, 0);
    assert.equal(api.MAX_JOBS, 50);

    // 50 passes validation: it then fails at getClient (our stub), proving the guard did not trigger
    const fifty = await refused(Array.from({ length: 50 }, (_, i) => labelJob(i)));
    assert.deepEqual(codes(fifty.statuses), ['connecting', 'error']);
    assert.equal(fifty.statuses[1].detail.code, 'print_failed');
    assert.equal(fifty.touched, 1);
  });

  it('refuses malformed jobs and cross-origin mark URLs (the CSRF token must not leave the origin)', async () => {
    for (const jobs of [[{}], [{ png: 5 }], [null], [{ png: '/a.png', mark: { url: 5 } }],
      [{ png: '/a.png', mark: { url: 'https://evil.example/steal', params: {} } }]]) {
      const { result, statuses, touched } = await refused(jobs);
      assert.equal(result.ok, false);
      assert.equal(statuses[0].detail.code, 'bad_job');
      assert.equal(touched, 0);
    }
  });

  it('refuses to run without the library or with a broken image, before touching the printer', async () => {
    installGlobals();
    try {
      const noLib = await api.printJobs({ jobs: [labelJob(1)], lib: {}, getClient: async () => ({}), loadImage: async () => ({}), onStatus() {} });
      assert.equal(noLib.error.code, 'no_library');

      const sim = new Sim();
      await sim.connect();
      const broken = await api.printJobs({
        jobs: [labelJob(1)], lib, getClient: async () => sim,
        loadImage: async () => makeImageData(W, 200, () => false), onStatus() {}
      });
      assert.equal(broken.error.code, 'bad_image');
      assert.equal(sim.count(0x01), 0, 'printer was never put into print mode');
      assert.equal(sim.count(0xf3), 0);
    } finally {
      uninstallGlobals();
    }
  });
});

describe('client provider', () => {
  function makeFakeBluetoothLib() {
    const created = [];
    class FakeClient {
      constructor() { this.handlers = {}; this.connected = false; this.connectOptions = null; created.push(this); }
      on(name, fn) { this.handlers[name] = fn; }
      async connect(options) { this.connectOptions = options; this.connected = true; return {}; }
      async disconnect() { this.connected = false; }
      isConnected() { return this.connected; }
      drop() { this.connected = false; this.handlers.disconnect(); }
    }
    return { fakeLib: { NiimbotBluetoothClient: FakeClient }, created };
  }

  it('picks with acceptAllDevices + the NIIMBOT service, reuses the client while connected, re-picks after a disconnect', async () => {
    const { fakeLib, created } = makeFakeBluetoothLib();
    const picks = [];
    const nav = { bluetooth: { requestDevice: async (options) => { picks.push(options); return { id: 'dev' + picks.length }; } } };
    const provider = api.createClientProvider({ lib: fakeLib, navigator: nav });

    const a = await provider.getClient();
    const b = await provider.getClient();
    assert.equal(a, b);
    assert.equal(picks.length, 1);
    assert.deepEqual(picks[0], { acceptAllDevices: true, optionalServices: ['e7810a71-73ae-499d-8c15-faa9aef0c3f2'] });
    assert.deepEqual(created[0].connectOptions, { authorizedDevice: { id: 'dev1' } });

    created[0].drop();
    const c = await provider.getClient();
    assert.notEqual(c, a);
    assert.equal(picks.length, 2);
    assert.deepEqual(created[1].connectOptions, { authorizedDevice: { id: 'dev2' } });
  });

  it('does not keep a half-connected client when connect fails, and propagates the error', async () => {
    const { fakeLib, created } = makeFakeBluetoothLib();
    const nav = { bluetooth: { requestDevice: async () => ({}) } };
    const provider = api.createClientProvider({ lib: fakeLib, navigator: nav });
    fakeLib.NiimbotBluetoothClient.prototype.connect = async function () { throw new Error('GATT Server is disconnected'); };

    await assert.rejects(provider.getClient(), /GATT Server is disconnected/);
    assert.equal(created.length, 1);
    assert.equal(created[0].isConnected(), false);
  });

  it('propagates the picker cancel as NotFoundError', async () => {
    const { fakeLib } = makeFakeBluetoothLib();
    const cancel = new Error('User cancelled'); cancel.name = 'NotFoundError';
    const provider = api.createClientProvider({ lib: fakeLib, navigator: { bluetooth: { requestDevice: async () => { throw cancel; } } } });
    await assert.rejects(provider.getClient(), (e) => api.mapError(e).message === 'Nie wybrano drukarki.');
  });
});

describe('texts and parsing helpers', () => {
  it('maps status codes to Polish text', () => {
    assert.equal(api.statusText('connecting'), 'Łączenie z drukarką…');
    assert.equal(api.statusText('printing', { page: 2, total: 5 }), 'Drukowanie etykiety 2 z 5…');
    assert.equal(api.statusText('printing', { page: 1, total: 1 }), 'Drukowanie etykiety…');
    assert.equal(api.statusText('error', { message: 'Nie wybrano drukarki.' }), 'Nie wybrano drukarki.');
    for (const code of ['connected', 'preparing', 'marking', 'done']) { assert.ok(api.statusText(code, {}).length > 0, code); }
  });

  it('parses data-job / data-jobs defensively', () => {
    const button = (attrs) => ({ hasAttribute: (n) => n in attrs, getAttribute: (n) => (n in attrs ? attrs[n] : null) });
    assert.deepEqual(api.parseButtonJobs(button({ 'data-print-job': '', 'data-job': '{"png":"/a.png"}' })), { jobs: [{ png: '/a.png' }] });
    assert.deepEqual(api.parseButtonJobs(button({ 'data-print-all': '', 'data-jobs': '[{"png":"/a.png"},{"png":"/b.png"}]' })).jobs.length, 2);
    for (const attrs of [
      { 'data-print-job': '', 'data-job': '{oops' }, { 'data-print-job': '' }, { 'data-print-job': '', 'data-job': '[1]' },
      { 'data-print-job': '', 'data-job': 'null' }, { 'data-print-all': '', 'data-jobs': '{"a":1}' }, { 'data-print-all': '' }
    ]) {
      assert.deepEqual(api.parseButtonJobs(button(attrs)), { error: true }, JSON.stringify(attrs));
    }
  });
});

// ---------------------------------------------------------------------------------------------
// DOM wiring against a tiny fake DOM (selectors limited to what the module uses)

class FakeEl {
  constructor(tag, attrs = {}) {
    this.tag = tag; this.attrs = Object.assign({}, attrs); this.children = []; this.parent = null;
    this.listeners = {}; this.textContent = ''; this.disabled = false; this.checked = false;
  }
  append(child) { child.parent = this; this.children.push(child); return child; }
  getAttribute(n) { return n in this.attrs ? this.attrs[n] : null; }
  setAttribute(n, v) { this.attrs[n] = String(v); }
  removeAttribute(n) { delete this.attrs[n]; }
  hasAttribute(n) { return n in this.attrs; }
  addEventListener(type, fn) { (this.listeners[type] = this.listeners[type] || []).push(fn); }
  matches(selector) { return selector.split(',').some((part) => this.matchesOne(part.trim())); }
  matchesOne(sel) {
    const m = /^([a-z]+)?((?:\[[^\]]+\])*)$/.exec(sel);
    if (!m || (m[1] && m[1] !== this.tag)) { return false; }
    const attrs = m[2].match(/\[[^\]]+\]/g) || [];
    return attrs.every((a) => {
      const [name, value] = a.slice(1, -1).split('=');
      return value === undefined ? this.hasAttribute(name) : this.getAttribute(name) === value.replace(/^"|"$/g, '');
    });
  }
  closest(sel) { for (let e = this; e; e = e.parent) { if (e.matches(sel)) { return e; } } return null; }
  contains(other) { for (let e = other; e; e = e.parent) { if (e === this) { return true; } } return false; }
  querySelectorAll(sel) {
    const out = [];
    const walk = (el) => el.children.forEach((c) => { if (c.matches(sel)) { out.push(c); } walk(c); });
    walk(this);
    return out;
  }
  querySelector(sel) { return this.querySelectorAll(sel)[0] || null; }
  dispatch(type) {
    const event = { type, target: this, prevented: false, preventDefault() { this.prevented = true; } };
    for (let e = this; e; e = e.parent) { (e.listeners[type] || []).forEach((fn) => fn(event)); }
    return event;
  }
  click() { return this.dispatch('click'); }
}

// The document: events bubble up to it (delegation), and `swap` replaces the current <html> tree like a Turbo body swap.
class FakeDoc extends FakeEl {
  constructor() { super('#document'); this.readyState = 'complete'; this.current = null; }
  swap(html) { html.parent = this; this.current = html; }
  querySelectorAll(sel) { return this.current ? this.current.querySelectorAll(sel) : []; }
  querySelector(sel) { return sel === 'meta[name="csrf-token"]' ? { getAttribute: () => 'tok123' } : null; }
  fire(type) { return this.dispatch(type); }
}

async function waitFor(condition, label, timeoutMs = 8000) {
  const start = Date.now();
  while (!condition()) {
    if (Date.now() - start > timeoutMs) { throw new Error('timed out waiting for ' + label); }
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
}

describe('DOM wiring (fake DOM, real library, simulated printer)', () => {
  let page;
  let doc;
  let nav;
  let storage;
  let fetchCalls;
  let globals;

  function buildPage() {
    const html = new FakeEl('html');
    const container = html.append(new FakeEl('section', { 'data-label-printer': '' }));
    const status = container.append(new FakeEl('p', { 'data-printer-status': '' }));
    const unsupported = container.append(new FakeEl('p', { 'data-printer-unsupported': '', hidden: '' }));
    const flip = container.append(new FakeEl('input', { 'data-printer-flip': '', type: 'checkbox' }));
    const single = container.append(new FakeEl('button', {
      'data-print-job': '', 'data-job': JSON.stringify(labelJob(1, markFor(1)))
    }));
    const all = container.append(new FakeEl('button', {
      'data-print-all': '', 'data-jobs': JSON.stringify([labelJob(1), labelJob(2, markFor(2))])
    }));
    const inner = single.append(new FakeEl('span'));
    return { html, container, status, unsupported, flip, single, all, inner };
  }

  // Simulates what a Turbo visit does: the whole <body> is replaced by a freshly rendered one, then turbo:render fires.
  function turboSwap() {
    page = buildPage();
    doc.swap(page.html);
    doc.fire('turbo:render');
    doc.fire('turbo:load');
    return page;
  }

  function installDom(options = {}) {
    page = buildPage();
    doc = new FakeDoc();
    doc.swap(page.html);
    if (options.readyState) { doc.readyState = options.readyState; }
    storage = Object.assign({}, options.storage || {});
    fetchCalls = [];

    class SimBluetooth extends Sim {
      async connect(connectOptions) { this.connectOptions = connectOptions; return super.connect(); }
    }
    const fakeLib = Object.assign({}, lib, { NiimbotBluetoothClient: SimBluetooth });
    nav = options.navigator || {
      picks: [],
      bluetooth: {
        requestDevice: async (opts) => {
          nav.picks.push(opts);
          if (nav.rejectWith) { throw nav.rejectWith; }
          return { id: 'sim-device' };
        }
      }
    };

    const imageData = makeImageData(W, H, patternBlack);
    globals = {
      niimbluelib: fakeLib,
      navigator: nav,
      window: {
        location: { href: 'https://panel.test/library/books/1', origin: 'https://panel.test' },
        localStorage: { getItem: (k) => (k in storage ? storage[k] : null), setItem: (k, v) => { storage[k] = String(v); } }
      },
      document: doc,
      fetch: async (url, init) => {
        if (init && init.method === 'PATCH') {
          fetchCalls.push({ url, init });
          return { ok: true, status: 200, url: url + '#redirected' };
        }
        return { ok: true, status: 200, blob: async () => ({}) };
      },
      createImageBitmap: async () => ({ width: W, height: H, close() {} }),
      OffscreenCanvas: class {
        getContext() { return { fillRect() {}, drawImage() {}, getImageData: () => imageData }; }
      }
    };
    restores = Object.keys(globals).map((name) => setGlobal(name, globals[name]));
    freshModule(); // wires the fake document at load time
    return globals;
  }

  afterEach(() => {
    uninstallGlobals();
    delete require.cache[require.resolve(modulePath)];
  });

  it('prints a single job on click: disables buttons while running, shows Polish status, marks and navigates, re-enables', async () => {
    installDom();
    assert.equal(page.unsupported.hasAttribute('hidden'), true, 'hint stays hidden when supported');
    assert.equal(page.single.disabled, false);

    const event = page.inner.click(); // click on a child of the button bubbles up to the document (delegation)
    assert.equal(event.prevented, true);
    assert.equal(page.single.disabled, true);
    assert.equal(page.all.disabled, true);

    await waitFor(() => page.status.getAttribute('data-state') === 'done', 'done status');
    assert.equal(page.status.textContent, 'Gotowe. Etykieta wydrukowana. Odświeżanie strony…');
    assert.equal(globals.window.location.href, '/library/marks/1#redirected');
    assert.equal(fetchCalls.length, 1);
    assert.equal(fetchCalls[0].init.headers['X-CSRF-Token'], 'tok123');
    assert.deepEqual(nav.picks, [{ acceptAllDevices: true, optionalServices: ['e7810a71-73ae-499d-8c15-faa9aef0c3f2'] }]);
    await waitFor(() => !page.single.disabled && !page.all.disabled, 'buttons re-enabled');
  });

  it('prints jobs without a mark (mark: null) and does not navigate', async () => {
    installDom();
    page.single.setAttribute('data-job', JSON.stringify(labelJob(7, null)));
    page.single.click();
    await waitFor(() => page.status.getAttribute('data-state') === 'done', 'done status');
    assert.equal(page.status.textContent, 'Gotowe. Etykieta wydrukowana.');
    assert.equal(fetchCalls.length, 0);
    assert.equal(globals.window.location.href, 'https://panel.test/library/books/1');
  });

  it('batch button prints all jobs and reuses the connected client for the next click (no 2nd picker)', async () => {
    installDom();
    page.all.click();
    await waitFor(() => page.status.getAttribute('data-state') === 'done', 'first run done');
    assert.equal(page.status.textContent, 'Gotowe. Wydrukowano etykiet: 2. Odświeżanie strony…');
    await waitFor(() => !page.all.disabled, 'buttons re-enabled');

    page.single.click();
    await waitFor(() => page.single.disabled, 'second run started');
    await waitFor(() => !page.single.disabled, 'second run finished');
    assert.equal(nav.picks.length, 1, 'one picker for the whole page session');
  });

  it('re-enables buttons and shows the Polish message after an error (picker cancelled), and works on retry', async () => {
    installDom();
    const cancel = new Error('User cancelled'); cancel.name = 'NotFoundError';
    nav.rejectWith = cancel;

    page.single.click();
    assert.equal(page.single.disabled, true);
    await waitFor(() => page.status.getAttribute('data-state') === 'error', 'error status');
    assert.equal(page.status.textContent, 'Nie wybrano drukarki.');
    await waitFor(() => !page.single.disabled && !page.all.disabled, 'buttons re-enabled after error');
    assert.equal(fetchCalls.length, 0);

    nav.rejectWith = null;
    page.single.click();
    await waitFor(() => page.status.getAttribute('data-state') === 'done', 'retry done');
  });

  it('invalid JSON in data-job yields an error status without throwing or disabling anything', () => {
    installDom();
    page.single.setAttribute('data-job', '{oops');
    assert.doesNotThrow(() => page.single.click());
    assert.equal(page.status.textContent, 'Nieprawidłowe dane etykiety.');
    assert.equal(page.status.getAttribute('data-state'), 'error');
    assert.equal(page.single.disabled, false);
    assert.equal(nav.picks.length, 0);
  });

  it('without Web Bluetooth keeps buttons visible but disabled and un-hides the hint', () => {
    installDom({ navigator: {} });
    assert.equal(page.unsupported.hasAttribute('hidden'), false);
    assert.equal(page.single.disabled, true);
    assert.equal(page.all.disabled, true);
    page.single.click(); // a disabled button must not do anything
    assert.equal(page.status.textContent, '');
  });

  it('persists the flip checkbox in localStorage "libraryLabelPrint.flip"', () => {
    installDom({ storage: { 'libraryLabelPrint.flip': '1' } });
    assert.equal(page.flip.checked, true);
    page.flip.checked = false;
    page.flip.dispatch('change');
    assert.equal(storage['libraryLabelPrint.flip'], '0');
    page.flip.checked = true;
    page.flip.dispatch('change');
    assert.equal(storage['libraryLabelPrint.flip'], '1');
  });

  describe('Turbo: singleton, idempotent wiring, body swaps', () => {
    it('keeps its state on window.__libraryLabelPrint and binds the document listeners exactly once', () => {
      installDom();
      const state = globals.window.__libraryLabelPrint;
      assert.equal(state.initialised, true);
      assert.equal(state.provider, null);
      for (const type of ['click', 'change', 'DOMContentLoaded', 'turbo:load', 'turbo:render', 'turbo:before-cache']) {
        assert.equal(doc.listeners[type].length, 1, `${type} bound once`);
      }

      freshModule(); // script evaluated a second time (e.g. a new asset digest appended by Turbo)
      freshModule();
      assert.equal(globals.window.__libraryLabelPrint, state, 'same singleton object');
      for (const type of ['click', 'change', 'DOMContentLoaded', 'turbo:load', 'turbo:render', 'turbo:before-cache']) {
        assert.equal(doc.listeners[type].length, 1, `${type} still bound once after re-evaluation`);
      }
      api.initDom(); // manual calls are idempotent too
      assert.equal(doc.listeners.click.length, 1);
    });

    it('re-evaluating the module keeps the SAME connected provider: no second picker, one click = one print', async () => {
      installDom();
      page.single.click();
      await waitFor(() => page.status.getAttribute('data-state') === 'done', 'first print');
      await waitFor(() => !page.single.disabled, 'buttons re-enabled');
      globals.window.location.href = 'https://panel.test/library/books/1'; // the fake location was moved by the mark redirect
      const provider = globals.window.__libraryLabelPrint.provider;
      assert.ok(provider, 'provider stored on the window singleton');
      assert.equal(fetchCalls.length, 1);

      freshModule();
      assert.equal(globals.window.__libraryLabelPrint.provider, provider, 'same provider after re-evaluation');

      page.single.click(); // exactly one print, through the SAME connected client
      assert.equal(page.single.disabled, true);
      await waitFor(() => !page.single.disabled, 'second print finished');
      assert.equal(page.status.getAttribute('data-state'), 'done');
      assert.equal(fetchCalls.length, 2, 'one click, exactly one print (not two)');
      assert.equal(nav.picks.length, 1, 'the picker was shown only once');
    });

    it('buttons that arrive with a Turbo body swap work, and still reuse the connected client (no picker)', async () => {
      installDom();
      page.all.click();
      await waitFor(() => page.status.getAttribute('data-state') === 'done', 'first print');
      await waitFor(() => !page.all.disabled, 'buttons re-enabled');
      globals.window.location.href = 'https://panel.test/library/books/1';
      const provider = globals.window.__libraryLabelPrint.provider;
      const old = page;

      turboSwap();
      assert.notEqual(page, old);
      assert.equal(page.status.textContent, '', 'new page starts without status text');
      page.single.setAttribute('data-job', JSON.stringify(labelJob(9, null)));
      const event = page.inner.click();
      assert.equal(event.prevented, true);
      await waitFor(() => page.status.getAttribute('data-state') === 'done', 'print on the swapped-in page');
      assert.equal(page.status.textContent, 'Gotowe. Etykieta wydrukowana.');
      assert.equal(nav.picks.length, 1, 'the printer stayed connected across the swap');
      assert.equal(globals.window.__libraryLabelPrint.provider, provider);
      assert.equal(old.status.getAttribute('data-state'), 'done', 'the old page was not touched by the second print');
      assert.equal(old.status.textContent, 'Gotowe. Wydrukowano etykiet: 2. Odświeżanie strony…');
      assert.equal(doc.listeners.click.length, 1);
    });

    it('a body swap in the middle of a print is harmless: status goes to the captured container, new buttons stay disabled until done', async () => {
      installDom();
      const old = page;
      old.single.setAttribute('data-job', JSON.stringify(labelJob(3, null)));
      old.single.click();
      assert.equal(globals.window.__libraryLabelPrint.busy, true);

      turboSwap(); // the user navigated while the label is being printed
      assert.equal(page.single.disabled, true, 'a print is running: the new page must not start a second one');
      assert.doesNotThrow(() => page.single.click());
      assert.equal(nav.picks.length <= 1, true);

      await waitFor(() => old.status.getAttribute('data-state') === 'done', 'print finished on the detached container');
      assert.equal(old.status.textContent, 'Gotowe. Etykieta wydrukowana.');
      await waitFor(() => !page.single.disabled && !page.all.disabled, 'buttons of the CURRENT page re-enabled');
      assert.equal(page.status.textContent, '');
      assert.equal(globals.window.__libraryLabelPrint.busy, false);
    });

    it('a status write to a container that throws (detached node) never aborts the print', async () => {
      installDom();
      page.single.setAttribute('data-job', JSON.stringify(labelJob(4, null)));
      page.status.setAttribute = () => { throw new Error('detached'); };
      page.single.click();
      await waitFor(() => !page.single.disabled, 'run finished');
      assert.equal(globals.window.__libraryLabelPrint.busy, false);
      assert.equal(nav.picks.length, 1);
    });

    it('turbo:before-cache leaves a clean snapshot: no status text, no busy/disabled state', () => {
      installDom();
      page.status.textContent = 'Drukowanie etykiety…';
      page.status.setAttribute('data-state', 'printing');
      page.container.setAttribute('aria-busy', 'true');
      page.single.disabled = true; page.single.setAttribute('aria-busy', 'true');
      page.all.disabled = true; page.all.setAttribute('disabled', '');

      doc.fire('turbo:before-cache');

      assert.equal(page.status.textContent, '');
      assert.equal(page.status.hasAttribute('data-state'), false);
      assert.equal(page.container.hasAttribute('aria-busy'), false);
      for (const button of [page.single, page.all]) {
        assert.equal(button.disabled, false);
        assert.equal(button.hasAttribute('aria-busy'), false);
        assert.equal(button.hasAttribute('disabled'), false);
      }
    });

    it('the flip checkbox is restored from localStorage after a swap, and changes on the new page are persisted', () => {
      installDom({ storage: { 'libraryLabelPrint.flip': '1' } });
      assert.equal(page.flip.checked, true);

      turboSwap();
      assert.equal(page.flip.checked, true, 'restored on the new body');

      page.flip.checked = false;
      page.flip.dispatch('change'); // handled by the single delegated listener
      assert.equal(storage['libraryLabelPrint.flip'], '0');
      turboSwap();
      assert.equal(page.flip.checked, false);
    });

    it('without Web Bluetooth, a swapped-in page gets the hint un-hidden and disabled buttons', () => {
      installDom({ navigator: {} });
      turboSwap();
      assert.equal(page.unsupported.hasAttribute('hidden'), false);
      assert.equal(page.single.disabled, true);
      assert.equal(page.all.disabled, true);
    });

    it('syncs on DOMContentLoaded when the script ran while the document was still loading', () => {
      installDom({ readyState: 'loading', navigator: {} });
      doc.fire('DOMContentLoaded');
      assert.equal(page.unsupported.hasAttribute('hidden'), false);
      assert.equal(page.single.disabled, true);
    });

    it('only reacts to print buttons inside [data-label-printer]', () => {
      installDom();
      const stray = page.html.append(new FakeEl('button', { 'data-print-job': '', 'data-job': JSON.stringify(labelJob(1, null)) }));
      const event = stray.click();
      assert.equal(event.prevented, false);
      assert.equal(nav.picks.length, 0);
    });
  });
});

// ---------------------------------------------------------------------------------------------
// library_turbo.js: Turbo must never swap a legacy page into the library shell

describe('library_turbo.js guards', () => {
  const turboPath = path.join(root, 'app/assets/library_javascripts/library_turbo.js');

  function loadTurboGuards(currentVisit) {
    const listeners = {};
    const assigned = [];
    const window = {
      location: { origin: 'https://panel.test', href: 'https://panel.test/admin/inventories/1', assign: (url) => assigned.push(url) },
      Turbo: { session: { location: new URL('https://panel.test/admin/inventories/1/lookup'), navigator: { currentVisit } } }
    };
    const document = { addEventListener: (type, fn) => { listeners[type] = fn; } };
    vm.runInNewContext(fs.readFileSync(turboPath, 'utf8'), { window, document, URL });
    const fire = (type, detail, target = {}) => {
      const event = { detail, target, prevented: false, preventDefault() { this.prevented = true; } };
      listeners[type](event);
      return event;
    };
    return { window, assigned, fire, listeners };
  }

  const responseDetail = (url, status = 200) => ({ fetchResponse: { response: { url, status } } });
  const bodyDetail = (attrs) => ({ newBody: { hasAttribute: (name) => name in attrs } });

  it('lets library pages through', () => {
    const { fire, assigned } = loadTurboGuards();
    for (const url of ['https://panel.test/admin/inventories', 'https://panel.test/admin/inventories/12/lookup?number=3',
      'https://panel.test/admin/inventories/12/items/5/scans']) {
      assert.equal(fire('turbo:before-fetch-response', responseDetail(url)).prevented, false, url);
    }
    assert.deepEqual(assigned, []);
  });

  it('turns a response that ends outside /admin/inventories (final url after redirects) into a full navigation', () => {
    const { fire, assigned } = loadTurboGuards();
    for (const url of ['https://panel.test/biblioteka', 'https://panel.test/users/sign_in', 'https://panel.test/admin/inventories-old',
      'https://panel.test/admin/tags', 'https://elsewhere.test/admin/inventories']) {
      const event = fire('turbo:before-fetch-response', responseDetail(url));
      assert.equal(event.prevented, true, url);
    }
    assert.equal(assigned.length, 5);
    assert.equal(assigned[0], 'https://panel.test/biblioteka');
  });

  it('handles 401/403 on a library url with a full navigation, but never re-GETs a failed form POST', () => {
    const { fire, assigned } = loadTurboGuards();
    const url = 'https://panel.test/admin/inventories/1';
    assert.equal(fire('turbo:before-fetch-response', responseDetail(url, 401)).prevented, true);
    assert.equal(fire('turbo:before-fetch-response', responseDetail(url, 403)).prevented, true);
    assert.equal(assigned.length, 2);
    assert.equal(fire('turbo:before-fetch-response', responseDetail(url, 403), { tagName: 'FORM' }).prevented, false);
    assert.equal(fire('turbo:before-fetch-response', responseDetail(url, 422)).prevented, false);
    assert.equal(assigned.length, 2);
  });

  it('ignores responses without a url', () => {
    const { fire, assigned } = loadTurboGuards();
    assert.equal(fire('turbo:before-fetch-response', { fetchResponse: { response: {} } }).prevented, false);
    assert.equal(fire('turbo:before-fetch-response', {}).prevented, false);
    assert.deepEqual(assigned, []);
  });

  it('before-render: a body without data-library-shell is cancelled and loaded with a full navigation to the visit url', () => {
    const visit = { location: new URL('https://panel.test/admin/inventories/1/report'), redirectedToLocation: undefined };
    const { fire, assigned } = loadTurboGuards(visit);
    assert.equal(fire('turbo:before-render', bodyDetail({ 'data-library-shell': '' })).prevented, false);
    assert.deepEqual(assigned, []);

    assert.equal(fire('turbo:before-render', bodyDetail({ class: 'legacy' })).prevented, true);
    assert.deepEqual(assigned, ['https://panel.test/admin/inventories/1/report']);
  });

  it('before-render: prefers the redirected location, then the session location, then window.location', () => {
    const redirected = loadTurboGuards({ location: new URL('https://panel.test/admin/inventories/1'), redirectedToLocation: new URL('https://panel.test/admin/inventories/2') });
    redirected.fire('turbo:before-render', bodyDetail({}));
    assert.deepEqual(redirected.assigned, ['https://panel.test/admin/inventories/2']);

    const noVisit = loadTurboGuards(undefined);
    noVisit.fire('turbo:before-render', bodyDetail({}));
    assert.deepEqual(noVisit.assigned, ['https://panel.test/admin/inventories/1/lookup']);

    const bare = loadTurboGuards(undefined);
    bare.window.Turbo = undefined;
    bare.fire('turbo:before-render', {});
    assert.deepEqual(bare.assigned, ['https://panel.test/admin/inventories/1']);
  });

  it('is only evaluated once per window', () => {
    const listeners = [];
    const window = { location: { origin: 'https://panel.test', href: 'https://panel.test/', assign() {} } };
    const document = { addEventListener: (type) => listeners.push(type) };
    const source = fs.readFileSync(turboPath, 'utf8');
    vm.runInNewContext(source, { window, document, URL });
    const first = listeners.length;
    vm.runInNewContext(source, { window, document, URL });
    assert.equal(listeners.length, first);
  });
});

describe('syntax guard for the Uglifier harmony build', () => {
  const files = ['library_label_print.js', 'library_inventory_scans.js', 'library_turbo.js'];

  for (const file of files) {
    const source = fs.readFileSync(path.join(root, 'app/assets/library_javascripts', file), 'utf8');

    it(`${file}: no optional chaining, nullish coalescing or optional catch binding`, () => {
      assert.ok(!/\?\./.test(source), 'optional chaining `?.`');
      assert.ok(!/\?\?/.test(source), 'nullish coalescing `??`');
      assert.ok(!/catch\s*\{/.test(source), 'bare `catch {`');
    });

    it(`${file}: no other post-ES2017 syntax we rely on avoiding`, () => {
      assert.ok(!/\.\.\.\s*[A-Za-z_]/.test(source.replace(/'\.\.\.'/g, '')), 'object/array spread');
      assert.ok(!/\.finally\(/.test(source), 'Promise#finally');
      assert.ok(!/\bawait\b/.test(source.split('\n').filter((l) => /^\s*await /.test(l) && !/^\s{4,}/.test(l)).join('\n')), 'top-level await');
      assert.ok(!/^\s{2}(static\s+)?[#\w]+\s*=[^=]/m.test(source.replace(/\bvar\b.*$/gm, '')), 'class fields');
      assert.ok(!/\*\*=?|\bBigInt\b|\d_\d/.test(source.replace(/\/\/.*$/gm, '')), 'exponent / BigInt / numeric separators');
    });

    it(`${file}: parses as ES2017 when acorn is installed (skipped otherwise)`, (t) => {
      let acorn;
      try { acorn = require('acorn'); } catch (e) { t.skip('acorn not installed'); return; }
      assert.doesNotThrow(() => acorn.parse(source, { ecmaVersion: 2017 }));
    });
  }

  const source = fs.readFileSync(modulePath, 'utf8');

  it('library_label_print.js exports for Node and falls back to window.LibraryLabelPrint', () => {
    assert.match(source, /if \(typeof module !== 'undefined' && module\.exports\) \{\s*module\.exports = api;\s*\} else if \(typeof window !== 'undefined'\) \{\s*window\.LibraryLabelPrint = api;/);
    const sandboxWindow = {};
    vm.runInNewContext(source, { window: sandboxWindow, console });
    assert.equal(typeof sandboxWindow.LibraryLabelPrint.printJobs, 'function');
    assert.equal(typeof sandboxWindow.LibraryLabelPrint.isSupported, 'function');
  });

  it('library_label_print.js only touches the DOM behind a typeof document guard', () => {
    assert.match(source, /if \(typeof document !== 'undefined'\)/);
  });
});
