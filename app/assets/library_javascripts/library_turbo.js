// Keeps Turbo Drive inside the library area. The library layout is the only layout that loads Turbo; the rest of the
// application (legacy layout) must never be swapped into the library shell, so anything that leaves
// /admin/inventories is turned into a normal, full page navigation.
//
// Plain conservative ES2017 on purpose (Uglifier harmony): no optional chaining, no nullish coalescing, no class fields,
// no optional catch binding.
(function () {
  'use strict';

  if (typeof window === 'undefined' || window.__libraryTurbo) { return; }
  window.__libraryTurbo = true;

  var LIBRARY_PATH = '/admin/inventories';

  function inLibraryArea(url) {
    return url.origin === window.location.origin &&
      (url.pathname === LIBRARY_PATH || url.pathname.indexOf(LIBRARY_PATH + '/') === 0);
  }

  function parseUrl(value) {
    try {
      return new URL(value, window.location.href);
    } catch (e) {
      return null;
    }
  }

  function fullNavigation(url) {
    window.location.assign(typeof url === 'string' ? url : url.href);
  }

  // The URL Turbo is rendering for: the visit's final location (after redirects), else the history location.
  function visitLocation() {
    var turbo = window.Turbo;
    var session = turbo && turbo.session;
    var visit = session && session.navigator && session.navigator.currentVisit;
    var location = visit && (visit.redirectedToLocation || visit.location);
    if (!location && session && session.location) { location = session.location; }
    return (location && location.href) || window.location.href;
  }

  // First line of defence: the response itself. `response.url` is the FINAL url after redirects, so a redirect to the
  // sign-in page or to the legacy catalogue is caught here, before Turbo parses or renders anything.
  document.addEventListener('turbo:before-fetch-response', function (event) {
    var fetchResponse = event.detail && event.detail.fetchResponse;
    var response = fetchResponse && fetchResponse.response;
    var url = response && response.url ? parseUrl(response.url) : null;
    if (!url) { return; }

    // A failed form POST must not be repeated as a GET of its own URL; the before-render guard covers that case.
    var fromForm = !!(event.target && event.target.tagName === 'FORM');

    var leaves = !inLibraryArea(url);
    var unauthorised = !fromForm && (response.status === 401 || response.status === 403);
    if (leaves || unauthorised) {
      event.preventDefault();
      fullNavigation(url);
    }
  });

  // Second line of defence: whatever HTML is about to be rendered must be a library shell page (error pages, anything
  // unexpected). Otherwise do a full navigation to the visit URL and let the server render it with the right layout.
  document.addEventListener('turbo:before-render', function (event) {
    var body = event.detail && event.detail.newBody;
    if (body && body.hasAttribute && body.hasAttribute('data-library-shell')) { return; }

    event.preventDefault();
    fullNavigation(visitLocation());
  });
})();
