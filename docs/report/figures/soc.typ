#import "plate.typ": *
// Filled bus arrows distinguish grouped transfers from single control signals.
#let bus(x,u,y,both:false,wide:false,vertical:false) = {
  let a = if wide {7} else {4.5}
  let b = a + 5
  let d = if u > x {1} else {-1}
  let l = if both {x+13*d} else {x}
  let r = u - 13*d
  let pts = ((l,-a),(r,-a),(r,-b),(u,0),(r,b),(r,a),(l,a))
  if both { pts += ((l,b),(x,0),(l,-b)) }
  at(0,0,polygon(..pts.map(p => xy(if vertical {(y+p.at(1),p.first())} else {(p.first(),y+p.at(1))})),fill:if wide {rose} else {blue},stroke:ink+1.3pt))
}
// Keep processor, interconnect, taps and peripheral on the same axes for both SoCs.
#let system(kv) = sheet(421,{
  let val(a,b) = if kv {a} else {b}
  area(5,5,221,410,k:1.4)
  area(237,5,658,410,k:1.4)
  cell(5,5,221,36,val("Zynq UltraScale+ PS","Cyclone V HPS"),n:19,b:true,f:gray)
  cell(237,5,658,36,val("Programmable logic     ·     pl_clk0 = 250 MHz","FPGA fabric     ·     50 MHz → PLL → 100 MHz"),n:19,b:true,f:gray)
  area(22,65,181,99,f:blue,raised:true);head(112.5,86,val("4 × Cortex-A53","2 × Cortex-A9"))
  lab(112.5,115,"Linux",n:18);lab(112.5,141,val("UIO","/dev/mem"),n:18)
  bus(164,264,112,both:true,vertical:true);lab(124,205,"Memory",side:left,n:17);lab(124,226,"controller",side:left,n:17)
  area(22,264,181,125,f:rose,raised:true)
  head(112.5,286,val("DDR4","DDR3"));lab(112.5,318,"Reserved: 2 MiB")
  lab(112.5,345,val("0x800000000","0x3FE00000"),n:17)
  lab(112.5,372,"Uncached buffer",i:true,n:17)
  area(475,54,406,345,d:true,k:1.2,c:muted,f:white)
  head(678,75,val("aead_axi_wrapper","aead_avalon_wrapper"))
  // CSR and DMA attach to different processor ports. Key bypasses the DMA.
  area(495,100,199,75,f:blue,raised:true)
  lab(594.5,120,val("aead_axi_regs","aead_avalon_regs"),b:true,n:18)
  lab(594.5,149,val("0xA0000000","0xFF200000"),n:17)
  area(495,267,199,114,f:rose,raised:true)
  lab(594.5,287,val("aead_axi_dma","aead_avalon_dma"),b:true,n:18)
  lab(594.5,315,"48 B descriptor",n:17)
  lab(594.5,339,val("≤ 256 beats / burst","≤ 16 beats / burst"),n:17)
  lab(594.5,363,val("64-bit address","32 × 128-bit FIFO"),n:17)
  for (x,a,b,s) in ((521,175,267,"Start"),(644,267,175,"Status, tag")) {
    v(x,a,b,k:1.6);area(x - 40,208,80,25,f:white,c:none);lab(x,220,s,n:17)
  }
  area(749,100,114,281,f:white,k:1.6,raised:true)
  head(806,134,"aead_top")
  cell(761,173,90,40,"ChaCha20",n:17,f:blue)
  v(806,213,233)
  lab(806,244,"XOR / MUX",n:16)
  v(806,255,275)
  cell(761,275,90,40,"Poly1305",n:17,f:rose)
  if kv {
    lab(704,250,"Streaming",n:17,b:true)
    for y in (318,371) { lab(721,y,"128 bit",n:15) }
  } else { lab(806,346,"128 bits",n:17,i:true) }
  bus(694,749,140);lab(721,123,"Key",n:16,c:muted)
  bus(694,749,300,wide:true);lab(721,281,"In",n:16)
  bus(749,694,352,wide:true);lab(721,333,"Out",n:16)
  // Processor interconnect and observation points.
  area(209,86,78,30,c:none);lab(248,101,val("HPM0","LWH2F"),n:17,b:true)
  bus(203,293,124,both:true)
  area(293,89,134,70,raised:true);lab(360,111,val("SmartConnect","Interconnect"),n:18,b:true)
  lab(360,138,val("AXI4 → Lite","AXI → Avalon"),n:17)
  bus(427,495,124,both:true);lab(451,104,"32 bits",n:16)
  area(262,187,187,75,f:peach,raised:true)
  lab(355,206,val("System ILA","SignalTap II"),b:true,n:19)
  lab(355,228,val("4,096 samples","4,096 × 217 bits"),n:17)
  lab(355,249,val("AXI + Lite reads","CSR + DMA probes"),n:16)
  joint(463,129,c:ctl);path(((463,129),(463,206),(449,206)),c:ctl,d:true)
  area(211,294,72,28,c:none)
  if kv {
    area(210,313,108,28,c:none)
    lab(264,327,"HP0 · AXI4",n:18,b:true)
    bus(203,495,300,wide:true)
    bus(495,203,352,wide:true)
    lab(350,280,"Read · 128 bit",n:17)
    lab(350,374,"Write · 128 bit",n:17)
    for (x,t) in ((424,293),(440,345)) { joint(x,t,c:ctl);v(x,t,262,c:ctl,d:true,z:7) }
  } else {
    area(211,338,72,25,c:none);bus(203,292,329,both:true,wide:true);lab(248,308,"F2H",n:18,b:true);lab(248,350,"AXI3",n:17)
    area(292,291,115,77);lab(349,315,"AXI3 bridge",n:17,b:true);lab(349,344,"128 bits",n:17)
    bus(407,495,314,wide:true);bus(495,407,352,wide:true)
    lab(454,296,"Read",n:15);lab(451,372,"Write",n:16)
    for (x,t) in ((416,307),(426,345)) {joint(x,t,c:ctl);v(x,t,262,c:ctl,d:true,z:7)}
    lab(391,391,"Avalon-MM",n:17,i:true)
  }
})
