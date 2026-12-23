#import "../plate.typ": *
#sheet(658,{
  let gray = luma(92%)
  for (i,bits) in ("129:112", "111:84", "83:56", "55:28", "27:0").enumerate() {
    let x = 98 + 176*i
    cell(x - 88,5,176,55,none,f:if i == 0 {gray} else {white})
    lab(x,22,"D"+index(4 - i)+"  ["+bits+"]",b:true,n:18)
    lab(x,44,if i == 0 {"10 bit 0 + 18 bit"} else {"28 bit"},n:16)
    v(x,60,83,k:2)
  }
  at(0,0,polygon(xy((12,83)),xy((888,83)),xy((810,124)),xy((90,124)),fill:white,stroke:ink+1.4pt))
  head(450,103,"MUX 5:1     ·     Mỗi chu kỳ chọn một chữ số từ D₄ đến D₀")
  v(450,124,145,k:2)
  reg(286,145,328,38,"Chữ số 28 bit",n:19,b:true)
  v(450,185,202,end:false,k:2)
  h(78,822,202,end:false,k:2)
  for i in range(7) {
    let x = 78 + i*124
    let g = 6 - i
    joint(x,202)
    v(x,202,253,k:1.8)
    lab(x+9,221,"["+str(4*g+3)+":"+str(4*g)+"]",side:left,n:15)
    cell(x - 54,253,108,58,none,f:gray)
    lab(x,271,"Bank "+str(g),b:true,n:18)
    lab(x,294,"32 × 134 bit",n:16)
    v(x,311,340,k:2)
    cell(x - 54,340,108,36,if g == 0 {"Giữ nguyên"} else {"≪ "+str(4*g)},n:17)
    v(x,376,405,k:2)
  }
  lab(14,164,[Chọn $r$ hoặc $r^2 mod p$],side:left,n:17)
  path(((14,180),(14,239),(792,239)),d:true,end:false)
  for i in range(7) {
    let x = 48 + i*124
    joint(x,239,r:2.6)
    v(x,239,253,d:true,z:6)
  }
  cell(12,405,876,62,none,f:gray)
  head(450,424,"Cây CSA 158 bit    ·    7 → 5 → 4 → 3 → 2")
  lab(450,449,"Hai hàng tổng và nhớ",n:17)
  for (i,bits) in ("157:130","129:104","103:78","77:52","51:26","25:0").enumerate() {
    let x = 85 + 146*i
    for dx in (-18,18) { v(x+dx,467,496,k:1.8) }
    cell(x - 64,496,128,40,if i == 0 {"+  28 bit"} else {"+  26 bit"},b:true,n:18)
    v(x,536,563,k:2)
    reg(x - 64,563,128,38,"["+bits+"]",n:17)
    if i > 0 {
      path(((x - 64,516),(x - 73,516),(x - 73,618)),k:1.5)
      let w = (6 - i)*26
      reg(x - 128,618,110,34,[Nhớ $2^#w$],n:16,f:gray)
    }
  }
  lab(18,635,"Trọng số",side:left,n:17,b:true)
})
