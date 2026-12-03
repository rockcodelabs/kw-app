// Direct Web Bluetooth printing of 12x40 mm library labels on a NIIMBOT D110_M (203 dpi, 96 px print head).
//
// Needs the vendored library (public/vendor/niimbluelib-0.49.1.min.js, global `niimbluelib`) to be loaded first.
// Plain conservative ES2017 on purpose (Uglifier harmony): no optional chaining, no nullish coalescing, no object spread,
// no class fields, no Promise#finally, no optional catch binding.
//
// The core (printJobs, encodeLabel, ...) has no DOM dependencies and is unit-tested in Node
// (spec/javascript/library_label_print.test.mjs). DOM wiring is at the bottom.
(function () {
  'use strict';

  var MAX_JOBS = 50;
  var PRINTHEAD_PX = 96;
  var SERVICE_UUID = 'e7810a71-73ae-499d-8c15-faa9aef0c3f2';
  var FLIP_STORAGE_KEY = 'libraryLabelPrint.flip';
  var FALLBACK_TASK_NAME = 'D110M_V4';
  var DEFAULT_DENSITY = 3;

  // ---------------------------------------------------------------------------------------------
  // Errors

  function codedError(code, message) {
    var error = new Error(message);
    error.kwCode = code;
    return error;
  }

  function shortMessage(error) {
    var message = error && error.message ? String(error.message) : (error ? String(error) : '');
    message = message.split('\n')[0].replace(/\s+/g, ' ').replace(/[.\s]+$/, '');
    if (message.length > 120) { message = message.slice(0, 117) + '...'; }
    return message || 'nieznany błąd';
  }

  // Turns anything thrown into { code, message } with a Polish, stack-trace-free message.
  function mapError(error) {
    if (error && error.kwCode) { return { code: error.kwCode, message: error.message }; }

    var name = error && error.name;
    var rawMessage = error && error.message ? String(error.message) : '';

    // NotFoundError is also what GATT throws for "No Services matching UUID found"; that is not a cancelled picker.
    var gattNotFound = name === 'NotFoundError' && /service|characteristic/i.test(rawMessage);

    if ((name === 'NotFoundError' || name === 'AbortError') && !gattNotFound) {
      return { code: 'no_device', message: 'Nie wybrano drukarki.' };
    }
    if (name === 'SecurityError' || name === 'NotAllowedError') {
      return { code: 'not_allowed', message: 'Przeglądarka nie zezwoliła na Bluetooth.' };
    }
    return {
      code: 'print_failed',
      message: 'Nie udało się wydrukować: ' + shortMessage(error) +
        '. Sprawdź, czy drukarka jest włączona i zamknij aplikację NIIMBOT.'
    };
  }

  var UNSUPPORTED_MESSAGE = 'Ta przeglądarka nie obsługuje Bluetooth. Na iPhonie otwórz stronę w przeglądarce Bluefy.';

  // ---------------------------------------------------------------------------------------------
  // Feature detection

  function isSupported(nav) {
    var n = nav || (typeof navigator !== 'undefined' ? navigator : undefined);
    return !!(n && n.bluetooth && typeof n.bluetooth.requestDevice === 'function');
  }

  function defaultLib() {
    return typeof niimbluelib !== 'undefined' ? niimbluelib : undefined; // eslint-disable-line no-undef
  }

  // ---------------------------------------------------------------------------------------------
  // Image -> encoded print data

  // ImageSource for niimbluelib's ImageEncoder built from an ImageData-like { data, width, height } (RGBA).
  // The 'left' index math is copied from the library's CanvasImageSource: the image is rotated 90 degrees clockwise
  // so that cols = source height (the 96 px print head) and rows = source width.
  // flip = true additionally rotates the source image by 180 degrees (reverses the linear pixel index).
  // Transparent pixels count as white.
  function makeImageSource(imageData, flip) {
    var width = imageData.width;
    var height = imageData.height;
    var data = imageData.data;
    var total = width * height;

    return {
      width: width,
      height: height,
      getPixelColor: function (x, y, printDirection) {
        var idx = y * width + x;
        if (printDirection === 'left') {
          idx = (height - 1 - x) * width + y;
        }
        if (flip) { idx = total - 1 - idx; }
        idx *= 4;

        var red = data[idx];
        var green = data[idx + 1];
        var blue = data[idx + 2];
        var alpha = data[idx + 3];
        if (alpha !== undefined && alpha !== 255) {
          var a = alpha / 255;
          red = Math.round(red * a + 255 * (1 - a));
          green = Math.round(green * a + 255 * (1 - a));
          blue = Math.round(blue * a + 255 * (1 - a));
        }
        return blue | (green << 8) | (red << 16);
      }
    };
  }

  function encodeLabel(imageData, options) {
    var opts = options || {};
    var lib = opts.lib || defaultLib();
    if (!lib || !lib.ImageEncoder) { throw codedError('no_library', 'Nie załadowano biblioteki drukarki.'); }
    if (!imageData || !imageData.width || !imageData.height || !imageData.data ||
        imageData.data.length < imageData.width * imageData.height * 4) {
      throw codedError('bad_image', 'Nieprawidłowy obraz etykiety.');
    }
    if (imageData.height > PRINTHEAD_PX) {
      throw codedError('bad_image', 'Obraz etykiety jest za wysoki dla głowicy drukarki (max ' + PRINTHEAD_PX + ' px).');
    }
    return lib.ImageEncoder.encode(
      makeImageSource(imageData, !!opts.flip),
      opts.pageColor !== undefined ? opts.pageColor : lib.PageColorType.SingleColor,
      'left'
    );
  }

  // ---------------------------------------------------------------------------------------------
  // Jobs

  function currentOrigin() {
    if (typeof window === 'undefined' || !window.location) { return null; }
    return window.location;
  }

  // The CSRF token is sent with the mark request, so it must never go to another origin.
  function isSameOrigin(url) {
    var location = currentOrigin();
    if (!location) { return true; }
    try {
      return new URL(url, location.href).origin === location.origin;
    } catch (e) {
      return false;
    }
  }

  function validateJobs(jobs) {
    if (!Array.isArray(jobs) || jobs.length === 0) {
      throw codedError('no_jobs', 'Brak etykiet do wydrukowania.');
    }
    if (jobs.length > MAX_JOBS) {
      throw codedError('too_many_jobs', 'Za dużo etykiet naraz (maksymalnie ' + MAX_JOBS + ').');
    }
    return jobs.map(function (job) {
      if (!job || typeof job !== 'object' || typeof job.png !== 'string' || job.png === '') {
        throw codedError('bad_job', 'Nieprawidłowe dane etykiety.');
      }
      var mark = job.mark || null;
      if (mark && (typeof mark !== 'object' || typeof mark.url !== 'string' || mark.url === '' || !isSameOrigin(mark.url))) {
        throw codedError('bad_job', 'Nieprawidłowe dane etykiety.');
      }
      return { png: job.png, title: typeof job.title === 'string' ? job.title : '', mark: mark };
    });
  }

  function readCsrfToken() {
    if (typeof document === 'undefined') { return null; }
    var meta = document.querySelector('meta[name="csrf-token"]');
    return meta ? meta.getAttribute('content') : null;
  }

  // NOTE for the server side: fetch() keeps the PATCH method when following a 301/302 redirect (only 303 turns it into a GET),
  // so the marking endpoint has to redirect with `status: :see_other`.
  async function sendMark(mark, fetchFn, csrfToken) {
    var body = new URLSearchParams();
    var params = mark.params || {};
    Object.keys(params).forEach(function (key) {
      if (params[key] !== null && params[key] !== undefined) { body.append(key, String(params[key])); }
    });

    var headers = { 'Accept': 'text/html' };
    if (csrfToken) { headers['X-CSRF-Token'] = csrfToken; }

    var response = await fetchFn(mark.url, {
      method: 'PATCH',
      headers: headers,
      body: body,
      credentials: 'same-origin',
      redirect: 'follow'
    });
    if (!response || !response.ok) {
      throw new Error('HTTP ' + (response ? response.status : '?'));
    }
    return response.url || null;
  }

  function markFailureError(failures) {
    var list = failures.map(function (f) {
      return (f.title ? f.title + ' ' : '') + '(' + f.reason + ')';
    }).join(', ');
    return {
      code: 'mark_failed',
      message: (failures.length > 1 ? 'Etykiety zostały wydrukowane' : 'Etykieta została wydrukowana') +
        ', ale nie udało się zapisać oznaczenia wydruku: ' + list + '.'
    };
  }

  // Prints all jobs as ONE print task (totalPages = jobs.length). Never throws: failures are reported through
  // onStatus('error', { code, message }) and the returned { ok: false, error }.
  //
  // opts: jobs, getClient (async -> connected client), loadImage (url -> Promise<ImageData-like>), onStatus(code, detail),
  //       flip, lib (default global niimbluelib); optional: fetch, csrfToken, navigate(url), density, labelType.
  async function printJobs(opts) {
    var o = opts || {};
    var lib = o.lib || defaultLib();
    var onStatus = typeof o.onStatus === 'function' ? o.onStatus : function () {};
    var emit = function (code, detail) {
      try { onStatus(code, detail || {}); } catch (e) { /* a broken UI callback must not abort a running print */ }
    };

    var task = null;
    var failure = null;
    var printed = 0;
    var marked = 0;
    var lastMarkUrl = null;
    var markFailures = [];

    try {
      var jobs = validateJobs(o.jobs);
      if (!lib || !lib.ImageEncoder || !lib.PageColorType) { throw codedError('no_library', 'Nie załadowano biblioteki drukarki.'); }
      if (typeof o.getClient !== 'function' || typeof o.loadImage !== 'function') {
        throw codedError('bad_setup', 'Nieprawidłowa konfiguracja druku.');
      }
      var fetchFn = o.fetch || function (url, init) { return fetch(url, init); };

      emit('connecting');
      var client = await o.getClient();
      if (!client) { throw codedError('no_device', 'Nie wybrano drukarki.'); }
      emit('connected');

      // Decode and encode everything before talking to the printer, so a broken image cannot leave it mid-print.
      emit('preparing');
      var encoded = [];
      for (var i = 0; i < jobs.length; i++) {
        var imageData = await o.loadImage(jobs[i].png);
        encoded.push(encodeLabel(imageData, { flip: !!o.flip, lib: lib }));
      }

      var taskName = (typeof client.getPrintTaskType === 'function' && client.getPrintTaskType()) || FALLBACK_TASK_NAME;
      task = client.protocol.newPrintTask(taskName, {
        totalPages: jobs.length,
        statusPollIntervalMs: 100,
        statusTimeoutMs: 8000,
        pageColor: lib.PageColorType.SingleColor,
        density: o.density || DEFAULT_DENSITY,
        labelType: o.labelType !== undefined ? o.labelType : lib.LabelType.WithGaps
      });

      await task.printInit();
      for (var p = 0; p < jobs.length; p++) {
        emit('printing', { page: p + 1, total: jobs.length });
        await task.printPage(encoded[p], 1);
        await task.waitForPageFinished();
        printed++;

        if (jobs[p].mark) {
          emit('marking', { page: p + 1, total: jobs.length, title: jobs[p].title });
          try {
            var url = await sendMark(jobs[p].mark, fetchFn, o.csrfToken !== undefined ? o.csrfToken : readCsrfToken());
            marked++;
            if (url) { lastMarkUrl = url; }
          } catch (markError) {
            // The label is already printed: keep printing the rest and report the failure at the end.
            markFailures.push({ title: jobs[p].title, reason: shortMessage(markError) });
          }
        }
      }
      await task.waitForFinished();
    } catch (error) {
      failure = mapError(error);
    } finally {
      if (task) {
        try {
          await task.printEnd();
        } catch (endError) {
          if (typeof console !== 'undefined') { console.warn('printEnd failed', endError); }
        }
      }
    }

    if (!failure && markFailures.length > 0) { failure = markFailureError(markFailures); }
    if (failure) {
      emit('error', failure);
      return { ok: false, error: failure, printed: printed, marked: marked };
    }

    emit('done', { printed: printed, marked: marked, redirectUrl: lastMarkUrl });
    if (lastMarkUrl) {
      try {
        if (typeof o.navigate === 'function') { o.navigate(lastMarkUrl); } else { window.location.href = lastMarkUrl; }
      } catch (navigateError) { /* nothing else to do; the status already says done */ }
    }
    return { ok: true, printed: printed, marked: marked, redirectUrl: lastMarkUrl };
  }

  // ---------------------------------------------------------------------------------------------
  // Bluetooth session: one connected client per browser window (see getState), reused while connected

  function createClientProvider(options) {
    var opts = options || {};
    var client = null;

    async function getClient() {
      if (client && client.isConnected()) { return client; }
      client = null;

      var lib = opts.lib || defaultLib();
      var nav = opts.navigator || (typeof navigator !== 'undefined' ? navigator : undefined);
      if (!isSupported(nav)) { throw codedError('unsupported', UNSUPPORTED_MESSAGE); }
      if (!lib || !lib.NiimbotBluetoothClient) { throw codedError('no_library', 'Nie załadowano biblioteki drukarki.'); }

      // The library's default name filters did not list the user's printer, so show every device.
      var device = await nav.bluetooth.requestDevice({ acceptAllDevices: true, optionalServices: [SERVICE_UUID] });

      var fresh = new lib.NiimbotBluetoothClient();
      fresh.on('disconnect', function () {
        if (client === fresh) { client = null; }
      });
      try {
        await fresh.connect({ authorizedDevice: device });
      } catch (error) {
        try { await fresh.disconnect(); } catch (ignored) { /* best effort */ }
        throw error;
      }
      client = fresh;
      return client;
    }

    return {
      getClient: getClient,
      reset: function () { client = null; }
    };
  }

  // ---------------------------------------------------------------------------------------------
  // Browser image loading

  function decodeBlob(blob) {
    if (typeof createImageBitmap === 'function') {
      return createImageBitmap(blob).then(function (bitmap) {
        return { source: bitmap, width: bitmap.width, height: bitmap.height, release: function () { if (bitmap.close) { bitmap.close(); } } };
      });
    }
    return new Promise(function (resolve, reject) {
      var objectUrl = URL.createObjectURL(blob);
      var image = new Image();
      image.onload = function () {
        resolve({ source: image, width: image.naturalWidth, height: image.naturalHeight, release: function () { URL.revokeObjectURL(objectUrl); } });
      };
      image.onerror = function () {
        URL.revokeObjectURL(objectUrl);
        reject(new Error('Nie udało się zdekodować obrazu etykiety'));
      };
      image.src = objectUrl;
    });
  }

  function makeCanvas(width, height) {
    if (typeof OffscreenCanvas === 'function') { return new OffscreenCanvas(width, height); }
    var canvas = document.createElement('canvas');
    canvas.width = width;
    canvas.height = height;
    return canvas;
  }

  // Fetches a same-origin PNG and returns RGBA ImageData flattened onto white.
  async function loadImageFromUrl(url) {
    var response = await fetch(url, { credentials: 'same-origin' });
    if (!response.ok) { throw new Error('Nie udało się pobrać obrazu etykiety (HTTP ' + response.status + ')'); }
    var decoded = await decodeBlob(await response.blob());
    try {
      var canvas = makeCanvas(decoded.width, decoded.height);
      var context = canvas.getContext('2d');
      context.fillStyle = '#ffffff';
      context.fillRect(0, 0, decoded.width, decoded.height);
      context.drawImage(decoded.source, 0, 0);
      return context.getImageData(0, 0, decoded.width, decoded.height);
    } finally {
      decoded.release();
    }
  }

  // ---------------------------------------------------------------------------------------------
  // Status texts (Polish)

  function statusText(code, detail) {
    var d = detail || {};
    switch (code) {
      case 'connecting': return 'Łączenie z drukarką…';
      case 'connected': return 'Połączono z drukarką.';
      case 'preparing': return 'Przygotowanie etykiet…';
      case 'printing':
        return d.total > 1 ? 'Drukowanie etykiety ' + d.page + ' z ' + d.total + '…' : 'Drukowanie etykiety…';
      case 'marking': return 'Zapisywanie oznaczenia wydruku…';
      case 'done':
        return (d.printed > 1 ? 'Gotowe. Wydrukowano etykiet: ' + d.printed + '.' : 'Gotowe. Etykieta wydrukowana.') +
          (d.redirectUrl ? ' Odświeżanie strony…' : '');
      case 'error': return d.message || 'Nie udało się wydrukować.';
      default: return '';
    }
  }

  // ---------------------------------------------------------------------------------------------
  // DOM wiring. Contract: [data-label-printer] contains [data-printer-status], [data-printer-unsupported],
  // input[data-printer-flip], button[data-print-job][data-job='{json}'], button[data-print-all][data-jobs='[json]'].

  var BUTTON_SELECTOR = 'button[data-print-job], button[data-print-all]';

  function readFlip() {
    try { return window.localStorage.getItem(FLIP_STORAGE_KEY) === '1'; } catch (e) { return false; }
  }

  function writeFlip(value) {
    try { window.localStorage.setItem(FLIP_STORAGE_KEY, value ? '1' : '0'); } catch (e) { /* storage may be blocked (private mode) */ }
  }

  function parseButtonJobs(button) {
    try {
      if (button.hasAttribute('data-print-all')) {
        var list = JSON.parse(button.getAttribute('data-jobs'));
        return Array.isArray(list) ? { jobs: list } : { error: true };
      }
      var job = JSON.parse(button.getAttribute('data-job'));
      return job && typeof job === 'object' && !Array.isArray(job) ? { jobs: [job] } : { error: true };
    } catch (e) {
      return { error: true };
    }
  }

  // One singleton per window (NOT per script evaluation): a Turbo body swap or a re-evaluated script (new asset digest after a
  // deploy) keeps the very same connected Bluetooth client, so the printer is picked once per browser session.
  function getState() {
    if (typeof window === 'undefined') { return { provider: null, initialised: false, busy: false }; }
    window.__libraryLabelPrint = window.__libraryLabelPrint || { provider: null, initialised: false, busy: false };
    return window.__libraryLabelPrint;
  }

  function allContainers() {
    return Array.prototype.slice.call(document.querySelectorAll('[data-label-printer]'));
  }

  function containerButtons(container) {
    return Array.prototype.slice.call(container.querySelectorAll(BUTTON_SELECTOR));
  }

  function setButtonsDisabled(disabled) {
    allContainers().forEach(function (container) {
      containerButtons(container).forEach(function (button) {
        button.disabled = disabled || !isSupported();
      });
    });
  }

  // The container may already be detached from the document (Turbo swapped the body mid-print): never throw from here.
  function setStatus(container, code, detail) {
    try {
      var el = container.querySelector('[data-printer-status]');
      if (!el) { return; }
      el.textContent = statusText(code, detail);
      el.setAttribute('data-state', code);
    } catch (e) { /* nothing to update any more */ }
  }

  // Brings every printer container of the CURRENT document in line with the browser and the stored settings.
  // Idempotent: runs on DOMContentLoaded, turbo:load and turbo:render.
  function syncAll() {
    var state = getState();
    var supported = isSupported();
    allContainers().forEach(function (container) {
      var flipEl = container.querySelector('input[data-printer-flip]');
      if (flipEl) { flipEl.checked = readFlip(); }

      if (!supported) {
        var unsupportedEl = container.querySelector('[data-printer-unsupported]');
        if (unsupportedEl) { unsupportedEl.removeAttribute('hidden'); }
      }
      if (!supported || state.busy) {
        containerButtons(container).forEach(function (button) { button.disabled = true; });
      }
    });
  }

  // Leaves a clean snapshot in the Turbo page cache (no stale status text, no busy/disabled state).
  function cleanForCache() {
    allContainers().forEach(function (container) {
      var statusEl = container.querySelector('[data-printer-status]');
      if (statusEl) {
        statusEl.textContent = '';
        statusEl.removeAttribute('data-state');
      }
      container.removeAttribute('aria-busy');
      containerButtons(container).forEach(function (button) {
        button.disabled = false;
        button.removeAttribute('aria-busy');
        button.removeAttribute('disabled');
      });
    });
  }

  async function run(container, button) {
    var state = getState();
    var parsed = parseButtonJobs(button);
    if (parsed.error) {
      setStatus(container, 'error', { message: 'Nieprawidłowe dane etykiety.' });
      return;
    }
    if (!isSupported()) {
      setStatus(container, 'error', { message: UNSUPPORTED_MESSAGE });
      return;
    }
    if (state.busy) { return; }

    state.busy = true;
    setButtonsDisabled(true);
    try {
      if (!state.provider) { state.provider = createClientProvider(); }
      var flipEl = container.querySelector('input[data-printer-flip]');
      await printJobs({
        jobs: parsed.jobs,
        getClient: state.provider.getClient,
        loadImage: loadImageFromUrl,
        flip: flipEl ? flipEl.checked : readFlip(),
        onStatus: function (code, detail) { setStatus(container, code, detail); }
      });
    } catch (error) {
      setStatus(container, 'error', mapError(error));
    } finally {
      state.busy = false;
      setButtonsDisabled(false);
    }
  }

  function onClick(event) {
    var target = event.target;
    var button = target && target.closest ? target.closest(BUTTON_SELECTOR) : null;
    if (!button || button.disabled) { return; }
    var container = button.closest('[data-label-printer]');
    if (!container) { return; }
    event.preventDefault();
    run(container, button);
  }

  function onChange(event) {
    var target = event.target;
    if (target && target.matches && target.matches('input[data-printer-flip]')) { writeFlip(target.checked); }
  }

  // Attaches the document-level listeners exactly once per window and syncs the current document.
  // Safe to call any number of times (script re-evaluation, Turbo visits, manual calls).
  function initDom() {
    var state = getState();
    if (!state.initialised) {
      state.initialised = true;
      document.addEventListener('click', onClick);
      document.addEventListener('change', onChange);
      document.addEventListener('DOMContentLoaded', syncAll);
      document.addEventListener('turbo:load', syncAll);
      document.addEventListener('turbo:render', syncAll);
      document.addEventListener('turbo:before-cache', cleanForCache);
    }
    syncAll();
  }


  // ---------------------------------------------------------------------------------------------

  var api = {
    MAX_JOBS: MAX_JOBS,
    SERVICE_UUID: SERVICE_UUID,
    FLIP_STORAGE_KEY: FLIP_STORAGE_KEY,
    UNSUPPORTED_MESSAGE: UNSUPPORTED_MESSAGE,
    isSupported: isSupported,
    makeImageSource: makeImageSource,
    encodeLabel: encodeLabel,
    printJobs: printJobs,
    createClientProvider: createClientProvider,
    loadImageFromUrl: loadImageFromUrl,
    mapError: mapError,
    statusText: statusText,
    parseButtonJobs: parseButtonJobs,
    initDom: initDom
  };

  if (typeof document !== 'undefined') {
    // `defer` scripts run before DOMContentLoaded (readyState "interactive"), so wiring now is fine; the
    // DOMContentLoaded listener added by initDom covers the remaining case and is idempotent.
    initDom();
  }

  if (typeof module !== 'undefined' && module.exports) {
    module.exports = api;
  } else if (typeof window !== 'undefined') {
    window.LibraryLabelPrint = api;
  }
})();
