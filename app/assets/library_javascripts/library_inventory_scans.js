// Inventory photo screens (book screen photo tiles, scans manager): filename hint, suggestion form guard, autosubmit on
// pick/take, and JPEG downscaling before upload.
//
// Turbo-safe: everything is delegated from `document` (and `window`), so it works for forms that arrive with a Turbo body
// swap and nothing is ever bound twice. Evaluated once per window (the marker below also covers re-evaluation).
// Plain conservative ES2017 on purpose (Uglifier harmony): no optional chaining, no nullish coalescing, no class fields.
(() => {
  if (window.__libraryInventoryScans) return;
  window.__libraryInventoryScans = true;

  const maxSide = 2000;
  const canDownscale = !!(window.createImageBitmap && window.DataTransfer && window.File &&
    HTMLCanvasElement.prototype.toBlob && HTMLFormElement.prototype.requestSubmit);

  // Per-form upload state: `resizing` blocks a second submit while the image is processed, `submitting` lets our own
  // requestSubmit() through the handler below.
  const uploadState = new WeakMap();

  function stateFor(form) {
    let state = uploadState.get(form);
    if (!state) {
      state = { resizing: false, submitting: false };
      uploadState.set(form, state);
    }
    return state;
  }

  async function downscale(file) {
    const bitmap = await createImageBitmap(file);
    try {
      const scale = maxSide / Math.max(bitmap.width, bitmap.height);
      if (scale >= 1) return null;

      const canvas = document.createElement('canvas');
      canvas.width = Math.max(1, Math.round(bitmap.width * scale));
      canvas.height = Math.max(1, Math.round(bitmap.height * scale));
      canvas.getContext('2d').drawImage(bitmap, 0, 0, canvas.width, canvas.height);
      const blob = await new Promise(resolve => canvas.toBlob(resolve, file.type, 0.85));
      if (!blob || blob.type !== file.type || blob.size >= file.size) return null;

      return new File([blob], file.name, { type: file.type });
    } finally {
      bitmap.close();
    }
  }

  // Clears "in progress" UI so a bfcache restore or a Turbo page-cache snapshot never shows a stale state.
  function resetTransient() {
    document.querySelectorAll('form[data-scan-suggestion]').forEach(form => {
      const button = form.querySelector('button[type="submit"]');
      const status = form.querySelector('[data-scan-suggestion-status]');
      if (button) button.disabled = false;
      if (status) status.textContent = '';
    });

    document.querySelectorAll('form[data-scan-autosubmit] [data-scan-status]').forEach(status => {
      status.textContent = '';
    });

    const filename = document.getElementById('new-scan-filename');
    if (filename && filename.hasAttribute('data-initial-text')) {
      filename.textContent = filename.getAttribute('data-initial-text');
    }
    document.querySelectorAll('form[data-scan-upload][aria-busy]').forEach(form => form.removeAttribute('aria-busy'));
  }

  document.addEventListener('change', event => {
    const target = event.target;
    if (!target || !target.matches) return;

    if (target.id === 'new-scan-image') {
      const status = document.getElementById('new-scan-filename');
      if (!status) return;
      if (!status.hasAttribute('data-initial-text')) status.setAttribute('data-initial-text', status.textContent);
      status.textContent = target.files.length ? `Wybrano: ${target.files[0].name}` : status.getAttribute('data-initial-text');
      return;
    }

    // Book screen photo tiles: picking or taking a photo submits the form right away. requestSubmit()
    // fires the submit event, so the downscale handler below still runs before the upload.
    if (target.matches('input[type="file"]')) {
      const form = target.closest('form[data-scan-autosubmit]');
      if (!form || !target.files.length) return;

      const status = form.querySelector('[data-scan-status]');
      if (status) status.textContent = 'Zapisywanie zdjęcia…';
      if (form.requestSubmit) {
        form.requestSubmit();
      } else {
        form.submit();
      }
    }
  });

  function onSuggestionSubmit(event, form) {
    const button = form.querySelector('button[type="submit"]');
    const status = form.querySelector('[data-scan-suggestion-status]');

    if (button.disabled) {
      event.preventDefault();
    } else if (!form.querySelector('input[type="checkbox"]:checked')) {
      event.preventDefault();
      status.textContent = 'Wybierz co najmniej jedno zdjęcie.';
      form.querySelector('input[type="checkbox"]').focus();
    } else {
      button.disabled = true;
      status.textContent = 'Trwa przygotowywanie propozycji…';
    }
  }

  // Order matters with Turbo: this runs in the CAPTURE phase on document and calls preventDefault() synchronously for the
  // first submit, so Turbo's submit observer (bubble phase, skips defaultPrevented events) ignores it. Once the file is
  // downscaled we call requestSubmit() again with `submitting` set: that second submit event is not prevented, Turbo takes it
  // and builds its FormData synchronously inside the dispatch, i.e. with the already replaced input.files.
  async function onUploadSubmit(event, form) {
    const state = stateFor(form);
    if (state.submitting) return;
    if (state.resizing) {
      event.preventDefault();
      return;
    }

    const input = form.querySelector('input[type="file"]');
    const file = input && input.files[0];
    // Preserve unsupported formats and potentially animated images for server processing.
    if (!file || file.type !== 'image/jpeg') return;

    event.preventDefault();
    state.resizing = true;
    form.setAttribute('aria-busy', 'true');
    try {
      const resized = await downscale(file);
      if (input.files[0] !== file) return;
      if (resized) {
        const transfer = new DataTransfer();
        transfer.items.add(resized);
        input.files = transfer.files;
      }
    } catch (error) {
      // If browser processing fails, submit the original file normally.
      if (input.files[0] !== file) return;
    } finally {
      state.resizing = false;
      form.removeAttribute('aria-busy');
    }

    // The page may have been swapped (Turbo visit) while the image was processed: nothing left to submit.
    if (!form.isConnected) return;

    state.submitting = true;
    try {
      form.requestSubmit();
    } finally {
      state.submitting = false;
    }
  }

  document.addEventListener('submit', event => {
    const form = event.target;
    if (!form || !form.matches || event.defaultPrevented) return;

    if (form.matches('form[data-scan-suggestion]')) {
      onSuggestionSubmit(event, form);
    } else if (canDownscale && form.matches('form[data-scan-upload]')) {
      onUploadSubmit(event, form);
    }
  }, true);

  window.addEventListener('pageshow', resetTransient);
  document.addEventListener('turbo:before-cache', resetTransient);
})();
