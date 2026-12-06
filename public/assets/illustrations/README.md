# Home artwork

Eight original, individually authored vector scenes: `lastthird.svg`, `fajr.svg`,
`sunrise.svg`, `dhuhr.svg`, `asr.svg`, `maghrib.svg`, `isha.svg`, `midnight.svg`.
They share a pointed arch, emerald valley, river, mosque silhouette and gold rim.
Asr places the sun high on the right with a long diagonal ground shadow. These
are symbolic time-of-day illustrations, not predictions of the moon's phase.

Each SVG hides fine details at a rendered width of 64px or less. No icon is a
crop of the hero, and neither the concept screenshot nor an icon sheet is used.

The separate day and night header backgrounds and their generation prompts are documented in [the header artwork notes](../ornaments/README.md).

## Fasting widget artwork

`sehur.png` and `iftar.png` are transparent raster assets finalized with built-in
ImageGen from the approved Dawn & sunset table concept. Sehur shows water and
hurma before dawn; Iftar shows rice, vegetables and bread beside sunset hills.
The countdown alternates these pictures in the existing gold frame.

Final prompt for each asset: extract and faithfully reproduce only its approved
large medallion, preserving the gold pointed frame, palette, composition and
softly textured illustration; retain opaque scenery inside the frame and genuine
transparency outside; center the complete icon with a small margin; omit text,
labels, the widget, a second medallion and watermarks. The Sehur subject is a water
glass and three hurma on a cream plate with teal predawn hills and a crescent;
the Iftar subject is rice and vegetables with bread, teal hills and amber sunset.

`sehur.svg` and `iftar.svg` place the retained raster artwork inside the prayer
icons' exact 128×132 arch and gold rim gradient. The original generated border
is outside the clip. `scripts/sync-mobile-assets.mjs` renders these wrappers into
the same 156×161 mobile canvas as the prayer pictures. Outline alpha and rim
colors are checked against the Fajr icon by the Android fasting check.

The Android `widget_fasting_preview.png` reuses `widget_countdown_preview.png` at
2172×724. Built-in ImageGen supplied the Iftar label and icon edit: replace only
"Zora (sabah)" and the Fajr picture with "Iftar" and its approved meal picture;
retain the black pill, "1h 48m" timer, progress ring and transparency. Only the
icon and label regions are copied into the original, with all other pixels
verified unchanged.
