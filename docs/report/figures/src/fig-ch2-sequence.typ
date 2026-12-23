#import "../plate.typ": *
#sheet(508, {
  let xs = (83,323,591,824)
  for (i,x) in xs.enumerate() {
    cell(x - 70,5,140,40,("CPU","DDR","DMA / CSR","AEAD").at(i),f:if calc.even(i) {blue} else {rose},b:true,n:20)
    rule(x,45,x,496,d:true,k:1.2)
  }
  let msg(a,b,y,s,resp:false) = {
    let x = xs.at(a)
    let u = xs.at(b)
    let c = if resp {ctl} else {ink}
    if calc.abs(a - b) > 1 { area(317,y - 25,12,21,c:none) }
    lab((x+u)/2,y - 14,s,c:c,n:17)
    h(x,u,y,c:c,k:if resp {1.25} else {1.45},d:resp,z:9)
  }
  msg(0,2,82,"Load key words (if changed)")
  msg(0,1,118,"Source + descriptor")
  msg(0,2,154,"DSB   →   CTRL = START   →   DSB")
  msg(2,1,190,"AR: descriptor, ARLEN = 2")
  msg(1,2,226,"R: three 128-bit beats",resp:true)
  msg(2,3,262,"Command")
  msg(1,2,298,"R: AAD + payload",resp:true);msg(2,3,298,"Input beats")
  msg(3,2,334,"Output beats",resp:true);msg(2,1,334,"W: payload + strobes")
  msg(1,2,370,"B: write response",resp:true);msg(3,2,370,"Tag / auth",resp:true)
  msg(0,2,408,"Poll STATUS")
  msg(2,0,444,"DONE   →   DSB   →   check error and auth",resp:true)
  msg(1,0,486,"Copy on success",resp:true)
})
