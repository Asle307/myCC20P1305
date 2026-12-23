#import "../plate.typ": *
// Rising edges relative to the command handshake, RFC 8439 §2.8.2.
#sheet(525,{
  tag(4,17,"(a)");head(48,17,"Clock edge n",side:left)
  let x(n) = 153+5.09*n
  let track(y,s) = {
    lab(134,y,s,side:right,b:true,n:18)
    h(x(0),890,y,c:guide,k:1.1,z:7)
  }
  let mark(t,y,s,top:true,c:ink) = {
    let p = x(t)
    let dir = if top {-1} else {1}
    joint(p,y,c:c,r:4)
    v(p,y,y+dir*10,end:false,k:1.3,c:c)
    let half = if s == "Lengths" {32} else {16}
    area(p - half,y+dir*22 - 10,2*half,20,c:none)
    lab(p,y+dir*22,s,c:c,n:17,b:true)
  }
  let span(y,a,b,s,f,n:17) = cell(x(a),y - 14,x(b) - x(a),28,s,f:f,n:n,k:1.2)
  for i in (0,22,41,58,67,84,94,115,129,141) {
    lab(x(i),44,str(i),n:17,b:true)
    rule(x(i),61,x(i),311,d:true)
  }
  track(85,"Control");track(135,"CC20 seed");track(179,"KCM writes");track(223,"Multiplier");track(277,"Lane 0");track(305,"Lane 1")
  mark(0,85,"Cmd",top:false);mark(42,85,"r",c:ctl);mark(43,85,"s",top:false,c:ctl)
  mark(119,85,"Lengths",top:false);mark(138,85,"h",c:ctl);mark(141,85,"Tag",top:false,c:ctl)
  span(135,1,81,"",blue);span(135,81,94,"Hold",gray)
  span(135,94,134,"",blue)
  for (n,t) in ((1,"0"),(22,"1"),(41,"2"),(62,"3"),(94,"4"),(115,"5")) {
    let xx = x(n)
    v(xx,121,149,k:1.1,c:ctl,end:false)
    lab(xx+13,135,"c = "+t,n:17,c:ctl,b:true,side:left)
  }
  span(135,134,142,"Hold",gray,n:15)
  span(179,43,59,"r table",rose);span(179,68,84,"r² table",rose)
  span(223,58,67,"r²",peach,n:19)
  span(223,84,124,"M₂ … M₉   /   5 cycles each",rose)
  span(223,124,129,"A",peach);span(223,129,134,"B",peach)
  path(((x(58),193),(x(58),209)),c:hot,z:6)
  path(((x(67),209),(x(67),203),(x(68),203),(x(68),193)),c:hot,z:6)
  mark(44,277,"M₀",c:acc); mark(63,305,"M₁",c:acc)
  for i in range(2,10) {
    let time = 84 + 5*(i - 2)
    let y = if calc.even(i) {277} else {305}
    cell(x(time) - 18,y - 12,36,24,"M"+index(i),f:if calc.even(i) {blue} else {rose},k:1,n:16)
  }
  rule(5,335,895,335,c:muted)
  tag(4,357,"(b)");head(50,357,"Accepted blocks",side:left)
  lab(890,357,"MAC and output handshakes",side:right,i:true,n:18)
  let leftx = 147
  let w = 74
  for (k,s) in ("Block","Source","MAC edge","Output edge").enumerate() {
    let y = 383 + k*33
    lab(132,y+16.5,s,b:true,side:right,n:18)
    for (i,t) in (44,63,84,89,94,99,104,109,114,119).enumerate() {
      let name = if i==0 {"AAD"} else if i==9 {"Length"} else {"C"+index(i)}
      let out = if i in (0,9) {"–"} else {str(t+1)}
      let f = if k==0 {if calc.even(i) {blue} else {rose}} else if i in (0,9) {gray} else {white}
      cell(leftx+w*i,y,w,33,("M"+index(i),name,str(t),out).at(k),f:f,k:1,n:18,b:k==0)
    }
  }
})
