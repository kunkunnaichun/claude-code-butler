from PIL import Image, ImageDraw, ImageFont
from pathlib import Path
import sys

out=Path(sys.argv[1])
version=sys.argv[2]
w,h=680,460
im=Image.new("RGB",(w*2,h*2),"#fff8ee")
d=ImageDraw.Draw(im)
ink="#183c42"
muted="#44595b"
coral="#d65a39"
def rect(x,y,a,b,c,r=0):
    d.rounded_rectangle((x*2,y*2,a*2-1,b*2-1),r*2,fill=c)
def label(x,y,s,sz,color=ink,font="Medium",anchor="mm"):
    path="/System/Library/Fonts/STHeiti "+font+".ttc"
    if font=="latin":path="/System/Library/Fonts/Supplemental/Arial Bold.ttf"
    d.text((x*2,y*2),s,font=ImageFont.truetype(path,sz*2),anchor=anchor,fill=color)
def star(x,y,c):
    rect(x-2,y-7,x+2,y+7,c)
    rect(x-7,y-2,x+7,y+2,c)
for i in range(360):
    t=i/360
    rect(0,i,w,i+1,tuple(round(a*(1-t)+b*t) for a,b in zip((255,250,241),(250,231,212))))
# Pixel crab and the title sit above the actual draggable Finder icons.
for x,y,a,b,c in [(2,0,14,8,coral),(0,4,16,6,coral),(4,2,5,4,ink),(11,2,12,4,ink)] + [(i,8,i+1,10,coral) for i in (3,5,10,12)]:
    rect(40+3*x,36+3*y,40+3*a,36+3*b,c)
label(102,50,"Claude Code 管家",23,ink,"Medium","lm")
label(639,50,"v"+version+"    /    Apple Silicon",13,muted,"latin","rm")
rect(40,87,640,88,"#e7d3bd")
label(340,123,"把左侧的管家拖到右侧「应用程序」",19)
for x in (166,514):
    for r,c in [(78,"#f3ddc5"),(76,"#fff9ef")]:
        d.ellipse(((x-r)*2,(223-r)*2,(x+r)*2,(223+r)*2),fill=c)
for x,y,c in [(65,193,"#ef9e64"),(251,267,"#eda26b"),(420,180,"#e9a56a"),(610,254,"#da8963")]:
    star(x,y,c)
for x in [282,296,310]:rect(x,219,x+7,226,"#f2ad83")
rect(324,219,390,226,coral)
for i in range(4):
    for sign in (-1,1):
        x,y=379-7*i,219+sign*7*(i+1)
        rect(x,y,x+9,y+7,coral)
rect(0,356,680,h,ink)
label(340,385,"复制完成后，从「应用程序」打开管家，再推出安装盘。",15,"#fff6e7")
label(340,414,"此版本尚未通过 Apple 公证。如提示无法验证，请先核对下载来源。",13,"#cbe2de","Light")
label(340,436,"确认可信后，查看「系统设置 → 隐私与安全性」中的打开选项。",13,"#cbe2de","Light")
im.save(out/"Install@2x.png",dpi=(144,144))
im.resize((w,h),Image.Resampling.LANCZOS).save(out/"Install.png",dpi=(72,72))
