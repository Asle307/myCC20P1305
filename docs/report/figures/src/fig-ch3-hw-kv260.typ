#import "../plate.typ": *
// Expected protocol events, not a measurement or a cycle-accurate trace.
#sheet(214,{
  head(8,17,"System ILA",side:left)
  lab(894,17,"Expected events   /   RFC 8439 §2.8.2   /   encryption",side:right,i:true,n:18)
  rule(5,36,895,36,c:muted)
  area(7,91,151,78,f:blue)
  lab(82,110,"AR trigger",b:true);lab(82,135,"ARADDR = D",n:17);lab(82,156,"ARLEN = 2",n:17)
  h(158,190,130);area(190,91,139,78)
  lab(259.5,110,"Descriptor",b:true);lab(259.5,135,"3 R beats",n:17);lab(259.5,156,"RLAST on 3",n:17)
  h(329,352,130,end:false);joint(352,130)
  for (j,y,s,t) in ((0,84,"ARLEN = 8","9 R beats"),(1,175,"AWLEN = 7","8 W beats")) {
    path(((352,130),(352,y),(379,y)))
    area(379,y - 29,140,58,f:if j==0 {rose} else {peach})
    lab(449,y - 11,s,n:17,b:true);lab(449,y+12,t,n:17)
  }
  h(519,553,84);h(519,553,175)
  cell(553,55,171,58,"RLAST on 9",n:18)
  area(553,146,171,58);lab(638.5,164,"WSTRB = 0x0003",n:17);lab(638.5,187,"B response",n:17)
  for y in (84,175) {path(((724,y),(746,y),(746,130)),end:false)}
  joint(746,130);h(746,767,130)
  area(767,91,126,78,f:gray)
  lab(830,110,"Lite read",b:true);lab(830,135,"STATUS",n:17);lab(830,156,"0x06",n:16)
})
