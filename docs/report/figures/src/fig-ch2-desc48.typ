#import "../plate.typ": *
#sheet(330,{
  tag(4,16,"(a)"); head(52,16,"Reserved DDR window",side:left)
  lab(894,16,"Byte offsets from base D",side:right,i:true)
  let a = (12,192,536,888)
  for (i,l) in a.enumerate() {
    lab(l,52,("0x000000","0x001000","0x100000","0x200000").at(i),n:16,side:if i==0 {left} else if i==3 {right} else {center})
    v(l,65,74,end:false,k:1.1)
  }
  for (i,s) in ("Header page","Source: AAD ‖ pad ‖ payload","Destination: payload").enumerate() {
    let x = a.at(i)
    let w = a.at(i+1) - x
    area(x,74,w,56,f:(blue,rose,peach).at(i))
    lab(x+w/2,91,s,b:true); lab(x+w/2,116,("4 KiB","1,020 KiB","1,024 KiB").at(i),n:17)
  }
  path(((108,130),(108,157),(134,157)),c:ctl,d:true)
  tag(4,157,"(b)");head(148,158,"Descriptor: D + 0x00 … D + 0x2F",side:left)
  lab(890,158,"flags[0] = decrypt",n:16,side:right,c:ctl)
  let x = 154
  let w = 46
  lab(57,195,"Beat",side:left,b:true)
  for j in range(16) { lab(x+(j+0.5)*w,195,str(j),b:true,n:17) }
  for i in range(3) {
    let y = 213+36*i
    lab(24,y+18,str(i),n:18,b:true)
    lab(100,y+18,"+0x"+str(i)+"0",n:16)
    for (k,l,s,f) in (
      ((0,4,"aad_len",blue),(4,4,"msg_len",rose),(8,4,"flags",peach),(12,4,"reserved",gray)),
      ((0,12,"nonce  [95:0]",white),(12,4,"reserved",gray)),
      ((0,16,"expected_tag  [127:0]",lilac),)
    ).at(i) {cell(x+k*w,y,l*w,36,s,n:17,f:f)}
  }
})
