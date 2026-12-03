Turbo 8.0.23 (MIT, see turbo-LICENSE.txt)
Source: npm package @hotwired/turbo@8.0.23, file dist/turbo.es2017-umd.js, unmodified (defines the global `Turbo`).
npm integrity: sha512-GZ7cijxEZ6Ig71u7rD6LHaRv/wcE/hNsc+nEfiWOkLNqUgLOwo5MNGWOy5ZV9ZUDSiQx1no7YxjTNnT4O6//cQ==
SHA-256 of the file: f9e09e3a3093874fe56d5341ca3594ac959f8b097c9b6171a5b37838da3aec81
Served as a static file on purpose: it bypasses the Sprockets/Uglifier pipeline.
Used by the library layout only (app/views/layouts/library.html.slim); the legacy layout does not load it.
Note: the npm tarball has no LICENSE file; turbo-LICENSE.txt is the standard MIT text with the copyright line from the file header.
Upgrade: npm pack @hotwired/turbo@8, copy dist/turbo.es2017-umd.js to turbo-<version>.js and update the script tag in the layout.
