from PIL import Image,ImageDraw,ImageFilter
from pathlib import Path
import math,sys
base=Path(__file__).parent
out=Path(sys.argv[1])
out.mkdir(parents=True,exist_ok=True)
def render(size):
    n=1024
    mask=Image.new("L",(n,n))
    ImageDraw.Draw(mask).rounded_rectangle((100,100,923,923),radius=184,fill=255)
    shadow=Image.new('L',(n,n))
    shadow.paste(mask,(0,13))
    im=Image.new('RGBA',(n,n),(0,8,16,0))
    im.putalpha(shadow.filter(ImageFilter.GaussianBlur(14)).point(lambda x:x*.32))
    sky=Image.new('RGB',(n,n))
    d=ImageDraw.Draw(sky)
    for y in range(n):
        t=(y-100)/824
        d.line((0,y,n,y),fill=(int(12+9*t),int(36+49*t),int(53+37*t)))
    d.rounded_rectangle((102,102,921,921),radius=182,outline='#41636c',width=4)
    im.paste(sky,mask=mask)
    d=ImageDraw.Draw(im)
    u=32
    def block(x,y,w,h,c):
        x,y=round(512+x*u),round(466+y*u)
        d.rectangle((x,y,x+round(w*u)-1,y+round(h*u)-1),fill=c)
    for x,y in [(-9,-5),(9.5,-7.5),(-9,7),(10,7)]:
        if size>=64:
            block(x-.25,y-.75,.5,1.5,'#ffedc6')
            block(x-.75,y-.25,1.5,.5,'#ffedc6')
    if size>=128:
        for x,y in [(-6,-8),(5,-10),(-10,1),(10,2),(-3,11),(4,10),(9,-1),(-8,-3),(-1,-10)]:
            block(x,y,.375,.375,'#93c5c2')
    orange='#e66f4d'
    block(-6,0,12,8.45,orange)
    block(-8,4.22,16,2.11,orange)
    for x in (-5,-3,2,4): block(x,8.42,1,2.14,orange)
    for x in (-4,3): block(x,2.11,1,2.11,'#110601')
    hat=[
        '       rrrrr    ',
        '     rrhhhrrrr  ',
        '    rrhrrrrrdrr ',
        '   rrhrrrrrddrr ',
        '  rrhrrrrrrd www',
        '  rrrrrrrrrrdwww',
        ' rrrrrrrrrrrd w ',
        'wwwwwwwwwwwwww  ',
        'ssssssssssssss  ']
    for j,row in enumerate(hat):
        for i,k in enumerate(row):
            if k!=' ':block(i-7,j-9,1,1,dict(r='#ec343e',h='#ff6555',d='#b51c35',w='#fff9e9',s='#eae4d6')[k])
    return im.resize((size,size),Image.Resampling.LANCZOS)
for edge in (16,32,128,256,512):
    for scale in (1,2):
        im=render(edge*scale)
        im.save(out/('icon_%dx%d%s.png'%(edge,edge,'@2x' if scale==2 else '')))
        if edge*scale==1024:im.save(base/'Clawd-Christmas.png')
