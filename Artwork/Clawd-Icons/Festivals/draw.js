// node draw.js  (Node 18+, ImageMagick 6)
const fs=require('fs'),run=require('child_process').execFileSync
const names=['Valentine','Lantern','Laba','WanderingEarth3']
const pal={o:'e66f4c',k:'190800',w:'fff9df',y:'fff396',g:'ffb12d',a:'de6519',r:'ec2944',d:'a20e39',p:'ff7795',h:'ffc7bd',b:'2574bc',c:'6cedff',t:'0f485a',l:'bddffe',m:'7e3152',s:'f9d59b',u:'493059'}
const rgb=v=>(pal[v]||v).match(/../g).map(x=>parseInt(x,16))
function chunk(tag,data){let head=Buffer.alloc(8);head.write(tag);head.writeUInt32BE(data.length+8,4);return Buffer.concat([head,data])}
for(let [i,name] of names.entries()){
let grid=Array(4096)
function box(x,y,w,h,v){for(let j=y;j<y+h;j++)for(let z=x;z<x+w;z++)grid[64*j+z]=rgb(v)}
function art(x,y,str,n=1){str.split('/').forEach((row,j)=>[...row].forEach((v,z)=>{if(v!='.')box(x+n*z,y+n*j,n,n,v)}))}
function star(x,y){box(x-1,y,3,1,'y');box(x,y-1,1,3,'y')}
for(let [x,y] of [[13,29],[51,24],[17,52],[47,54],[10,36],[54,35],[15,14],[50,12]])box(x,y,1,1,['p','l','c','l'][i])
let X=i==1?16:18,Y=i==3?28:27
box(X,Y,28,20,'o');box(X-5,Y+10,38,5,'o')
for(let x of [2,7,19,24])box(X+x,Y+20,2,5,'o')
for(let x of [5,21])if(i==1)art(X+x-2,Y+5,'..kkk../.kkkkk./kk...kk/kk...kk');else box(X+x,Y+5,2,5,'k')
if(!i){
art(21,10,'.rrr...rrr./rpwwr.rrrpr/rpwprrrrrrd/rppprrrrrrd/.rrrrrrrrd./..rrrrrrd../...rrrrd.../....rrd..../.....d.....',2)
for(let x of [21,39])box(x,39,4,2,'h')
art(37,41,'ssssssssssssss/swwwwwwwwwwwws/shwwwwwwwwwwhs/swhwwrwwrwwhws/swwhrrrrrrhwws/swwwhrrrrhwwws/swwhwwrrwwhwws/swhwwwwwwwwhws/shwwwwwwwwwwhs/ssssssssssssss')
star(14,21);star(49,29);art(46,16,'pp.pp/ppppp/.rrr./..r..');art(11,44,'pp.pp/ppppp/.rrr./..r..')
}
if(i==1){
for(let x of [12,43]){box(x+4,6,1,8,'g');art(x,13,'.ggggggg./..aaaaa../.rrgggrr./drgrrrgrd/drgrprgrd/drgrprgrd/drgrrrgrd/.rrgggrr./..aaaaa../.ggggggg./....y..../...ggg.../...gag.../...gag.../....a....')}
for(let j=-7;j<=7;j++){let n=Math.floor(Math.sqrt(56-j*j));box(32-n,17+j,2*n+1,1,'y')}
art(27,18,'ss..../.ss.s./..sss.')
star(24,12);star(41,23);star(12,45)
art(35,40,'......sss....../.....swwws...../..ssswwwwwsss../.swwwswwwswwws./swwwwwssswwwwws/swwwwwssswk wkws/.swwws...swwws./bbbbbbbbbbbbbbb/.lwwbwwwwwbwwl./.lbwwwbwbwwwbl./..lwbwwwwwbwl../...bbbbbbbbb.../.....lllll.....'.replace(' ',''))
}
if(i==2){
star(13,24);star(51,17);star(15,46)
art(28,9,'..wwww../.wyyyyw./wyyyyyyw/wyyyyyyw/.wyyyyw.')
for(let [y,w] of [[14,12],[16,20],[18,24],[20,28],[23,32]])box(32-w/2,y,w,28-y,'g')
for(let x of [22,28,34,40])box(x,18,2,6,'a')
box(16,23,32,5,'y');box(16,27,32,1,'s')
for(let x=18;x<48;x+=4)box(x,24,1,3,'g')
art(43,31,'.w...w/w...w./w...w./.w...w/..w..w/.w..w.')
art(35,38,'...........ggg.../..........ggg..../...ggggggggggg.../.ggmmssmrrmssmgg./gmrdswmmrdgsmmsmg/gmrdgmmssmmgrdmsg/.ggggggggggggggg./.drrrrrrrrrrrrrd./..drrgyrrrygrrd../..drrrygygyrrrd../...drrrygyrrrd.../....ddddddddd..../.....ggggggg.....')
}
if(i==3){
star(14,20);star(48,13);star(51,29)
art(13,8,'...g.../..ggg../.rrrrr./rrggrrr/rrggrrr/.rrrrr./..ggg../...g.../..ggg..')
for(let [x,y] of [[25,11],[32,7],[39,12]]){box(x,y,1,9,'c');box(x-1,y+4,3,6,'b');box(x,y+3,1,7,'w')}
art(22,15,'......cccccccc....../....ccwwwwwwwwcc..../...cwwwllllllwwwc.../..cllbbbwwlbbbbllc../.clbbllbbbbbllbbblc./.cbblllllbblllllbbc./cbbbllllbbbbllllllbc/cbbbbllbbbbbbblbbbbc/cbbbbblbbbbbbllbbblc/clbbbbbblbbbbbbbbblc/.clbbbllllbbbbbbblc./.cclbbbbllbbbbbbccc./...cccccccccccccc...')
box(17,31,30,3,'w')
for(let x of [18,34]){box(x,31,12,9,'w');box(x+1,32,10,7,x==18?'r':'b');art(x+2,33,'..hh/.hh./hh..'.replaceAll('h',x==18?'h':'c'))}
art(38,41,'...yy..ww..yy../.yywwyywwyywwy./ywwyywwwyywwwyy/yyywwyywwyyywwy/.rwwrrwwrrwwrr./.rwwrrwwrrwwrr./.rwwrrwwrrwwrr./..wwrrwwrrwwr../..wwrrwwrrwwr../..wwrrwwrrwwr../...wrrwwrrww.../...rrrrrrrrr...')
}
let [top,bot]=[['481334','a12b59'],['111439','513383'],['092d39','176056'],['080e28','1b4074']][i].map(rgb)
let raw=Buffer.alloc(1024*1024*4)
for(let j=0;j<1024;j++)for(let z=0;z<1024;z++){
let x=(z+.5)/16-32,y=(j+.5)/16-32,d=(Math.abs(x/25.6)**3.35+Math.abs(y/25.6)**3.35)**(1/3.35)*25.6
let offset=(j*1024+z)*4
let color=grid[(j>>4)*64+(z>>4)]||top.map((v,k)=>v+(bot[k]-v)*(y+26)/52)
for(let k=0;k<3;k++)raw[offset+k]=Math.min(255,color[k]+(d>25.21&&d<25.42?32:0))
raw[offset+3]=Math.min(255,Math.max(0,(25.63-d)*4096))}
let png=run('convert',['-size','1024x1024','-depth','8','rgba:-','-strip','PNG32:-'],{input:raw})
fs.writeFileSync(name+'.png',png)
let parts=['icp4','icp5','icp6','ic07','ic08','ic09','ic10'].map((tag,k)=>chunk(tag,k==6?png:run('convert',['-','-resize',String(16<<k),'-strip','PNG32:-'],{input:png})))
fs.writeFileSync(name+'.icns',chunk('icns',Buffer.concat(parts)))
}
run('convert',[...names.map(n=>n+'.png'),'-resize','384x384','+append','-background','#f6f2ed','-alpha','remove','Festivals.png'])
