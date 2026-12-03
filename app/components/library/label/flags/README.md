# Country flag assets for library labels

43 files `<iso2>.png`, one per country of `Library::Catalog::COUNTRIES`
(mapping: `Library::Label::Flags::CODES`). Each is a 128x96 px, 1-bit, black-and-white
(ordered-dithered) PNG, a few hundred bytes to ~1 KB, used by `Library::Label::FlagImage`
for the NIIMBOT D110_M (203 dpi, thermal black-and-white) flag sticker.

## Provenance

- Source: `flag-icons-rails` 3.4.6.1 (`app/assets/images/flags/4x3/<iso2>.svg`, all `viewBox="0 0 640 480"`),
  based on [flag-icons](https://github.com/lipis/flag-icons), MIT license.
- Rendered once with macOS `qlmanage` (512x512 PNG, flag centred and padded to a square),
  then cropped to the 512x384 flag area and converted with ImageMagick 6.9.11 (`-ordered-dither o8x8`).
- The production image's ImageMagick has no SVG delegate, so the PNGs are committed
  instead of being rendered at runtime.

## Reproduction

Run on the macOS host from the repository root. `app` is the docker-compose service.

```sh
GEM=/usr/local/bundle/gems/flag-icons-rails-3.4.6.1/app/assets/images/flags/4x3
CODES="pl sk cz at de ch it fr es ad pt si hr me al bg ro ua gr tr ge no se is ma tz ke np in pk cn kg kz pe bo ar cl ec mx us ca jo aq"
W=$(mktemp -d); mkdir -p "$W/svg" "$W/ql"

# 1. copy the SVGs out of the container and render them on the host (512x512 PNG, flag centred)
for c in $CODES; do docker-compose exec -T app sh -c "cat $GEM/$c.svg" > "$W/svg/$c.svg"; done
qlmanage -t -s 512 -o "$W/ql" "$W"/svg/*.svg

# 2. ship the renders into the container, convert to 128x96 1-bit PNGs
tar cf - -C "$W/ql" . | docker-compose exec -T app sh -c 'rm -rf /tmp/fw && mkdir -p /tmp/fw/ql /tmp/fw/out && tar xf - -C /tmp/fw/ql'
docker-compose exec -T app sh -c 'cd /tmp/fw/ql && for f in *.svg.png; do c=${f%.svg.png}; \
  convert $f -crop 512x384+0+64 +repage -background white -alpha remove -alpha off \
    -resize 128x96! -colorspace Gray -ordered-dither o8x8 -type bilevel -depth 1 \
    -define png:color-type=0 -strip -define png:compression-level=9 ../out/$c.png; done'

# 3. copy the results back into the repository
docker-compose exec -T app sh -c 'cd /tmp/fw/out && tar cf - *.png' | tar xf - -C app/components/library/label/flags
```

The `-crop 512x384+0+64` step removes the white padding added by `qlmanage` (it fits the 4:3 flag
into a 512x512 square: 64 px above and below). Nepal's flag is not rectangular; its surroundings
are kept white.

Check the result with a contact sheet (`montage *.png -tile 7x -geometry 128x96+6+6 sheet.png`) and
`identify -format '%f %wx%h %[type]\n' *.png` (expect `128x96 Bilevel`, PNG IHDR bit depth 1).
