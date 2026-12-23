#import "../plate.typ": *
#sheet(277, {
  let colors = (luma(15%), luma(43%), luma(73%), white)
  for (k,base) in (46,510).enumerate() {
    let x = base + 32
    head(x+154,15,if k == 0 {"Column round"} else {"Diagonal round"})
    for r in range(4) {
      let y = 38 + r*48
      lab(x - 25,y+24,("a","b","c","d").at(r),i:true,n:22)
      for j in range(4) {
        let q = calc.rem(j+4 - k*r,4)
        let l = x + j*77
        let text-color = if q < 2 {white} else {black}
        area(l,y,77,48,f:colors.at(q))
        lab(l+31,y+24,"x"+index(4*r+j),n:24,i:true,c:text-color)
        lab(l+61,y+14,"Q"+str(q),n:15,c:text-color,b:true)
      }
    }
    let example = if k == 0 {"QR₀ (x₀, x₄, x₈, x₁₂)"} else {"QR₀ (x₀, x₅, x₁₀, x₁₅)"}
    lab(x+154,256,example,n:20,c:ctl,b:true)
  }
  h(404,500,134,k:2,z:11)
  lab(452,112,"Next round",n:17)
})
