"""Render the New Year pixel icons with Pillow and macOS iconutil."""
from pathlib import Path
from tempfile import TemporaryDirectory
from subprocess import run
from PIL import Image, ImageDraw, ImageFilter

root = Path(__file__).resolve().parent / 'Clawd-Icons'
gold, honey, cream, red, wine, jade = '#ffb425','#df6816','#fff298','#f52238','#8a1229','#00b488'

def bedding():
    """Overhead view, in 64 x 64 pixel units."""
    bed=Image.new('RGB',(64,64),'#28516a')
    d=ImageDraw.Draw(bed)
    def box(x,y,w,h,c):
        d.rectangle((x,y,x+w-1,y+h-1),fill=c)
    for x in range(6,61,5):
        box(x,5,2,54,'#356782')
    # Piped pillow with tucked corners.
    for x,y,w,h,c in [(13,15,38,22,'#183751'),(14,13,36,22,'#b0c5cc'),
                       (15,12,34,22,'#ffedcb'),(14,14,36,18,'#ffedcb'),
                       (16,13,32,2,'#fff9e8'),(15,15,2,13,'#fff9e8')]:
        box(x,y,w,h,c)
    for x in (14,46):
        box(x,12,4,2,'#ffedcb')
        box(x+1,16,2,1,'#ecd3b8')
        box(x+1,26,2,1,'#ecd3b8')
    # Original orange silhouette and two closed eyes.
    box(19,21,26,14,'#e4b095')
    box(19,20,26,18,'#e66f4d')
    for x in (22,37):
        for dx in (0,3): box(x+dx,26,2,1,'#421629')
        box(x+1,27,3,1,'#421629')
        box(x,29,5,1,'#ffb49a')
    for x,y in [(42,15),(45,7)]:
        box(x,y,4,1,'#233752' if x==42 else cream)
        box(x,y+3,4,1,'#233752' if x==42 else cream)
        for j in (1,2): box(x+3-j,y+j,1,1,'#233752' if x==42 else cream)
    # Red quilt with a gold-bound folded edge and repeating plum blossoms.
    box(9,32,46,28,'#8a1437')
    box(10,32,44,28,'#c42440')
    box(14,32,36,28,'#dd3146')
    for x in (12,50): box(x,37,2,22,'#ef5051')
    for y in (42,52):
        for x in (18,32,46):
            for dx,dy in [(-2,0),(2,0),(0,2),(0,-2)]:
                box(x+dx-1,y+dy-1,2,2,'#ff9769')
            box(x-1,y-1,2,2,cream)
    for x in (24,38):
        box(x,46,3,1,gold); box(x+1,45,1,3,gold)
    box(9,32,46,5,'#9d1e37')
    box(9,32,46,4,'#ff6961')
    box(9,32,46,1,'#ffcf85')
    box(9,35,46,1,'#ffba62')
    for x in (14,44):
        box(x,30,6,4,'#ac4130')
        box(x,29,6,4,'#e66f4d')
    return bed.resize((1024,1024),Image.Resampling.NEAREST)

def render(name):
    wealth = name == 'GodOfWealth'
    north = name == 'LittleYearNorth'
    south = name == 'LittleYearSouth'
    office = name == 'BackToWork'
    sky = Image.new('RGB',(1024,1024))
    d = ImageDraw.Draw(sky)
    a,b = ((83,6,40),(188,31,24)) if wealth else ((10,36,68),(17,114,126))
    if north: a,b=(57,14,47),(158,29,51)
    if south: a,b=(5,42,52),(12,104,88)
    if office: a,b=(23,28,61),(83,86,132)
    for y in range(1024):
        d.line((0,y,1023,y),tuple(round(v+(w-v)*(y-100)/824) for v,w in zip(a,b)))
    d.rounded_rectangle((102,102,921,921),182,outline='#cd5041' if wealth or north else '#797bad' if office else '#41969f',width=4)
    if name == 'SleepIn':
        sky=bedding()
        ImageDraw.Draw(sky).rounded_rectangle((102,102,921,921),182,outline='#54778b',width=4)
    mask=Image.new('L',sky.size)
    ImageDraw.Draw(mask).rounded_rectangle((100,100,923,923),184,fill=255)
    sh=Image.new('L',sky.size)
    sh.paste(mask,(0,13))
    im=Image.new('RGBA',sky.size,(0,8,16,0))
    im.putalpha(sh.filter(ImageFilter.GaussianBlur(14)).point(lambda x:x*.32))
    im.paste(sky,mask=mask)
    if name == 'SleepIn': return im
    d=ImageDraw.Draw(im)
    def box(x,y,w,h,c):
        d.rectangle((16*x,16*y,16*(x+w)-1,16*(y+h)-1),fill=c)
    def star(x,y,c):
        box(x-1,y,3,1,c)
        box(x,y-1,1,3,c)
    for x,y in [(14,17),(50,13),(10,29),(52,29),(13,49),(34,52)]:
        if (office and y in (17,29)) or (south and y==17): continue
        star(x,y,cream if wealth or north or south else '#a0fff2')
    for x,y in [(19,11),(45,10),(48,23),(12,24),(24,53),(50,49),(39,50)]:
        if office and x in (12,48,50): continue
        box(x,y,1,1,gold if wealth or north or south else '#afffff')
    orange='#e66f4d'
    y=27 if wealth else 24
    if office:
        box_base=box
        def box(x,y,w,h,c): box_base(x+3,y,w,h,c)
    box(16,y,24,17,orange)
    box(12,y+8,32,4,orange)
    for x in (18,22,32,36): box(x,y+17,2,4,orange)
    for x in (20,34):
        if wealth:
            box(x,y+5,2,2,'#250c18')
            for dx in (-1,2): box(x+dx,y+6,1,2,'#250c18')
        else: box(x,y+4,2,5,'#210d14')
        box(x-1,y+10,4,1,'#ffb296')
    if north or south:
        # Northern red pompom hat and steaming dumplings; southern bamboo leaves and rice cakes.
        white, peach = '#fff7dc','#ffd497'
        if north:
            box(18,18,20,5,red); box(21,15,14,4,red); box(24,13,8,3,red)
            box(26,10,4,4,white); box(25,11,6,2,white)
            box(21,18,2,4,wine); box(33,18,2,4,wine)
            box(15,21,26,3,white); box(15,23,26,1,peach)
            box(16,36,24,4,wine); box(16,36,24,3,red)
            box(19,38,4,9,red); box(19,44,4,1,gold)
        else:
            # A red paper-cut diamond with a gold spring blossom.
            for i in range(-5,6):
                r=5-abs(i)
                box(28-r,16+i,2*r+1,1,red)
            star(28,16,cream)
            for x in (26,30):
                for t in (14,18): box(x,t,1,1,gold)
            for x in (17,40):
                box(x,7,1,8,gold); box(x-2,14,5,8,red)
                box(x-3,16,7,4,red); box(x,15,1,6,'#ff8750')
                box(x-1,13,3,1,gold); box(x-1,22,3,1,gold); box(x,23,1,3,gold)
        for x in (44,49):
            for t,dx in enumerate((0,-1,0)): box(x+dx,26+t*2,1,2,white)
        if north:
            for x,t in [(40,33),(35,37),(45,37)]:
                box(x,t+2,9,3,peach); box(x+1,t+1,7,3,white)
                box(x+3,t,3,2,white)
                for j in (2,4,6): box(x+j,t+2,1,1,peach)
            box(34,42,21,2,white); box(36,44,17,2,'#6dbfea')
            box(38,46,13,2,'#2568a0'); box(40,48,9,1,white)
        else:
            for j in range(4):
                box(34+j,36+j*2,3+j,3,'#6ccb63')
                box(51-j*2,35+j*2,3+j,3,'#92da5d')
            for x,t in [(40,33),(36,38),(43,42)]:
                box(x,t,10,5,peach); box(x,t,10,3,white)
                box(x+4,t+1,2,1,red)
            box(34,46,21,2,gold); box(37,48,15,1,honey)
    elif office:
        box=box_base
        # Two stepped fountains of tears, mirrored around Clawd.
        for side in (-1,1):
            def spray(x,t,w,h,c):
                box(31+x if side==1 else 31-x-w,t,w,h,c)
            # Pool on the bottom pixel of each eye, then rise into the arc.
            for x,t,w,h in [(6,32,3,2),(8,30,3,4),(10,28,3,4),(12,26,3,4),
                            (14,25,5,4),(18,26,3,4),(20,28,2,5),(21,31,2,5),(22,36,2,2)]:
                spray(x,t,w,h,'#299bea')
            for x,t,w,h in [(6,32,4,1),(8,30,3,2),(10,28,3,2),(12,26,3,2),
                            (14,25,5,2),(18,26,2,2),(20,28,1,3),(21,31,1,3),(22,34,1,3)]:
                spray(x,t,w,h,'#80edff')
            for x,t,w,h in [(6,32,2,1),(12,26,2,1),(15,25,3,1),(21,21,2,2),
                            (14,19,1,2),(23,40,1,2),(18,34,1,2)]:
                spray(x,t,w,h,'#dcffff')
        # A centred four-in-hand knot, narrow neck and pointed blade.
        box(29,35,4,2,'#d20936')
        box(29,35,4,1,'#ff3450')
        box(30,37,2,1,'#92163a')
        box(30,38,2,2,'#ea123b')
        box(29,40,4,3,'#ea123b')
        box(30,43,2,1,'#ea123b')
        box(29,40,1,3,'#ff4350')
        box(32,40,1,3,'#bc1336')
        box(45,36,7,4,'#211933'); box(47,38,3,2,'#484879')
        box(42,40,13,9,'#552736'); box(42,40,13,4,'#b55b37')
        box(47,43,3,2,gold)
    elif wealth:
        # Winged court hat, jade clasp and a gold ingot
        for x in (10,38):
            box(x,20,8,3,honey)
            box(x,19,8,3,gold)
            box(x+1,19,5,1,cream)
        for x,t,w in [(18,19,20),(20,16,16),(23,14,10)]:
            box(x,t,w,23-t,red)
        box(26,10,4,4,gold)
        box(25,11,6,2,gold)
        box(26,11,3,2,cream)
        box(22,16,2,6,wine); box(32,16,2,6,wine)
        box(17,22,22,5,honey); box(17,22,22,4,gold); box(17,22,22,1,cream)
        box(25,21,6,6,cream); box(26,22,4,4,jade); box(26,22,2,1,'#bbfff8')
        box(35,39,19,4,honey); box(37,42,15,4,honey); box(39,45,11,3,honey)
        box(35,38,19,2,cream); box(36,40,17,2,gold); box(38,42,13,3,gold)
        box(40,45,9,2,gold); box(39,38,11,2,honey)
        box(41,35,7,4,gold); box(42,34,5,1,cream); box(41,35,2,2,cream)
        box(39,41,2,2,cream); box(41,43,2,1,cream)
    else:
        # Knotted kerchief and a bamboo broom
        box(14,18,5,4,red); box(12,15,4,5,red); box(10,21,6,2,red)
        box(16,20,24,4,'#fffcdf'); box(18,18,20,2,'#fcdec4')
        box(21,16,14,2,'#fffcdf'); box(25,14,6,2,'#fffcdf')
        box(16,21,24,2,red); box(18,20,3,4,red)
        for i in range(10):
            box(49-i,16+2*i,3,3,'#b45226'); box(49-i,16+2*i,2,2,gold)
        for i in range(5):
            box(39-i,36+3*i,6+i*2,3,honey)
            box(39-i,36+3*i,5+i*2,2,'#ffcf54')
        box(37,42,10,6,gold)
        box(36,48,12,3,gold)
        for x in (38,41,44,47): box(x,46,1,5,honey)
        box(37,39,10,3,red); box(37,39,10,1,'#ff9564')
        for x,t in [(26,47),(30,45),(31,49),(51,46),(49,52)]: box(x,t,2,1,'#96eee8')
    return im

names=('SpringCleaning','GodOfWealth','LittleYearNorth','LittleYearSouth','BackToWork','SleepIn')
sheet=Image.new('RGB',(1200,400),'#f6f2ed')
for i,name in enumerate(names):
    im=render(name)
    im.save(root/(name+'.png'))
    thumb=im.resize((400,400),Image.Resampling.LANCZOS)
    if i < 2:
        sheet.paste(thumb,(400*i,0),thumb)
        if i == 1: sheet.crop((0,0,800,400)).save(root/'NewYear.png')
    elif i < 5:
        sheet.paste(thumb,(400*(i-2),0),thumb)
    with TemporaryDirectory() as tmp:
        folder=Path(tmp)/(name+'.iconset')
        folder.mkdir()
        for e in (16,32,128,256,512):
            for scale in (1,2):
                im.resize((e*scale,)*2,Image.Resampling.LANCZOS).save(folder/f"icon_{e}x{e}{'@2x' if scale==2 else ''}.png")
        run(['iconutil','-c','icns',str(folder),'-o',str(root/(name+'.icns'))],check=True)
sheet.save(root/'LittleYear.png')
