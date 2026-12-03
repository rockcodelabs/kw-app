(() => {
  const camera = document.getElementById('new-scan-image');
  if (camera) {
    const status = document.getElementById('new-scan-filename');
    const initialStatus = status.textContent;
    camera.addEventListener('change', () => {
      status.textContent = camera.files.length ? `Wybrano: ${camera.files[0].name}` : initialStatus;
    });
  }

  document.querySelectorAll('form[data-scan-suggestion]').forEach(form => {
    const button = form.querySelector('button[type="submit"]');
    const status = form.querySelector('[data-scan-suggestion-status]');

    form.addEventListener('submit', event => {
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
    });

    window.addEventListener('pageshow', () => {
      button.disabled = false;
      status.textContent = '';
    });
  });

  // Book screen photo tiles: picking or taking a photo submits the form right away. requestSubmit()
  // fires the submit event, so the downscale handler below still runs before the upload.
  document.querySelectorAll('form[data-scan-autosubmit]').forEach(form => {
    const input = form.querySelector('input[type="file"]');
    const status = form.querySelector('[data-scan-status]');

    input.addEventListener('change', () => {
      if (!input.files.length) return;

      if (status) status.textContent = 'Zapisywanie zdjęcia…';
      if (form.requestSubmit) {
        form.requestSubmit();
      } else {
        form.submit();
      }
    });

    window.addEventListener('pageshow', () => {
      if (status) status.textContent = '';
    });
  });

  const maxSide = 2000;
  if (!window.createImageBitmap || !window.DataTransfer || !window.File ||
      !HTMLCanvasElement.prototype.toBlob || !HTMLFormElement.prototype.requestSubmit) return;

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

  document.querySelectorAll('form[data-scan-upload]').forEach(form => {
    const input = form.querySelector('input[type="file"]');
    let resizing = false;
    let submitting = false;

    form.addEventListener('submit', async event => {
      if (submitting) return;
      if (resizing) {
        event.preventDefault();
        return;
      }

      const file = input.files[0];
      // Preserve unsupported formats and potentially animated images for server processing.
      if (!file || file.type !== 'image/jpeg') return;

      event.preventDefault();
      resizing = true;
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
        resizing = false;
        form.removeAttribute('aria-busy');
      }

      submitting = true;
      try {
        form.requestSubmit();
      } finally {
        submitting = false;
      }
    });
  });
})();
