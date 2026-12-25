#import "@preview/cetz:0.3.4"
#import "@preview/bytefield:0.0.9": *

#let ink = luma(15)
#let muted = luma(85)
#let tint-hdr = luma(236)
#let tint-src = luma(248)
#let tint-dst = white
#let rule-thin = 0.65pt + ink
#let rule-bold = 1.35pt + ink

#let sans = ("IBM Plex Sans", "Liberation Sans")
#let mono = ("IBM Plex Mono", "Liberation Mono")

// Crisp B&W 45-degree diagonal hatch for reserved fields
#let hatch = tiling(size: (5pt, 5pt))[
  #place(rect(width: 100%, height: 100%, fill: white, stroke: none))
  #place(line(start: (0%, 100%), end: (100%, 0%), stroke: 0.45pt + luma(115)))
  #place(line(start: (-50%, 50%), end: (50%, -50%), stroke: 0.45pt + luma(115)))
  #place(line(start: (50%, 150%), end: (150%, 50%), stroke: 0.45pt + luma(115)))
]

#let fld(name, range: none) = {
  set par(leading: 0.35em)
  text(font: mono, size: 8.6pt, weight: "semibold", fill: ink, name)
  if range != none {
    h(4pt)
    text(font: mono, size: 7.9pt, weight: "regular", fill: muted, range)
  }
}

#let res-label = box(
  fill: white,
  inset: (x: 4.5pt, y: 1.5pt),
  radius: 1.5pt,
  text(font: mono, size: 8.1pt, weight: "regular", style: "italic", fill: luma(55), "reserved"),
)

#set page(width: 159.2mm, height: auto, margin: (x: 1.5pt, y: 2.5pt), fill: white)
#set text(font: sans, size: 8.5pt, fill: ink)

// Usable width ≈ 158.14mm -> 15.80 cm
#let W = 15.80

// ------------------------------------------------------------
// (a) Reserved DDR window + zoom connector (CeTZ)
// ------------------------------------------------------------
#cetz.canvas(length: 1cm, {
  import cetz.draw: *

  let x0 = 0.0
  let x1 = 3.20   // Header page (4 KiB, enlarged for readability)
  let x2 = 9.50   // Source (1,020 KiB)
  let x3 = W      // Destination (1,024 KiB)

  let y-b-head = 0.0
  let y-bar-bot = 0.78
  let y-bar-top = 1.88
  let y-tick-top = 2.08
  let y-head = 2.78

  // Section header (a)
  content((x0, y-head), anchor: "west", padding: 0pt, [
    #text(font: sans, size: 9.5pt, weight: "bold")[(a)]
    #h(5pt)
    #text(font: sans, size: 9.5pt, weight: "bold")[Reserved DDR window]
  ])
  content((x3, y-head), anchor: "east", padding: 0pt, [
    #text(font: sans, size: 8.2pt, style: "italic", fill: muted)[Byte offsets from base ]#text(font: mono, size: 8.2pt, style: "italic", fill: muted)[D]
  ])

  // Region fills (light grayscale hierarchy, print-safe B&W)
  rect((x0, y-bar-bot), (x1, y-bar-top), fill: tint-hdr, stroke: none)
  rect((x1, y-bar-bot), (x2, y-bar-top), fill: tint-src, stroke: none)
  rect((x2, y-bar-bot), (x3, y-bar-top), fill: tint-dst, stroke: none)

  // Internal thin vertical dividers
  line((x1, y-bar-bot), (x1, y-bar-top), stroke: rule-thin)
  line((x2, y-bar-bot), (x2, y-bar-top), stroke: rule-thin)

  // Thick outer border for the whole DDR window
  rect((x0, y-bar-bot), (x3, y-bar-top), fill: none, stroke: rule-bold)

  // Address boundary ticks & monospace hex offsets
  for (x, addr, anc) in (
    (x0, "0x000000", "south-west"),
    (x1, "0x001000", "south"),
    (x2, "0x100000", "south"),
    (x3, "0x200000", "south-east"),
  ) {
    line((x, y-bar-top), (x, y-tick-top), stroke: 0.75pt + ink)
    content((x, y-tick-top + 0.07), anchor: anc, padding: 0pt,
      text(font: mono, size: 7.8pt, fill: ink, addr))
  }

  // Region titles & sizes
  let y-mid = (y-bar-bot + y-bar-top) / 2
  content(((x0 + x1) / 2, y-mid + 0.19), anchor: "center",
    text(font: sans, size: 8.6pt, weight: "bold")[Header page])
  content(((x0 + x1) / 2, y-mid - 0.21), anchor: "center",
    text(font: sans, size: 7.8pt, fill: muted)[4 KiB])

  content(((x1 + x2) / 2, y-mid + 0.19), anchor: "center",
    text(font: sans, size: 8.6pt, weight: "bold")[Source: AAD ‖ pad ‖ payload])
  content(((x1 + x2) / 2, y-mid - 0.21), anchor: "center",
    text(font: sans, size: 7.8pt, fill: muted)[1,020 KiB])

  content(((x2 + x3) / 2, y-mid + 0.19), anchor: "center",
    text(font: sans, size: 8.6pt, weight: "bold")[Destination: payload])
  content(((x2 + x3) / 2, y-mid - 0.21), anchor: "center",
    text(font: sans, size: 7.8pt, fill: muted)[1,024 KiB])

  // Dashed zoom connector from Header page down to (b) Descriptor
  let x-mid-hdr = (x0 + x1) / 2
  line(
    (x-mid-hdr, y-bar-bot),
    (x-mid-hdr, y-b-head),
    (2.38, y-b-head),
    stroke: (paint: ink, thickness: 0.85pt, dash: (3pt, 2.2pt)),
    mark: (end: "stealth", fill: ink, scale: 0.55),
  )

  // Section header (b)
  content((x0, y-b-head), anchor: "west", padding: 0pt,
    text(font: sans, size: 9.5pt, weight: "bold")[(b)])
  content((2.54, y-b-head), anchor: "west", padding: 0pt, [
    #text(font: sans, size: 9.5pt, weight: "bold")[Descriptor: ]#text(font: mono, size: 8.8pt, weight: "semibold")[D + 0x00 … D + 0x2F]
  ])
  content((x3, y-b-head), anchor: "east", padding: 0pt,
    box(
      fill: luma(246),
      stroke: 0.55pt + luma(165),
      inset: (x: 5pt, y: 2.2pt),
      radius: 1.5pt,
      [#text(font: mono, size: 7.8pt, weight: "semibold", fill: ink, "flags[0]")#text(font: sans, size: 7.8pt, fill: muted, " = decrypt")],
    )
  )
})

#v(-3pt)

// ------------------------------------------------------------
// (b) 48-byte Descriptor (3 x 128-bit beats) via @preview/bytefield
// ------------------------------------------------------------
#let row-h = 24pt
#let pre-w = 64pt
#let col-beat = 20pt
#let col-off = 34pt

#let beat-label(idx, off) = grid(
  columns: (col-beat, col-off),
  align: (center + horizon, right + horizon),
  text(font: sans, size: 8.4pt, weight: "bold", fill: ink, idx),
  text(font: mono, size: 8.0pt, weight: "regular", fill: muted, off),
)

#block(width: 100%, {
  // Align "Beat" and "Offset" headers with the 0..15 byte-index ruler
  place(top + left, dx: 2pt, dy: 6.5pt,
    grid(
      columns: (col-beat, col-off),
      align: (center + bottom, right + bottom),
      text(font: sans, size: 7.6pt, weight: "bold", fill: muted)[Beat],
      text(font: sans, size: 7.6pt, weight: "bold", fill: muted)[Offset],
    )
  )

  show: bf-config.with(
    row-height: row-h,
    header-font-size: 7.8pt,
    stroke: rule-thin,
  )

  // Mono numerals for byte-index header (scoped cleanly so data cells stay untouched)
  let bf = {
    set text(font: mono, weight: "semibold", fill: ink)
    bytefield(
      bpr: 16,
      pre: (pre-w,),
      bitheader(
        "all",
        text-size: 7.7pt,
      ),
      note(left, inset: (left: 2pt, right: 8pt))[#beat-label("0", "+0x00")],
      bits(4, fill: white)[#fld("aad_len")],
      bits(4, fill: white)[#fld("msg_len")],
      bits(4, fill: luma(246))[#fld("flags")],
      bits(4, fill: hatch)[#res-label],

      note(left, inset: (left: 2pt, right: 8pt))[#beat-label("1", "+0x10")],
      bits(12, fill: white)[#fld("nonce", range: "[95:0]")],
      bits(4, fill: hatch)[#res-label],

      note(left, inset: (left: 2pt, right: 8pt))[#beat-label("2", "+0x20")],
      bits(16, fill: luma(248))[#fld("expected_tag", range: "[127:0]")],
    )
  }
  bf

  // Subtle byte-column tick marks along the top edge of the 16-byte grid
  place(
    bottom + right,
    dy: -3 * row-h + 3.2pt,
    box(
      width: 100% - pre-w,
      height: 3.2pt,
      grid(
        columns: (1fr,) * 16,
        stroke: (x, y) => (
          left: if x > 0 and calc.rem(x, 4) != 0 { 0.45pt + luma(155) } else { none },
        ),
        ..range(16).map(_ => []),
      ),
    ),
  )

  // Bold outer border frame over the 3-beat data grid
  place(
    bottom + right,
    rect(
      width: 100% - pre-w,
      height: 3 * row-h,
      fill: none,
      stroke: rule-bold,
    ),
  )
})
