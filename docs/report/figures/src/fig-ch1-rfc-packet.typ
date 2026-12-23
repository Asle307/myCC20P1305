#import "../plate.typ": *
// Source: RFC 8439 §2.8.2. Compile from the repository root, or use the prebuilt PDF.
#let example = json("/dv/vectors/rfc8439.json").aead.first()
#assert(example.id == "RFC8439-2.8.2")
#let seq = example.aad + "00"*4 + example.ciphertext + "00"*14 + "0c000000000000007200000000000000"
#assert(seq.len() == 320)
#sheet(368, {
  let l = 78
  let w = 39
  let y = 39
  head(36,19,"Block"); head(799,19,"MAC input")
  for i in range(16) { lab(l+(i+0.5)*w,19,str(i),n:17,b:true) }
  for j in range(10) {
    let top = y + 32*j
    lab(36,top+16,"M"+index(j),n:20,i:true)
    for i in range(16) {
      let p = 2*(16*j+i)
      let pad = (j == 0 and i >= 12) or (j == 8 and i >= 2)
      let fill = if pad {luma(78%)} else if j == 0 {luma(16%)} else if j == 9 {if i < 8 {luma(32%)} else {luma(56%)}} else {white}
      let dark = not pad and (j == 0 or (j == 9 and i < 8))
      cell(l+i*w,top,w,32,seq.slice(p,p+2),n:19,k:0.85,f:fill,tc:if dark {white} else {black},b:j == 9 and i in (0,8))
    }
  }
  area(l,y,16*w,320,f:none,k:1.6)
  for j in (1,8,9) { h(l,l+16*w,y+32*j,end:false) }
  for (i,j) in ((12,0),(2,8),(8,9)) { v(l+i*w,y+32*j,y+32*(j+1),end:false,k:2) }
  lab(798,55,"AAD + 4 B pad",n:18)
  path(((715,78),(725,78),(725,288),(715,288)),end:false,k:1.3)
  lab(807,161,"ciphertext",b:true,n:18);lab(807,185,"bytes 0–111",n:18)
  lab(807,210,"7 × 16 B",n:18)
  lab(800,302,"2 B + 14 B pad",n:18)
  lab(800,345,"LE64(12) ‖ LE64(114)",n:17)
})
