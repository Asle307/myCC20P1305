#import "../plate.typ": *
#sheet(634,{
  let g0 = luma(92%)
  let g1 = luma(80%)

  // (a) Hardware block diagram of p1305_core (matches fig-ch2-cc20-core style).
  tag(4,17,"(a)")
  head(99,17,"p1305_lanes")
  head(545,17,"Shared 4-stage pipeline  (1 block / 5 cycles)")

  area(28,38,142,194,f:white,k:1.1,d:true,c:muted)
  area(202,38,686,194,f:white,k:1.1,d:true,c:muted)

  // Two accumulator lane registers + r_sel MUX
  reg(42,85,78,46,none,f:g0)
  lab(83,100,"Lane 0",b:true,n:14)
  lab(83,117,"[129:0]",n:12)
  reg(42,149,78,46,none,f:g1)
  lab(83,164,"Lane 1",b:true,n:14)
  lab(83,181,"[129:0]",n:12)
  h(120,132,108,z:5)
  h(120,132,172,z:5)
  mux(132,76,28,128,t:"0",l:"1",n:14)
  v(146,210,199,c:ctl,d:true,z:5)
  lab(146,219,"r_sel",n:12,c:ctl,i:true)

  // Bus from lanes to shared pipeline
  h(160,216,140,k:1.8,z:6)
  tick(186,140,"130",n:12,dy:-16)
  lab(186,162,"Hₖ₋₂",n:13,i:true)

  // Stage headers inside pipeline enclosure
  lab(254,54,"Stg 1: Digit",b:true,n:12)
  lab(446,54,"Stg 2: KCM + Prod",b:true,n:12)
  lab(638,54,"Stg 3: Horner",b:true,n:12)
  lab(816,54,"Stg 4: Fold",b:true,n:12)

  // Stage 1: Digit MUX + r_x_low + r_digit_addr (reg 1)
  cell(216,106,56,68,none,f:white)
  lab(244,122,"Digit",b:true,n:13)
  lab(244,139,"MUX",b:true,n:13)
  lab(244,158,"D₄→D₀",n:11)
  joint(208,140,r:2.6)
  path(((208,140),(208,202),(216,202)),z:4.5,k:1.2)
  reg(216,186,56,32,none,f:white)
  lab(248,200,"r_x_low",n:10.5,i:true)
  path(((272,202),(280,202),(280,180),(244,180),(244,174)),z:4.5,k:1.2)
  h(272,286,140,z:5,k:1.4)
  reg(286,108,20,64,none,f:white)
  lab(296,97,"r_digit",n:11,i:true)

  // Bus 1 -> 2
  h(306,346,140,k:1.6,z:6)
  tick(326,140,"28",n:12,dy:-15)

  // Stage 2: KCM (comb. read) + Digit prod + u, uc (reg 2)
  cell(346,106,74,68,none,f:g0)
  lab(383,121,"KCM",b:true,n:14)
  lab(383,140,"7× 32×134",n:10.5)
  lab(383,159,"comb. rd",n:10.5,i:true)
  v(383,193,174,c:ctl,d:true,z:5)
  lab(383,203,"r_bank_sel",n:10.5,c:ctl,i:true)
  lab(383,217,"(0: r, 1: r²)",n:10.5,c:ctl)

  h(420,452,140,k:1.6,z:5)
  tick(436,140,"938",n:11,dy:-15)

  cell(452,106,68,68,none,f:white)
  lab(486,121,"Digit prod",b:true,n:12)
  lab(486,140,"CSA 7→2",n:10.5)
  lab(486,159,"6-seg add",n:10.5)
  h(520,530,140,z:5)
  reg(530,108,20,64,none,f:white)
  lab(540,97,"u, uc",n:11,i:true)

  // Bus 2 -> 3
  h(550,604,140,k:1.6,z:6)
  tick(577,140,"158+5c",n:11,dy:-15)

  // Stage 3: Horner MAC + r_addend_p + feedback + sum, c (reg 3)
  lab(579,80,"Mₖ / A·r²",side:right,n:11,i:true)
  h(583,605,80,z:5)
  reg(605,68,66,25,none,f:white)
  lab(643,79,"addend_p",n:10)
  v(638,93,106,z:5)
  lab(644,99,"i_last",side:left,n:10,c:ctl)

  cell(604,106,68,68,none,f:white)
  lab(638,121,"Horner",b:true,n:13)
  lab(638,140,"CSA 7→2",n:10.5)
  lab(638,159,"5-seg add",n:10.5)
  h(672,682,140,z:5)
  reg(682,108,20,64,none,f:white)
  lab(692,97,"sum, c",n:11,i:true)

  // Bus 3 -> 4 + Horner feedback
  h(702,756,140,k:1.6,z:6)
  joint(710,140,r:2.7)
  path(((710,140),(710,198),(638,198),(638,174)),z:5,k:1.4)
  lab(674,211,"≪ 28 (×5 fold)",n:10.5,i:true)
  tick(733,140,"132+4c",n:11,dy:-15)

  // Stage 4: Fold S1 + reg 4 + Fold S2 + reg 5 (o_h)
  cell(756,106,34,68,none,f:white)
  lab(773,130,"Fold",b:true,n:11.5)
  lab(773,150,"S1",n:11)
  h(790,798,140,z:4.5)
  reg(798,108,16,64,none,f:white)
  lab(806,184,"S1",n:10,i:true)
  h(814,822,140,z:4.5)
  cell(822,106,30,68,none,f:white)
  lab(837,140,"S2",b:true,n:11.5)
  h(852,860,140,z:4.5)
  reg(860,108,16,64,none,f:white)
  lab(852,186,"o_h",side:right,n:11,i:true)

  // Writeback return bus from Fold output to originating lane
  path(((868,172),(868,262),(16,262),(16,108),(42,108)),k:1.6,z:6)
  joint(16,172,r:3.0)
  h(16,42,172,k:1.6,z:6)
  tick(216,262,"130",n:11,dy:-14)
  lab(462,248,"Writeback Hₖ → nhánh nguồn (r_accept_pipe[8], cạnh 9)  ·  r² / o_h",b:true,n:12)

  rule(4,282,896,282,c:muted)

  // (b) One row per block. Each cell spans the interval between two edges.
  tag(4,306,"(b)  Lịch dùng chung bộ nhân")
  lab(892,306,"W: ghi kết quả về nhánh",side:right,i:true,n:17)
  let x(t) = 132 + 39*t
  let span(a,b,y,s,w) = {
    h(x(a)+1,x(b)-1,y,both:true,k:1.5,z:7)
    let mid = (x(a)+x(b))/2
    area(mid - w/2,y - 12,w,24,c:none)
    lab(mid,y,s,n:17,b:true)
  }
  lab(115,347,"Cạnh clock",side:right,b:true,n:17)
  for t in range(20) {
    let main = t in (0,5,9,10,14,19)
    lab(x(t),347,str(t),b:main,n:17)
    rule(x(t),362,x(t),558,d:true,c:if main {ink} else {luma(73%)},k:if main {1.4} else {0.75})
  }
  for (t,y,m,l,f) in ((0,371,"M₂","L0",g0),(5,450,"M₃","L1",g1),(10,515,"M₄","L0",g0)) {
    lab(112,y+19,m+"  ·  "+l,b:true,n:20,side:right)
    cell(x(t),y,234,38,"KCM + Horner",f:f,b:true,n:18)
    cell(x(t+6),y,78,38,"Fold",f:f,n:18)
    cell(x(t+8),y,39,38,"W",f:f,b:true,n:18)
  }
  span(0,9,429,"Độ trễ: 9 chu kỳ",137)
  path(((x(9),409),(x(9),429),(x(10),429)),k:2.2,z:9)
  joint(x(9),409)
  lab(x(10)+12,429,"1 chu kỳ dự phòng",side:left,b:true,n:17)
  lab(x(9)+14,390,[Ghi $H_2$ vào L0],side:left,n:18)
  h(x(10)-31,x(10),534,k:2)
  lab(x(10)-40,534,[Đọc lại $H_2$ từ L0],side:right,n:18)
  for t in (0,5,10) { rule(x(t),558,x(t),624,k:1.2) }
  lab(115,576,"Nhận khối",side:right,n:17,b:true)
  for t in (0,5) { span(t,t+5,576,"5 chu kỳ",82) }
  lab(115,611,"Cùng L0",side:right,n:17,b:true)
  span(0,10,611,"10 chu kỳ",99)
})
