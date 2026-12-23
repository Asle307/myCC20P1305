#import "plate.typ": *
// Interpret the cycle values in the original timing descriptions, including repeats.
#let wave(spec) = {
  let count = spec.signal.first().wave.len()
  let pitch = 33
  let stop = 43 + pitch*spec.signal.len()
  let step = 748/count
  let x(i) = 144+i*step
  sheet(stop+6,{
    band(5,5,131,"Cycle")
    for t in range(count) {
      band(x(t),5,step,str(t))
      rule(x(t),42,x(t),stop,d:true)
    }
    rule(892,42,892,stop,d:true)
    for (j,row) in spec.signal.enumerate() {
      let y = 43 + j*pitch + pitch/2
      lab(124,y,row.name,side:right,n:18,b:true)
      let last = none
      let data = 0
      assert(row.wave.len()==count)
      for (i,s) in row.wave.clusters().enumerate() {
        if s == "." {continue}
        let end = i+1
        while end < count and row.wave.at(end)=="." { end += 1 }
        let l = x(i)
        let u = x(end)
        if s in ("0","1") {
          let level = y + if s=="1" {-9} else {9}
          if last != none and level != last {v(l,last,level,end:false,k:1.7)}
          h(l,u,level,k:1.7,end:false)
          last = level
        } else {
          let f = ("x":gray, "3":peach, "4":blue, "5":rose).at(s)
          let pts = ((l,y),(l+6,y - 13),(u - 6,y - 13),(u,y),(u - 6,y+13),(l+6,y+13))
          at(0,0,polygon(..pts.map(xy),fill:f,stroke:ink+1.2pt))
          if s=="x" {
            for k in range(0,calc.floor((u - l - 24)/9)) {
              rule(l+8+9*k,y+11,l+20+9*k,y - 11,k:0.9)
            }
          } else {
            lab((l+u)/2,y,row.data.at(data),n:17)
            data += 1
          }
        }
      }
    }
  })
}
