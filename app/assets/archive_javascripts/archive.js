// Archive pages (docs/DOCUMENT_ARCHIVE_PLAN.md): the only script, and it only enhances plain forms.
//
//  - form[data-upload-form] with an input[data-autosubmit]: the form is sent as soon as photos are picked or taken
//    (one tap less on a phone), a status line says it is being sent, and a second send is blocked (no double
//    document). Without this script the person picks a file and taps the Save button.
//  - form[data-confirm]: asks before the form is sent (removing a page cannot be undone).
//
// Everything is delegated from `document`, so it keeps working if the page is swapped by Turbo later, and nothing is
// bound twice. Plain conservative ES2017 on purpose (Uglifier harmony): no optional chaining, no nullish coalescing.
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

  document.addEventListener('change', event => {
    const input = event.target;
    if (!input.matches || !input.matches('input[type="file"][data-autosubmit]')) return;
    if (!input.files || input.files.length === 0) return;

    const form = input.form;
    if (!form || form.dataset.sending === 'true') return;

    if (form.requestSubmit) {
      form.requestSubmit();
    } else {
      form.submit();
    }
  });

  document.addEventListener('submit', event => {
    const form = event.target;
    if (!form || !form.matches) return;

    const message = form.getAttribute('data-confirm');
    if (message && !window.confirm(message)) {
      event.preventDefault();
      return;
    }

    if (form.matches('form[data-upload-form]')) {
      if (form.dataset.sending === 'true') {
        event.preventDefault();
        return;
      }
      // Disable the buttons after the browser has collected the form data.
      window.setTimeout(() => setSending(form, true), 0);
    }
  });

  // Coming back to the page (back button, bfcache) must not show a form that is stuck in "sending".
  window.addEventListener('pageshow', () => {
    document.querySelectorAll('form[data-upload-form]').forEach(form => setSending(form, false));
  });
})();
