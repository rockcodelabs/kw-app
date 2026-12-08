// Archive pages (docs/DOCUMENT_ARCHIVE_PLAN.md): small enhancements on top of plain server-rendered forms. Every action
// also works without this script. It runs after jQuery and Foundation (the main layout loads them), loaded deferred.
//
//  - form[data-upload-form] with an input[data-autosubmit]: sent as soon as files are picked or dropped, a status line
//    says it is being sent, and a second send is blocked (no double document).
//  - form[data-dropzone]: files can be dragged onto the form.
//  - #document-viewer: thumbnails, previous/next buttons and the arrow keys change the page, a click zooms the photo.
//  - #archive-tabs: the tab last used on a document is opened again after a save or a link (sessionStorage).
//
// Confirmations of `form[data-confirm]` are asked by jquery_ujs, not here (two prompts would appear).
// Everything is delegated from `document`, so it keeps working if the page is swapped later and nothing is bound
// twice. Plain conservative ES2017 on purpose (Uglifier harmony): no optional chaining, no nullish coalescing.
(() => {
  if (window.__archivePages) return;
  window.__archivePages = true;

  const sendingText = 'Wysyłanie… nie zamykaj tej strony.';

  function setSending(form, sending) {
    form.dataset.sending = sending ? 'true' : 'false';
    form.querySelectorAll('input[type="submit"], button[type="submit"]').forEach(button => {
      button.disabled = sending;
    });
    const status = form.querySelector('[data-upload-status]');
    if (status) status.textContent = sending ? sendingText : '';
  }

  function submitUpload(form) {
    if (!form || form.dataset.sending === 'true') return;
    if (form.requestSubmit) {
      form.requestSubmit();
    } else {
      form.submit();
    }
  }

  document.addEventListener('change', event => {
    const input = event.target;
    if (!input.matches || !input.matches('input[type="file"][data-autosubmit]')) return;
    if (!input.files || input.files.length === 0) return;

    submitUpload(input.form);
  });

  document.addEventListener('submit', event => {
    const form = event.target;
    if (!form || !form.matches || !form.matches('form[data-upload-form]')) return;

    if (form.dataset.sending === 'true') {
      event.preventDefault();
      return;
    }
    // Disable the buttons after the browser has collected the form data.
    window.setTimeout(() => setSending(form, true), 0);
  });

  // Coming back to the page (back button, bfcache) must not show a form that is stuck in "sending".
  window.addEventListener('pageshow', () => {
    document.querySelectorAll('form[data-upload-form]').forEach(form => setSending(form, false));
  });

  // ---- drag and drop of files onto an upload form

  function dropzone(event) {
    const target = event.target;
    return target && target.closest ? target.closest('form[data-dropzone]') : null;
  }

  function hasFiles(event) {
    const types = event.dataTransfer && event.dataTransfer.types;
    return !!types && Array.prototype.indexOf.call(types, 'Files') !== -1;
  }

  document.addEventListener('dragover', event => {
    const form = dropzone(event);
    if (!form || !hasFiles(event)) return;
    event.preventDefault();
    form.classList.add('is-dragover');
  });

  document.addEventListener('dragleave', event => {
    const form = dropzone(event);
    if (form && !form.contains(event.relatedTarget)) form.classList.remove('is-dragover');
  });

  document.addEventListener('drop', event => {
    const form = dropzone(event);
    if (!form || !hasFiles(event)) return;
    event.preventDefault();
    form.classList.remove('is-dragover');

    const input = form.querySelector('input[type="file"]');
    if (!input || !event.dataTransfer.files.length) return;
    input.files = event.dataTransfer.files;
    submitUpload(form);
  });

  // ---- the photo viewer

  function showPage(viewer, wanted) {
    const thumbs = Array.prototype.slice.call(viewer.querySelectorAll('.archive-viewer__thumb'));
    if (thumbs.length === 0) return;

    const index = Math.max(0, Math.min(thumbs.length - 1, wanted));
    const thumb = thumbs[index];
    const big = thumb.getAttribute('href');
    const stage = viewer.querySelector('[data-viewer-stage]');
    const source = stage.querySelector('source');
    const image = stage.querySelector('img');

    if (source) source.srcset = big;
    image.src = thumb.getAttribute('data-viewer-thumb');
    image.alt = 'Strona ' + (index + 1);
    stage.classList.remove('is-zoomed');
    stage.scrollTop = 0;
    stage.scrollLeft = 0;

    const label = viewer.querySelector('[data-viewer-label]');
    if (label) label.textContent = 'Strona ' + (index + 1) + ' z ' + thumbs.length;
    const open = viewer.querySelector('[data-viewer-open]');
    if (open) open.setAttribute('href', big);

    thumbs.forEach((item, position) => {
      if (position === index) {
        item.setAttribute('aria-current', 'true');
      } else {
        item.removeAttribute('aria-current');
      }
    });
    viewer.setAttribute('data-viewer-current', String(index));
  }

  function currentPage(viewer) {
    return parseInt(viewer.getAttribute('data-viewer-current') || '0', 10);
  }

  document.addEventListener('click', event => {
    const target = event.target;
    if (!target || !target.closest) return;
    const viewer = target.closest('#document-viewer');
    if (!viewer) return;

    const thumb = target.closest('.archive-viewer__thumb');
    if (thumb) {
      event.preventDefault();
      showPage(viewer, parseInt(thumb.getAttribute('data-viewer-page'), 10) - 1);
    } else if (target.closest('[data-viewer-prev]')) {
      showPage(viewer, currentPage(viewer) - 1);
    } else if (target.closest('[data-viewer-next]')) {
      showPage(viewer, currentPage(viewer) + 1);
    } else if (target.closest('[data-viewer-stage]')) {
      viewer.querySelector('[data-viewer-stage]').classList.toggle('is-zoomed');
    }
  });

  document.addEventListener('keydown', event => {
    if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return;
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;

    const field = event.target;
    if (field && field.matches && field.matches('input, textarea, select, [contenteditable="true"]')) return;

    const viewer = document.getElementById('document-viewer');
    if (!viewer || viewer.offsetParent === null) return; // not shown (a phone)
    showPage(viewer, currentPage(viewer) + (event.key === 'ArrowRight' ? 1 : -1));
  });

  // ---- remember the tab of a document

  if (window.jQuery) {
    window.jQuery(() => {
      const tabs = window.jQuery('#archive-tabs');
      if (tabs.length === 0) return;

      const key = 'archive-tab-' + tabs.attr('data-document-id');

      // After the tick in which Foundation starts its own tabs, whatever the order of the scripts.
      window.setTimeout(() => {
        try {
          const saved = window.sessionStorage.getItem(key);
          if (saved && tabs.find('a[href="' + saved + '"]').length) tabs.foundation('selectTab', saved);
        } catch (error) { /* storage can be blocked: the first tab stays open */ }

        tabs.on('change.zf.tabs', (event, tab) => {
          try {
            window.sessionStorage.setItem(key, tab.find('a').attr('href'));
          } catch (error) { /* ignore */ }
        });
      }, 0);
    });
  }
})();
