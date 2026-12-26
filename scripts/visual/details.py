"""Collect detail and dashboard captures for offline inspection."""
import argparse
from pathlib import Path
from shutil import copyfile

from PIL import Image, ImageStat

parser = argparse.ArgumentParser()
parser.add_argument("captures", type=Path)
parser.add_argument("destination", type=Path)
args = parser.parse_args()
styles = ["liquid", "classic", "aqua", "platinum", "paper", "graphite", "sequoia"]
images = args.destination / "截图"
images.mkdir(exist_ok=True, parents=True)
files = [f"{s}.png" for s in styles] + ["sequoia-dark.png"]
files += [f"workspace-{key}.png" for key in ["general", "location", "icons", "about"]]
files += [f"studio-{key}.png" for key in ["940", "830", "models", "routes", "desktop"]]
for name in files:
    source = args.captures / name
    with Image.open(source) as im:
        if ImageStat.Stat(im.convert("L")).stddev[0] < 8:
            raise ValueError(f"Empty screenshot: {name}")
    copyfile(source, images / name)
html = """<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Claude Code 管家 · 交互外观</title>
<style>
body{background:#f6f5f1;color:#242524;font:15px/1.6 system-ui;margin:32px auto;padding:0 4vw;max-width:1150px}
header,nav,main{display:flex;gap:8px;flex-wrap:wrap}header{justify-content:space-between;align-items:center;border-top:2px solid;padding:12px 0}
h1{font-size:26px;margin:0}a{color:#655134}nav{padding:6px 0}button{cursor:pointer;border:1px solid #cdc9c1;background:transparent;border-radius:7px;font:inherit;padding:5px 14px;color:inherit}
button[aria-pressed=true]{background:#273a36;color:white;border-color:#273a36}main{margin:20px 0;gap:16px}
figure{flex:1 1 360px;margin:0}img{width:100%;border-radius:12px;display:block}figcaption{color:#554e43;margin:0 0 8px}
p{color:#69635a}button:focus-visible{outline:3px solid #ad6636}
</style>
<header><h1>Claude Code 管家 · 点开以后</h1><a href="七套外观.html">查看主面板对照 →</a></header>
<nav aria-label="预设" id="styles"></nav><nav aria-label="查看区域" id="views"></nav>
<main></main><p>以下界面均使用本地示例数据。使用左右方向键切换外观。弹窗与操作栏由独立测试窗口并排展示，实际使用时按需打开。</p>
<script>
const names=['液态玻璃','经典黑底','水晶','白金','纸张','石墨','红杉'];
const keys=['liquid','classic','aqua','platinum','paper','graphite','sequoia'];
const views=['弹窗与操作栏','App 设置','工坊场景'];
let style=5,view=0;
function display(){
 let key=keys[style],root=document.querySelector('main'); root.replaceChildren();
 function add(file,title){
  const fig=document.createElement('figure'),im=new Image(),cap=document.createElement('figcaption');
  im.src='截图/'+file+'.png';im.alt=title;cap.textContent=title;fig.append(cap,im);root.append(fig);
 }
 if(view===0){
  add(key,names[style]+' · 导入、桌面确认、模型与线路菜单');
  if(style===6)add(key+'-dark','红杉 · 深色模式');
 }else if(view===1){
  for(const [file,name] of [['general','通用'],['location','显示位置'],['icons','应用图标'],['about','关于']])add('workspace-'+file,name);
 }else{
  for(const [file,name] of [['940','主面板'],['830','小窗口'],['models','模型选择'],['routes','线路右键菜单'],['desktop','桌面操作确认']])add('studio-'+file,'水晶 · '+name);
 }
 document.querySelector('#styles').style.display=view===0?'flex':'none';
 for(const [id,n] of [['styles',style],['views',view]])document.querySelectorAll('#'+id+' button').forEach((b,i)=>b.setAttribute('aria-pressed',i===n));
}
for(const [id,list] of [['styles',names],['views',views]])list.forEach((name,i)=>{
 const b=document.createElement('button'); b.textContent=name;
 b.onclick=()=>{if(id==='styles')style=i;else view=i;display()};document.getElementById(id).append(b);
});
document.addEventListener('keydown',e=>{if(view===0&&['ArrowLeft','ArrowRight'].includes(e.key)){
 style=(style+(e.key==='ArrowRight'?1:6))%7;display()}});
display();
</script></html>"""
(args.destination / "交互外观.html").write_text(html, encoding="utf-8")
print(f"Verified {len(files)} detail captures")
