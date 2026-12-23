// One 900-unit sheet spans the report's 159.2 mm text block.
// Pure black ink. Legacy fill names stay white so every plate shares one print style.
#let ink = black
#let (muted,guide,ctl,acc,hot,solid) = (black,black,black,black,black,black)
#let (blue,rose,peach,gray,lilac) = (white,white,white,white,white)
#let at(x,y,z) = place(top+left, dx:x*1pt, dy:y*1pt, z)
#let face = ("Liberation Serif", "New Computer Modern")
#let sheet(h, body) = {
  set page(width:900pt, height:h * 1pt, margin:0pt, fill:white)
  set text(font:face, size:18pt, fill:ink)
  set par(leading:0.2em)
  block(width:900pt, height:h * 1pt,body)
}
#let xy(p) = (p.at(0) * 1pt, p.at(1) * 1pt)
#let lab(x, y, s, n:18, c:ink, b:false,  side:center, i:false) = context {
  let z = text(font:face, size:n * 1pt,
    weight:if b {"bold"} else {"regular"}, style:if i {"italic"} else {"normal"}, fill:c,
    top-edge:"cap-height", bottom-edge:"baseline", s)
  let zsize = measure(z)
  let l = x - (if side == center {zsize.width / 2pt} else if side == right {zsize.width / 1pt} else {0})
  assert(l >= -0.15 and l + zsize.width / 1pt < 900.2, message:"Label outside sheet: " + repr(s))
  at(l,y - zsize.height / 2pt,z)
}
// Hard lower-right shadow only on enclosures and registers, never data grids.
#let shadow(x,y,w,h) = at(x+2.4,y+2.4,rect(width:w*1pt,height:h*1pt,fill:black,stroke:none))
#let area(x,y,w,h,f:white,c:ink,k:1.2,d:false,raised:false) = {
  if (d or raised) and c != none {shadow(x,y,w,h)}
  at(x,y,rect(width:w * 1pt, height:h * 1pt, fill:f,
  stroke:if c == none { none } else { (paint:c,thickness:k*1pt,dash:if d {"dashed"} else {"solid"}) }))
}
#let cell(x,y,w,h,s,f:white,c:ink,k:1.2,n:18,b:false,tc:ink) = {
  area(x,y,w,h,f:f,c:c,k:k)
  if s != none { lab(x+w/2,y+h/2,s,n:n,b:b,c:tc) }
}
#let tip(p,q,c:ink,z:8) = {
  let (x,y) = p
  let a = calc.atan2(x - q.at(0), y - q.at(1))
  let (u,v) = (calc.cos(a)*z,calc.sin(a)*z)
  at(0,0,polygon(xy(p),xy((x - u + 0.42*v,y - v - 0.42*u)),xy((x - u - 0.42*v,y - v + 0.42*u)),fill:c,stroke:none))
}
#let path(ps,c:ink,k:1.25,d:false,end:true,both:false,z:8) = {
  for (p,q) in ps.windows(2) {
    at(0,0,line(start:xy(p),end:xy(q),stroke:(paint:c,thickness:k * 1pt,cap:"square",dash:if d {"dashed"} else {"solid"})))
  }
  if end { tip(ps.last(),ps.at(-2),c:c,z:z) }
  if both { tip(ps.first(),ps.at(1),c:c,z:z) }
}
#let link(x,y,u,v,..opts) = path(((x,y),(u,v)),..opts)
#let h(x,u,y,..opts) = link(x,y,u,y,..opts)
#let v(x,y,t,..opts) = link(x,y,x,t,..opts)
#let rule(x,y,u,t,c:guide,d:false,k:1) = link(x,y,u,t,end:false,c:c,d:d,k:k)
#let joint(x,y,c:ink,r:3.4) = at(x - r,y - r,circle(radius:r*1pt,fill:c,stroke:none))
#let tick(x,y,s,n:16,dy:-17,c:ink) = {
  link(x - 4,y+7,x+4,y - 7,c:c,k:1.25,end:false)
  lab(x,y+dy,s,c:c,n:n)
}
#let reg(x,y,w,h,s,f:white,c:ink,n:17,b:false) = {
  shadow(x,y,w,h)
  cell(x,y,w,h,s,f:f,c:c,n:n,b:b)
  let a = if w < 26 {x+w/2} else {x+10}
  path(((a - 6,y+h),(a,y+h - 7),(a+6,y+h)),end:false,c:c,k:1.15)
}
#let mux(x,y,w,hh,t:"0",l:"1",n:16,f:white) = {
  at(0,0,polygon(xy((x,y)),xy((x+w,y+10)),xy((x+w,y+hh - 10)),xy((x,y+hh)),fill:f,stroke:ink+1.2pt))
  lab(x+w*0.43,y+hh/4,t,n:n)
  lab(x+w*0.43,y+3*hh/4,l,n:n)
}
#let xor(x,y,r:16) = {
  at(x - r,y - r,circle(radius:r*1pt,stroke:ink+1.4pt,fill:white))
  h(x - r,x+r,y,end:false)
  v(x,y - r,y+r,end:false)
}
#let add(x,y,r:16) = cell(x - r,y - r,2*r,2*r,"+",n:25,b:true)
#let band(x,y,w,s) = cell(x,y,w,30,s,n:18,b:true,k:1.15)
#let head(x,y,s,side:center) = lab(x,y,s,b:true,n:20,side:side)
#let tag(x,y,s) = lab(x,y,s,b:true,n:19,side:left)
#let index(i) = str(i).clusters().map(j => ("₀","₁","₂","₃","₄","₅","₆","₇","₈","₉").at(int(j))).join("")
