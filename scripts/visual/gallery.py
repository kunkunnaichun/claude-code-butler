from pathlib import Path
from PIL import Image
from io import BytesIO
from base64 import b64encode
import json
import argparse

parser = argparse.ArgumentParser(description="Make an offline comparison of the seven built-in presets.")
parser.add_argument("captures", type=Path)
parser.add_argument("output", type=Path)
args = parser.parse_args()
src = args.captures
dst = args.output
dst.mkdir(exist_ok=True)
styles=['liquid','classic','aqua','platinum','paper','graphite','sequoia']
data={}
for i in styles:
 for c in ['terminal','desktop']:
  for b in ['mixed','dark','light']:
   key=f'{c}-{i}-{b}'
   im=Image.open(src/f'{key}.png').convert('RGB')
   im.thumbnail((1080,1140))
   out=BytesIO()
   im.save(out,'JPEG',quality=90,subsampling=0)
   data[key]='data:image/jpeg;base64,'+b64encode(out.getvalue()).decode()
html="""<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>管家 0.2.3 · 七套预设</title>
<style>
*{box-sizing:border-box}body{margin:0 auto;padding:36px 4vw;background:#eeeae3;color:#262423;max-width:1440px;font:15px/1.6 -apple-system,sans-serif}
header{border-top:3px solid;padding:16px 0;display:flex;justify-content:space-between}small{font:600 12px ui-monospace,monospace;letter-spacing:.08em;color:#944525}
h1{font-size:36px;margin:0 0 4px}p{margin:0;color:#6d655a}nav{padding:20px 0;display:flex;flex-wrap:wrap;gap:7px}button{border:1px solid #ccc4b8;border-radius:20px;padding:7px 15px;cursor:pointer;color:inherit;font:inherit;background:transparent}button.on{color:white;background:#242321;border-color:#242321}main{display:grid;grid-template-columns:1fr 1fr;gap:24px}img{width:100%;display:block;border-radius:12px}h2{font-size:15px;margin:0 0 8px}footer{display:flex;flex-wrap:wrap;align-items:center;gap:12px;margin-top:8px}footer nav{padding:10px 0}#note{margin-top:10px;color:#423a33}@media(max-width:760px){main{grid-template-columns:1fr}body{padding:18px}button{padding:5px 11px}}
</style>
<header><small>CLAUDE CODE BUTLER　/　0.2.3</small><small>DESIGN PREVIEW　·　01</small></header>
<h1>七套外观，同一组线路</h1><p>终端与桌面使用相同的模拟数据。用左右方向键切换外观。</p>
<nav id="styles"></nav><main><section><h2>终端</h2><img alt="终端面板"></section><section><h2>桌面</h2><img alt="桌面面板"></section></main>
<footer>背景<nav id="bg"></nav><p id="note"></p></footer>
<p>来自实际 SwiftUI 面板组件的测试窗口截图。红杉在深色背景下同时演示深色模式。动画、弹窗定位与实际桌面透光效果请以预览应用为准。</p>
<script>
const imgs=DATA,styles=['liquid','classic','aqua','platinum','paper','graphite','sequoia'],bg=['mixed','light','dark'];
const notes=['原版液态玻璃与折射镜头','原版紧凑黑底','AquaForge · 水晶分段控件与横纹底板','Platinum UI · 双层浮雕与灰阶控件','Pizzinu · 纸张渐变与墨色','RetroAMP · 凹入屏幕与金属按键','Stats · 原生窗口磨砂与系统强调色'];
let i=2,b=0;
function render(){document.querySelectorAll('img').forEach((im,n)=>im.src=imgs[(n?'desktop':'terminal')+'-'+styles[i]+'-'+bg[b]]);document.getElementById('note').textContent=notes[i];for(let [name,j] of [['styles',i],['bg',b]])document.querySelectorAll('#'+name+' button').forEach((el,n)=>{el.classList.toggle('on',n===j);el.setAttribute('aria-pressed',String(n===j))})}
function buttons(id,labels){labels.forEach((title,j)=>{let e=document.createElement('button');e.textContent=title;e.onclick=()=>{if(id==='styles')i=j;else b=j;render()};document.getElementById(id).append(e)})}
buttons('styles',['液态玻璃','经典黑底','水晶 Aqua','白金 Platinum','纸张 Paper','石墨 Graphite','红杉 Sequoia']);buttons('bg',['混合','浅色','深色']);document.onkeydown=e=>{if(e.key==='ArrowRight'||e.key==='ArrowLeft'){i=(i+(e.key==='ArrowRight'?1:6))%7;render()}};render();
</script></html>"""
(dst/'七套外观.html').write_text(html.replace('imgs=DATA','imgs='+json.dumps(data)))
