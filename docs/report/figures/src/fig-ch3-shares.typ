#import "../plate.typ": *
// Normalize within a resource and device only; top-level glue belongs in Other.
#sheet(290,{
  let rows = (("LUT",2702,1532,4670),("FF",1528,1943,3974),("ALM",2441.0,1031.2,3851.9),("FF",1887,2073,4524))
  let bar(x,y,w,ht,j) = {
    area(x,y,w,ht,f:if j==1 {luma(72%)} else {white})
    if j==2 {
      for t in range(7,calc.floor(w+ht),step:7) {
        let a = calc.max(0,t - ht)
        let b = calc.min(w,t)
        rule(x+a,y+t - a,x+b,y+t - b,k:1.1)
      }
    }
  }
  for (j,name) in ("Poly1305","ChaCha20","Other").enumerate() {
    let x = 225+185*j
    bar(x,8,34,18,j); lab(x+45,17,name,n:18,side:left,b:true)
  }
  for i in range(5) {
    let x = 208+168*i
    rule(x,46,x,252,d:true)
    lab(x,272,str(25*i)+"%",n:17)
  }
  for (i,r) in rows.enumerate() {
    let (s,m,q,total) = r
    let y = 50+47*i+if i>1 {17} else {0}
    lab(185,y+18,s,n:18,b:true,side:right)
    for (j,n) in (m,q,total - m - q).enumerate() {
      let x = 208+672*(0,m,m+q).at(j)/total
      let w = 672*n/total
      bar(x,y,w,36,j)
      if j==2 {area(x+w/2 - 23,y+7,46,22,c:none)}
      lab(x+w/2,y+18,str(calc.round(100*n/total,digits:1))+"%",n:17,c:black)
    }
  }
  for (y,t,s) in ((92,"KV260","SoC core"),(203,"DE10-S","SoC core")) {
    lab(62,y - 13,t,n:19,b:true); lab(62,y+12,s,n:17,i:true)
    path(((136,y - 40),(127,y - 40),(127,y+40),(136,y+40)),end:false,c:muted,k:1.1)
  }
  rule(5,143,895,143,c:muted)
})
