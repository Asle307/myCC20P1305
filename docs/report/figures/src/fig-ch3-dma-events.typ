#import "../plate.typ": *
// Three independent time windows from the included AXI simulation captures.
#sheet(374,{
  let axis(x0,x1,y,t0,t1,step) = {
    h(x0 - 10,x1+21,y,c:muted,z:7)
    for t in range(t0,t1+1,step:step) {
      let x = x0 + (x1 - x0)*(t - t0)/(t1 - t0)
      v(x,y - 5,y+5,end:false,k:1.1)
    }
  }
  let flag(x,y,s,top:true,c:ctl) = {
    let u = if top {-1} else {1}
    v(x,y,y+u*20,c:c,k:1.3,end:false)
    joint(x,y,c:c,r:4.2)
    lab(x,y+u*34,s,n:17,b:true,c:c)
  }
  tag(4,17,"(a)");head(50,17,"Descriptor read",side:left)
  lab(884,17,"Time (ns)",side:right,i:true,n:18)
  let xa(t) = 156+(t - 498)*16.6
  axis(xa(498),xa(538),75,498,538,4)
  for (t,s) in ((506,"R₀"),(514,"R₁"),(526,"R₂ / RLAST")) {
    flag(xa(t),75,s);lab(xa(t),94,str(t),n:17)
  }
  lab(91,76,"R fire",side:right,b:true)
  rule(5,120,895,120,d:true)
  tag(4,143,"(b)");head(50,143,"Final transfer",side:left)
  let xb(t) = 156+(t - 998)*6.38
  axis(xb(998),xb(1102),201,998,1102,4)
  for (t,s,c) in ((1002,"W / WLAST",acc),(1026,"B response",ctl),(1098,"DONE + AUTH_OK",acc)) {
    flag(xb(t),201,s,c:c);lab(xb(t),220,str(t),n:17)
  }
  lab(91,202,"Write",side:right,b:true)
  rule(5,246,895,246,d:true)
  tag(4,268,"(c)");head(50,268,"Abort while stalled",side:left)
  let xc(t) = 156+(t - 23686)*1.66
  axis(xc(23686),xc(24086),325,23686,24086,20)
  lab(88,325,"Drain",side:right,b:true)
  area(xc(23686),313,xc(23718) - xc(23686),24,f:peach,k:1)
  path(((xc(23686),313),(xc(23686),301),(112,301)),end:false,c:hot)
  lab(106,301,"CLEAR",side:right,b:true,c:hot,n:17)
  path(((xc(23718),313),(xc(23718),297),(254,297)),end:false,c:hot)
  lab(263,297,"Held beat accepted",side:left,n:17,b:true,c:hot)
  lab(149,349,"23686",side:right,n:17);lab(216,349,"23718",side:left,n:17)
  flag(xc(24086),325,"DONE + ERR",c:hot);lab(xc(24086),349,"24086",n:17)
  h(218,808,325,k:1.8,c:hot,z:9);lab(513,348,"Zero strobes on remaining writes",n:18)
})
