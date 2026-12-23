#import "../plate.typ": *
#sheet(510,{
  tag(4,17,"(a)");head(260,17,"Round")
  area(14,38,492,244,f:peach,k:1.1,d:true,c:muted)
  head(611,17,"Serializer");head(807,17,"Feed-forward")
  area(518,38,186,244,f:peach,k:1.1,d:true,c:muted)
  area(716,38,182,244,f:peach,k:1.1,d:true,c:muted)
  lab(88,64,"Seed [511:0]",n:18)
  v(88,80,104)
  area(34,104,112,112,f:white);lab(90,130,"Round map",b:true);lab(90,160,"Column /",n:17);lab(90,182,"diagonal",n:17)
  lab(89,246,"first, diag",n:17,c:ctl)
  v(89,233,216,c:ctl,d:true)
  h(146,186,160,end:false,k:2);tick(165,160,"512")
  v(186,92,230,end:false,k:2)
  lab(266,61,"Stage 1",b:true); lab(388,61,"Stage 2",b:true)
  for i in range(4) {
    let y = 92 + i*46
    h(186,209,y);joint(186,y,r:2.9)
    cell(209,y - 16,74,32,"QR"+index(i)+" · 1",n:17,f:white)
    h(283,295,y,z:6);reg(295,y - 16,19,32,none)
    h(314,339,y);cell(339,y - 16,74,32,"QR"+index(i)+" · 2",n:17,f:white)
    h(413,425,y,z:6);reg(425,y - 16,19,32,none)
    h(444,473,y,end:false);joint(473,y,r:2.9)
  }
  v(473,92,230,end:false,k:2)
  path(((473,230),(473,265),(26,265),(26,191),(34,191)),z:7,c:acc,k:1.8)

  joint(473,160); h(473,529,160,k:1.9);tick(489,160,"512",dy:-18)
  // The serializer selects the low words directly and stores the other 384.
  joint(529,160)
  path(((529,160),(529,133),(636,133)))
  lab(583,118,"[127:0]",n:16)
  path(((529,160),(529,187),(540,187)),z:6)
  reg(540,169,84,36,"Tail [383:0]",n:15)
  h(624,636,187,z:6)
  mux(636,106,42,108,t:"0",l:"1–3",n:15)
  lab(657,246,"lane [1:0]",n:16,c:ctl)
  v(657,233,209,c:ctl,d:true)

  tick(691,160,"128",dy:-18)
  path(((678,160),(723,160),(723,122),(866,122)),end:false,k:1.9)
  cell(730,49,160,34,"Seed slice [127:0]",f:gray,b:true,n:16)
  for i in range(4) {
    let x = 747 + 42*i
    if i < 3 { v(x+7,83,117,end:false);v(x+7,127,162) } else { v(x+7,83,162) }
    joint(x - 7,122,r:2.6);v(x - 7,122,162)
    add(x,176,r:14)
    v(x,190,220)
  }
  reg(730,220,160,38,"Data [127:0]",n:17)
  lab(810,270,"4 × 32 bits",n:16)

  path(((611,282),(611,297),(90,297),(90,282)),c:ctl,d:true)
  area(298,286,175,23,f:white,c:none);lab(386,297,"serializer_ready",c:ctl,n:17)
  rule(4,319,896,319,c:muted)
  tag(4,341,"(b)");head(51,341,"Chu kỳ hoạt động",side:left)
  let x(t) = 157 + 6*t
  for n in (0,21,40,61,80,101,120) {
    lab(x(n),368,str(n),n:17,b:true)
    rule(x(n),383,x(n),490,d:true)
  }
  lab(71,403,"Khối chẵn",b:true);lab(71,441,"Khối lẻ",b:true)
  for (t,s,f,y) in ((0,"A₀",blue,387),(21,"B₁",rose,425),(40,"A₂",blue,387),(61,"B₃",rose,425),(80,"A₄",blue,387)) {
    cell(x(t),y,240,32,s+"  ·  40 chu kỳ (20 vòng)",n:16,f:f)
  }
  cell(x(101),425,114,32,"B₅   …",n:18,f:rose)
  lab(71,481,"Khoảng cách",b:true)
  for (i,t) in (0,21,40,61,80,101).enumerate() {
    let u = if calc.even(i) {21} else {19}
    h(x(t)+3,x(t+u) - 3,481,both:true,z:7,c:ctl)
    area(x(t)+3*u - 20,469,40,24,f:white,c:none)
    lab(x(t)+3*u,481,str(u),n:18,b:true,c:ctl)
  }
})
