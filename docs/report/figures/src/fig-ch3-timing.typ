#import "../plate.typ": *
// First setup path in each timing.rpt. All bars use the same linear time scale.
#sheet(246,{
  let rows = (("KV260",1.329,2.335,"3.664"),("XC7VX485T",0.223,4.471,"4.694"),("XC7V2000T",0.223,4.393,"4.616"),("KV260 + ILA",1.335,2.474,"3.809"))
  let x(t) = 175 + 110*t
  head(9,16,"Target",side:left)
  for (i,s) in ("Logic","Routing").enumerate() {
    area(222+134*i,7,30,17,f:(solid,rose).at(i))
    lab(262+134*i,16,s,side:left,n:18)
  }
  lab(722,16,"Delay (ns)",side:right,i:true)
  head(775,16,"Logic");head(858,16,"Route")
  for i in range(6) {
    rule(x(i),35,x(i),215,d:i>0)
    lab(x(i),232,str(i),n:17)
  }
  for (i,r) in rows.enumerate() {
    let (target,l,t,total) = r
    let y = 40+42*i+if i==3 {13} else {0}
    assert(calc.abs(l+t - float(total)) < 0.00001)
    lab(152,y+15,target,side:right,b:true)
    area(x(0),y,l*110,30,f:solid);area(x(l),y,t*110,30,f:rose)
    area(x(l+t)+4,y+2,51,26,c:none)
    lab(x(l+t)+9,y+15,total,n:17,side:left,b:true)
    lab(775,y+15,str(l),n:17);lab(858,y+15,str(t),n:17)
  }
  rule(7,166,894,166,d:true)
})
