# Rubric: OmaGlimpse desktop cards, rendered at several sizes

The images are single desktop cards of a Linux desktop widget plugin (system monitor with CPU/RAM/GPU rings,
battery, media player, top processes, network speed, disk usage, temperature), drawn at their real pixel size
with the user's theme. File names say card and size (width x height in pixels). The cards sit on a desktop, so
they must be readable at a glance from a normal seat, not only when zoomed in.

Score the whole set, strictly, from 0 to 10 for how good the displays of readings and inputs look and work.
Judge these, in this order of weight:

1. Readability at a glance (30%): the main reading of each card is the first thing the eye lands on, large and
   high contrast; labels and units are clearly secondary but still legible (no tiny, faint or crushed text).
2. Nothing broken (25%): no clipped, overlapping, truncated ("BATTE...") or overflowing text; no content touching
   the card edge; no large dead areas next to cramped areas; no controls that cannot be pressed at the shown size.
3. Hierarchy and spacing (15%): a consistent rhythm of padding and gaps; related things grouped; alignment of
   numbers and labels; consistent header, label and value styles across all seven cards.
4. Number and graph display (15%): numbers keep a stable width and unit style; graphs and rings have clear
   scale, ends and contrast, are not noisy or cut off; small cards degrade gracefully (fewer, bigger items,
   never the same layout shrunk).
5. Visual polish and consistency (15%): corner radius, borders, colour use and emphasis feel like one design
   family; theme colours are used with intent (one accent, not decoration everywhere).

A 10 means a designer would ship all of it unchanged. A 7 is good with a few noticeable flaws. A 5 means several
cards have problems a user would notice. Name the single worst card and size in "worst".
