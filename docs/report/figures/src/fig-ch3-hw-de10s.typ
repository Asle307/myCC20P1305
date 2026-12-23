#import "../plate.typ": *
// Probe widths reflect the stored SignalTap configuration, not the external bus width.
#sheet(205,{
  head(8,17,"SignalTap II",side:left)
  lab(894,17,"Expected events   /   RFC 8439 §2.8.2   /   encryption",side:right,i:true,n:18)
  rule(5,36,895,36,c:muted)
  area(7,78,138,94,f:blue);lab(76,100,"Trigger",b:true);lab(76,128,"o_start",n:17)
  path(((31,155),(73,155),(73,143),(117,143)),end:false,c:ctl,k:1.8)
  h(145,176,125)
  area(176,55,412,141)
  for (x,w,s) in ((176,128,"Command"),(304,145,"addr [20:4]"),(449,139,"burstcount")) {cell(x,55,w,36,s,b:true,f:gray)}
  for (k,s,d,n) in ((0,"Descriptor","0x00000","3"),(1,"Read","0x00100","9"),(2,"Write","0x10000","8")) {
    let y = 91+35*k
    cell(176,y,128,35,s,f:(blue,rose,peach).at(k));cell(304,y,145,35,d,n:17);cell(449,y,139,35,n)
  }
  path(((588,178),(613,178),(613,125),(638,125)))
  area(638,55,255,141)
  cell(638,55,255,36,"Final write acceptance",b:true,f:peach)
  lab(766,111,"write & !waitrequest",n:18)
  lab(766,142,"byteenable = 0x0003",n:18)
  lab(766,174,"writedata [15:0] = 0x1661",n:17)
})
