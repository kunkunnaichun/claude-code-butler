"""Build the three alternate macOS icons. Run with Python 3 and Pillow on macOS."""
from pathlib import Path
from tempfile import TemporaryDirectory
from subprocess import run
from zipfile import ZipFile, ZIP_DEFLATED
from PIL import Image, ImageDraw, ImageFilter

root = Path(__file__).resolve().parent / "Clawd-Icons"
root.mkdir(exist_ok=True)
gold, light, dark = '#ffbc35', '#fff099', '#bd5416'
def render(style, size):
    sky = Image.new('RGB',(1024,1024))
    d = ImageDraw.Draw(sky)
    colors = {'Christmas':((12,36,53),(21,85,90)),'2027':((25,18,65),(73,48,122)), 'Spring':((78,9,29),(161,27,32)), 'Classic':((12,36,53),(21,85,90))}
    a,b=colors[style]
    for y in range(1024):
        t=(y-100)/824
        d.line((0,y,1024,y),fill=tuple(int(x+(z-x)*t) for x,z in zip(a,b)))
    d.rounded_rectangle((102,102,921,921),182,outline={'Christmas':'#41636c','Classic':'#41636c','2027':'#695498','Spring':'#c94639'}[style],width=4)
    mask=Image.new('L',sky.size)
    ImageDraw.Draw(mask).rounded_rectangle((100,100,923,923),184,fill=255)
    shadow=Image.new('L',sky.size)
    shadow.paste(mask,(0,13))
    im=Image.new('RGBA',sky.size,(0,8,16,0))
    im.putalpha(shadow.filter(ImageFilter.GaussianBlur(14)).point(lambda x:x*.32))
    im.paste(sky,mask=mask)
    d=ImageDraw.Draw(im)
    u,top,cx={
        'Christmas':(32,466,512),
        '2027':(32,446,512),
        'Spring':(30,398,414),
        'Classic':(36,322,512),
    }[style]
    hat_scale=1
    def box(x,y,w,h,c):
        d.rectangle((round(cx+x*u),round(top+y*u*hat_scale),round(cx+(x+w)*u)-1,round(top+(y+h)*u*hat_scale)-1),fill=c)
    def band(y,w,h,c):box(-w/2,y,w,h,c)
    orange='#e66f4d'
    band(0,12,8.45,orange)
    band(4.22,16,2.11,orange)
    for x in (-5,-3,2,4):box(x,8.43,1,2.13,orange)
    if style=='Spring':
        for x in (-3.5,3.5):
            box(x-.65,2.25,1.3,.85,'#210d14')
            for dx in (-1.35,.65):
                box(x+dx,2.95,.7,1,'#210d14')
    else:
        for x in (-4,3):box(x,2.11,1,2.11,'#110601')
    stars={
        'Classic':[],
        'Christmas':[(-9,-5),(9.5,-7.5),(-9,7),(10,7)],
        '2027':[(-9.6,-5),(9.7,-6),(-9.4,7.5),(9.7,7)],
        'Spring':[(-8,-4),(11,-4.5),(-7.7,10),(14,3)],
    }
    dots={
        'Classic':[],
        'Christmas':[(-5,-9.5),(6,-10),(-10,1),(10,2),(-2,11.5),(6,10.5),(9,-1)],
        '2027':[(-11,1),(10,2),(-2,11.5),(6,10.5),(8,-2),(-9,-1)],
        'Spring':[(-9,1),(9,1),(-3,13),(6,-7),(14,-1),(2,12.5)],
    }
    if size>=64:
        for x,y in stars[style]:
            box(x-.25,y-.75,.5,1.5,light)
            box(x-.75,y-.25,1.5,.5,light)
    if size>=128:
        for x,y in dots[style]:
            box(x,y,.44,.44,{'Christmas':'#93c5c2','Spring':gold,'2027':'#b29cff'}[style])
    if style=='2027':
        hat_scale=.94
        for sign in (-1,1):
            for x,y,w,h in [(4.5,-1.5,1,1.5),(5.5,-1,1,2),(6.5,0,.5,2)]:
                box(x if sign==1 else -x-w,y,w,h,'#ba7bff')
            box(3.5*sign-.35,-3.5,.7,2.25,gold)
        band(-2,10,.7,'#fff1b0')
        band(-1.3,11,1.3,'#e59923')
        band(-1.3,9,.65,gold)
        digits={'2':['111','001','111','100','111'],'0':['111','101','101','101','111'],'7':['111','001','010','010','010']}
        for offset,color in [(.36,'#bb5826'),(0,'#ffe468')]:
            for i,num in enumerate('2027'):
                for j,row in enumerate(digits[num]):
                    for k,p in enumerate(row):
                        if p=='1':box(-7.5+4*i+k,-8.8+j+offset,1,1,light if j==0 and not offset else color)
    if style=='Christmas':
        hat_scale=1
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
                if k!=' ':box(i-7,j-9,1,1,dict(r='#ec343e',h='#ff6555',d='#b51c35',w='#fff9e9',s='#eae4d6')[k])
    if style=='Spring':
        # Let the far claw rest on the sheep's forelock.
        box(8,4.22,1.65,2.11,orange)
        layer=Image.new('RGBA',im.size)
        wool=ImageDraw.Draw(layer)
        def patch(x,y,w,h,color):
            x,y=730+x*15,588+y*16
            wool.rectangle((x,y,x+w*15-1,y+h*16-1),fill=color)
        cream,shade,face,ink='#fff9e9','#ffdbab','#ffcf95','#452334'
        # Curled fleece extending from the right edge.
        for x,y,w,h in [(5,11,20,7),(8,8,15,13),(12,7,4,3),(17,6,4,3),(20,8,5,3)]:
            patch(x,y,w,h,cream)
        for x,y,w,h in [(-5,0,4,2),(0,1,4,2),(-6,1,6,3),(-6,2,14,10),(-7,5,16,5),(-5,10,12,4),(-4,13,10,2),(-2,15,6,1)]:
            patch(x,y,w,h,cream)
        for sign in (-1,1):
            def side(x,y,w,h,c):
                patch(1+x if sign==1 else 1-x-w,y,w,h,c)
            side(5.5,8.5,5,2,'#9e4532')
            side(6.5,9.5,3,2,'#f88e71')
            for j,line in enumerate([' ggg ','ggllg','ggoog','goggo','ggggo',' ooo ']):
                for i,c in enumerate(line):
                    if c!=' ':side(5.5+i,3.5+j,1,1,{'g':'#ffa633','o':'#a74420','l':'#ffe87b'}[c])
        patch(-4,6,10,7,face)
        patch(-5,8,12,4,face)
        patch(-3,13,8,1,face)
        patch(-1,6,3,1,cream)
        for x in (-3,3):
            patch(x,8,2,2,ink)
            patch(x,8,.65,.65,'#fffdf5')
        for x in (-4,4):patch(x,10,2,1,'#ff847a')
        patch(.5,10,1,.8,ink)
        for x in (-.5,1.5):patch(x,11,1,.7,ink)
        patch(.5,11.7,1,.6,ink)
        from PIL import ImageChops
        layer.putalpha(ImageChops.multiply(layer.getchannel('A'),mask))
        im.alpha_composite(layer)
        hat_scale=.8
        # Six-panel melon cap, gilt seams, red silk knot and jade clasp.
        band(-9,1,2,gold)
        band(-10,2,2,'#fd4035')
        band(-9.5,3,1,'#fa3530')
        box(-.75,-9.75,.75,.75,'#ffad67')
        band(-8,2,.75,light)
        for j,(width,seam) in enumerate([(5,1),(8,1.5),(10,2),(11,2.5),(12,2.75)]):
            y=-7.25+j
            band(y,width,1,'#ff9738')
            band(y,width-1,1,'#ed2128')
            band(y,2*seam,1,'#ff4732')
            for x in (-seam,seam):box(x-.19,y,.38,1,'#ff9d39')
        band(-3,13,3,'#103c43')
        band(-3,13,.5,gold)
        band(-.5,13,.5,gold)
        for x in (-5,-3.5,3.5,5):
            box(x-.25,-1.75,.5,.5,gold)
        band(-3.5,2.5,4,dark)
        band(-2.75,4,2.5,dark)
        band(-3.5,2,3.5,light)
        band(-2.75,3.5,2,gold)
        band(-2.75,2,2,'#008878')
        box(-.75,-2.5,.75,.75,'#94ffca')
    return im.resize((size,size),Image.Resampling.LANCZOS)

sheet=Image.new('RGB',(1600,400),'#f6f2ed')
with TemporaryDirectory() as tmp:
    for i,style in enumerate(('Christmas','2027','Spring','Classic')):
        name='Clawd-'+style
        folder=Path(tmp)/(name+'.iconset')
        folder.mkdir()
        for edge in (16,32,128,256,512):
            for scale in (1,2):
                icon=render(style,edge*scale)
                icon.save(folder/f"icon_{edge}x{edge}{'@2x' if scale==2 else ''}.png")
        icon.save(root/(name+'.png'))
        run(['iconutil','-c','icns',str(folder),'-o',str(root/(name+'.icns'))],check=True)
        thumb=render(style,400)
        sheet.paste(thumb,(400*i,0),thumb)
sheet.save(root/'Preview.png')
with ZipFile(root.with_suffix('.zip'),'w',ZIP_DEFLATED) as archive:
    for file in sorted(root.iterdir()):
        if file.suffix in ('.png','.icns'): archive.write(file,root.name+'/'+file.name)
