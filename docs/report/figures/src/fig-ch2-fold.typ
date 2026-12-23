#import "../plate.typ": *
#sheet(744,{
  let gray = luma(92%)
  tag(8,15,"(a)  Tích lũy từng chữ số")
  for (x,title,note) in ((160,"Tích chữ số","158 bit và 5 bit nhớ"),(440,"Tổng hồi tiếp","Bằng 0 ở bước D₄"),(720,"Số hạng cộng","Chỉ cộng ở bước D₀")) {
    cell(x - 128,44,256,58,none)
    lab(x,62,title,b:true,n:19)
    lab(x,85,note,n:17)
    v(x,102,126,k:2)
  }
  cell(32,126,256,42,[Fold phần cao $times 5$],n:18,f:gray)
  cell(312,126,256,42,"Dịch trái 28 bit và fold",n:18,f:gray)
  cell(592,126,256,42,[$M_k$ hoặc $A dot r^2$],n:18,f:gray)
  for x in (160,440,720) { v(x,168,190,k:2) }
  cell(32,190,816,42,"Cây CSA 132 bit    ·    7 số hạng → 2 hàng tổng và nhớ",b:true,n:19)
  reg(30,312,820,90,none)
  rule(30,354,850,354)
  for (i,bits) in ("131:102","101:78","77:52","51:26","25:0").enumerate() {
    let x = 112 + 164*i
    for dx in (-16,16) { v(x+dx,232,254,k:1.8) }
    cell(x - 72,254,144,36,"+  "+("30","24","26","26","26").at(i)+" bit",b:true,n:18)
    v(x,290,312,k:2)
    lab(x,331,"["+bits+"]",n:17)
    if i > 0 { rule(x - 82,312,x - 82,354) }
    if i > 0 {
      path(((x - 72,272),(x - 82,272),(x - 82,312)),k:1.5)
      let w = (102,78,52,26).at(i - 1)
      lab(x,378,[$c_(#(4 - i))$  ·  $2^#w$],n:17)
      rule(x - 82,354,x - 82,402)
    }
  }
  lab(112,378,"Bit nhớ",n:17,b:true)
  path(((850,357),(875,357),(875,17),(440,17),(440,44)),k:2)
  lab(662,32,"Hồi tiếp tổng và bit nhớ",n:16,i:true)
  rule(8,419,892,419,k:1.2)
  tag(8,441,"(b)  Fold phần tràn sau bước D₀")
  for (x,title,expr,stored,action) in (
    (224,"Phần cao  [129:32]",[Cộng các bit nhớ $c_3$, $c_2$, $c_1$],"98 bit cao","Giữ nguyên hoặc cộng 1"),
    (676,"Phần thấp  [31:0]",[Cộng $c_0$ tại bit 26 và $5 times$ hai bit tràn],"32 bit thấp","Giữ nguyên hoặc cộng 5"),
  ) {
    cell(x - 208,466,416,60,none)
    lab(x,484,title,n:19,b:true)
    lab(x,508,expr,n:17)
    v(x,526,548,k:2)
    reg(x - 208,548,416,38,stored+", bit nhớ và cờ dự báo",n:17,f:gray)
    v(x,588,639,k:2)
    cell(x - 208,639,416,38,action,n:18,b:true)
    v(x,677,700,k:2)
  }
  path(((355,588),(355,614),(545,614),(545,639)),d:true)
  path(((580,588),(580,603),(320,603),(320,639)),d:true)
  lab(304,616,"Cờ",side:right,n:16)
  lab(596,616,"Cờ",side:left,n:16)
  reg(16,700,868,38,"Kết quả 130 bit",b:true,n:19,f:gray)
})
