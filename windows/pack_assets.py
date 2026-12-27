# -*- coding: utf-8 -*-
"""Build the offline desktop resource from the published gallery; no network access."""
from pathlib import Path
from PIL import Image,ImageDraw,ImageSequence
import numpy as np
import argparse,io,json,struct,sys,zipfile,hashlib,math
HERE=Path(__file__).resolve().parent
BUILD=HERE/'build'
BUILD.mkdir(exist_ok=True)

def icon():
 im=Image.new('RGBA',(512,512),(0,0,0,0));d=ImageDraw.Draw(im)
 d.rounded_rectangle((7,7,505,505),116,fill='#105744');d.rounded_rectangle((19,19,493,493),108,outline='#458876',width=5)
 d.polygon([(106,82),(385,271),(259,286),(202,419)],fill='#fff5dd')
 d.polygon([(134,123),(338,258),(246,269),(205,363)],fill='#ffbf58')
 for x,y,r,col in [(360,139,67,'#ffcf73'),(359,369,46,'#c5ecdf')]:
  d.polygon([(x,y-r),(x+r*.23,y-r*.23),(x+r,y),(x+r*.23,y+r*.23),(x,y+r),(x-r*.23,y+r*.23),(x-r,y),(x-r*.23,y-r*.23)],fill=col)
 im.save(BUILD/'app.ico',sizes=[(k,k) for k in (16,20,24,32,40,48,64,128,256)])
 im.resize((128,128),Image.Resampling.LANCZOS).save(BUILD/'app.png')

def makeclip(path):
 # A set of rectangular deltas. Keep the palette, transparency and duration of every original frame.
 with Image.open(path)as im:
  assert im.format=='PNG' and im.is_animated and im.info.get('loop')==0
  width,height=im.size; indexed=im.mode=='P';pal=b''
  if indexed:
   rgb=np.asarray(im.getpalette(),np.uint8).reshape(-1,3);trans=im.info.get('transparency');a=np.full(len(rgb),255,np.uint8)
   if isinstance(trans,bytes):a[:len(trans)]=np.frombuffer(trans,dtype=np.uint8)
   elif isinstance(trans,int):a[trans]=0
   palette=np.c_[rgb[:,::-1],a].copy();pal=palette.tobytes()
  out=io.BytesIO();out.write(struct.pack('<4H',width,height,im.n_frames,len(pal)//4));out.write(pal)
  last=None;ms=0
  for j,fr in enumerate(ImageSequence.Iterator(im)):
   t=round(fr.info['duration']);ms+=t;assert 0<t<65536
   bgra=np.ascontiguousarray(np.asarray(fr.convert('RGBA'))[:,:,[2,1,0,3]])
   if indexed:
    pixels=np.array(fr);assert np.array_equal(palette[pixels],bgra),path
   else:pixels=bgra.view(np.uint32).reshape(height,width)
   x,y,r,b=0,0,width,height
   if last is not None:
    yy,xx=np.where(pixels!=last)
    if len(xx):x,y,r,b=xx.min(),yy.min(),xx.max()+1,yy.max()+1
    else:x,y,r,b=0,0,1,1
   out.write(struct.pack('<5H',t,x,y,r-x,b-y));out.write(pixels[y:b,x:r].tobytes());last=pixels
  return out.getvalue(),im.n_frames,ms

def make(site):
 import resvg_py
 meta={};count=0;frames=0;out=BUILD/'assets.zip';temp=out.with_suffix('.part')
 with zipfile.ZipFile(temp,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=6)as z:
  def add(name,data):
   k=zipfile.ZipInfo(name,date_time=(2026,1,1,0,0,0));k.compress_type=zipfile.ZIP_DEFLATED;z.writestr(k,data)
  for role in ['bear','lulu']:
   src=(site/role/'index.html').read_text('utf8').split('<script id="data" type="application/json">')[1].split('</script>')[0];data=json.loads(src)
   items=[]
   for a in data['items']:
    key=a['id'];clip,n,ms=makeclip(site/'large'/(key+'.png'));assert (n,ms)==(a['n'],a['ms']);add('art/'+key,clip);count+=1;frames+=n
    items.append({k:a[k]for k in ('id','title','n','ms','words','tag','terms','source','page')})
   steps=[]
   for s in data['steps']:
    steps.append({k:s[k]for k in ('n','name','win','purpose','pick','desc','anchor','altAnchor','options','hot','now','box','fits') if k in s})
    if role=='bear':
     add('tips/bear/'+s['n'],(site/'tips'/'bear'/(s['n']+'.png')).read_bytes());add('before/'+s['win'],(site/'before'/(s['win']+'.png')).read_bytes())
    else:
     for variant in ('orange','candy'):
      svg=(site/'tips'/variant/(s['n']+'.svg')).read_text('utf8');png=resvg_py.svg_to_bytes(svg_string=svg,skip_system_fonts=True,width=384);add('tips/'+variant+'/'+s['n'],png)
   meta[role]=dict(role=role,title=data['title'],steps=steps,items=items);print(role,len(items),len(steps),'ready',flush=True)
  add('library.json',json.dumps(meta,separators=(',',':'),ensure_ascii=False).encode())
  add('app.png',(BUILD/'app.png').read_bytes())
 assert count==201 and frames==4054
 with zipfile.ZipFile(temp)as z:assert z.testzip()is None
 temp.replace(out);print(count,frames,round(out.stat().st_size/2**20,2),'MiB',hashlib.sha256(out.read_bytes()).hexdigest()[:16])
if __name__=='__main__':
 parser=argparse.ArgumentParser();parser.add_argument('site',type=Path,nargs='?',default=HERE.parent);args=parser.parse_args();icon();make(args.site.resolve())
