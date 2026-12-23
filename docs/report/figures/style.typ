// Shared Q05-compliant vector diagram style for CE433 AEAD report & slides.
// Palette is high-contrast and legible in both color and grayscale print.

#let ink  = rgb("192b38")
#let sub  = rgb("496071")
#let a    = rgb("006d64")
#let b    = rgb("374e98")
#let oa   = rgb("a54812")
#let ta   = rgb("dcf1ec")
#let tb   = rgb("e7ebfb")
#let to   = rgb("fcebd9")
#let pale = rgb("f1f4f6")
#let rule = rgb("c3cfd6")

#let at(x, y, z) = place(top + left, dx: x * 1pt, dy: y * 1pt, z)

#let fig(w: 1000, h: 420, body) = {
  set page(width: w * 1pt, height: h * 1pt, margin: 0pt, fill: white)
  block(width: w * 1pt, height: h * 1pt, body)
}

#let t(x, y, s, n: 15, c: ink, m: false, bold: false, side: center) = context {
  let z = text(
    font: if m { "IBM Plex Mono" } else { "IBM Plex Sans" },
    size: n * 1pt,
    weight: if bold { "semibold" } else { "regular" },
    fill: c,
    top-edge: "cap-height",
    bottom-edge: "baseline",
    s,
  )
  let w = measure(z).width / 1pt
  let l = x - (if side == center { w / 2 } else if side == right { w } else { 0 })
  at(l, y - n * 0.36, z)
}

#let mono(x, y, s, n: 14, c: ink, side: center) = t(x, y, s, n: n, c: c, m: true, side: side, bold: true)
#let title(x, y, s, c: sub, n: 13, side: center) = t(x, y, upper(s), n: n, c: c, bold: true, side: side)

#let panel(x, y, w, h, f: white, c: none, r: 0, k: 1.45, d: false) = at(
  x, y,
  rect(
    width: w * 1pt,
    height: h * 1pt,
    fill: f,
    radius: r * 1pt,
    stroke: if c == none { none } else { (paint: c, thickness: k * 1pt, dash: if d { "dashed" } else { "solid" }) },
  ),
)

#let boxx(x, y, w, h, s, f: white, c: ink, n: 14, r: 0, mc: true, subtext: none) = {
  let tc = if f == ink or f == c { white } else { c }
  let sc = if f == ink or f == c { pale } else { sub }
  at(
    x - w / 2, y - h / 2,
    rect(
      width: w * 1pt,
      height: h * 1pt,
      fill: f,
      radius: r * 1pt,
      stroke: if c == none { none } else { c + 1.45pt },
      inset: 3pt,
      align(center + horizon, {
        set par(leading: 0.42em)
        text(
          font: if mc { "IBM Plex Mono" } else { "IBM Plex Sans" },
          size: n * 1pt,
          weight: "semibold",
          fill: tc,
          s,
        )
        if subtext != none {
          linebreak()
          v(-2pt)
          text(
            font: "IBM Plex Sans",
            size: (n - 2.6) * 1pt,
            weight: "regular",
            fill: sc,
            subtext,
          )
        }
      }),
    ),
  )
}

#let circle0(x, y, r, f: white, c: ink, k: 1.5) = at(
  x - r, y - r,
  circle(radius: r * 1pt, fill: f, stroke: if c == none { none } else { c + k * 1pt }),
)

#let dot(x, y, c: ink) = circle0(x, y, 3.5, f: c, c: none)

#let path0(ps, c: ink, k: 1.7, arr: true, d: false) = {
  let pt(p) = (p.at(0) * 1pt, p.at(1) * 1pt)
  for (u, v) in ps.windows(2) {
    at(0, 0, line(start: pt(u), end: pt(v), stroke: (paint: c, thickness: k * 1pt, dash: if d { "dashed" } else { "solid" })))
  }
  if arr {
    let (x, y) = ps.last()
    let (p, q) = ps.at(-2)
    let ang = calc.atan2(x - p, y - q)
    let hl = 6 + k
    let lx = calc.cos(ang) * hl
    let ly = calc.sin(ang) * hl
    at(0, 0, polygon(
      pt((x, y)),
      pt((x - lx + ly * 0.48, y - ly - lx * 0.48)),
      pt((x - lx - ly * 0.48, y - ly + lx * 0.48)),
      fill: c,
      stroke: none,
    ))
  }
}

#let wire(x, y, u, v, ..args) = path0(((x, y), (u, v)), ..args)
#let bar(x, y, u, v, c: rule, k: 1.1, d: false) = wire(x, y, u, v, k: k, c: c, arr: false, d: d)

#let op(x, y, s, col: ink, rad: 15, f: white) = {
  circle0(x, y, rad, f: f, c: col, k: 1.7)
  t(x, y, s, n: if s.len() > 1 { 11 } else { 20 }, c: col, bold: true)
}

#let reg(x, y, w, s, col: a, h: 42, f: white, n: 13) = {
  boxx(x, y, w, h, s, f: f, c: col, n: n)
  path0(((x - w / 2 + 6, y + h / 2), (x - w / 2 + 12, y + h / 2 - 7), (x - w / 2 + 18, y + h / 2)), arr: false, c: col, k: 1.35)
}

#let diamond(x, y, hw, hh, s, c: oa, f: to, n: 13) = {
  at(0, 0, polygon(
    ((x) * 1pt, (y - hh) * 1pt),
    ((x + hw) * 1pt, (y) * 1pt),
    ((x) * 1pt, (y + hh) * 1pt),
    ((x - hw) * 1pt, (y) * 1pt),
    fill: f,
    stroke: c + 1.5pt,
  ))
  t(x, y, s, n: n, c: c, bold: true)
}

#let bustick(x, y, label, c: sub, dy: -13) = {
  wire(x - 4, y + 6, x + 4, y - 6, c: c, k: 1.2, arr: false)
  mono(x, y + dy, label, n: 11, c: c)
}

#let mux(x, y, w, h, s, c: ink, f: pale, n: 12) = {
  let dx = 6
  at(0, 0, polygon(
    ((x - w / 2) * 1pt, (y - h / 2) * 1pt),
    ((x + w / 2) * 1pt, (y - h / 2 + dx) * 1pt),
    ((x + w / 2) * 1pt, (y + h / 2 - dx) * 1pt),
    ((x - w / 2) * 1pt, (y + h / 2) * 1pt),
    fill: f,
    stroke: c + 1.45pt,
  ))
  t(x, y, s, n: n, c: c, bold: true)
}
