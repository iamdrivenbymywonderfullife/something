using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Media.Imaging;
using PixelFormat=System.Drawing.Imaging.PixelFormat;

namespace AnimatedPointer {
    // Opaque to user input: all clips are read only from the embedded, build-time verified archive.
    sealed class DeltaClip : IDisposable {
        readonly BinaryReader input; readonly int[] palette, pixels;
        public readonly int Width,Height,Count;
        public int Duration {get;private set;}
        int pos;
        public DeltaClip(byte[] raw){
            input=new BinaryReader(new MemoryStream(raw,false));Width=input.ReadUInt16();Height=input.ReadUInt16();Count=input.ReadUInt16();int colors=input.ReadUInt16();
            if(Width<1||Height<1||Width>1024||Height>1024||Count<1||Count>512||colors>256)throw new InvalidDataException("动图尺寸异常。");
            palette=new int[colors];for(int j=0;j<colors;j++)palette[j]=input.ReadInt32();pixels=new int[Width*Height];
        }
        public void Next(Bitmap target){
            if(++pos>Count)throw new EndOfStreamException();Duration=input.ReadUInt16();int x=input.ReadUInt16(),y=input.ReadUInt16(),w=input.ReadUInt16(),h=input.ReadUInt16();
            if(w<=0||h<=0||x+w>Width||y+h>Height||Duration==0)throw new InvalidDataException("动图帧数据异常。");
            if(palette.Length!=0){
                byte[] a=input.ReadBytes(w*h);int k=0;
                for(int j=y;j<y+h;j++)for(int i=j*Width+x,end=i+w;i<end;i++)pixels[i]=palette[a[k++]];
            }else{
                byte[] a=input.ReadBytes(w*h*4);
                for(int j=0;j<h;j++)Buffer.BlockCopy(a,j*w*4,pixels,((j+y)*Width+x)*4,w*4);
            }
            var b=target.LockBits(new Rectangle(0,0,Width,Height),ImageLockMode.WriteOnly,PixelFormat.Format32bppArgb);
            try{Marshal.Copy(pixels,0,b.Scan0,pixels.Length);}finally{target.UnlockBits(b);}
        }
        public void Dispose(){input.Dispose();}
    }
    sealed class Motion {
        public readonly BitmapSource[] Frames;public readonly int[] Ends;
        public Motion(List<BitmapSource> frames,List<int> durations){Frames=frames.ToArray();Ends=durations.ToArray();for(int i=1;i<Ends.Length;i++)Ends[i]+=Ends[i-1];}
        public BitmapSource At(long ms){if(Frames.Length==1)return Frames[0];int t=(int)(ms%Ends[Ends.Length-1]);int i=Array.BinarySearch(Ends,t+1);return Frames[i<0?~i:i];}
    }
    sealed class Placement {
        public int X,Y; public Rectangle Art,Tip;
        static int Unit(double d){return (int)Math.Round(d,MidpointRounding.AwayFromZero);}
        static Rectangle Contain(int width,int height,double x,double y,double w,double h,double f){
            double scale=Math.Min(w*f/width,h*f/height);int ww=Math.Max(1,Unit(width*scale)),hh=Math.Max(1,Unit(height*scale));
            return new Rectangle(Unit((x+w/2)*f-ww/2.0),Unit((y+h/2)*f-hh/2.0),ww,hh);
        }
        public static Placement For(Slot slot,Profile draft,string id,int side,int width,int height){
            // The 48-unit reference contains the pointer. Only the sticker grows at larger sizes.
            var p=new Placement();int size=draft.size;double ratio=Math.Min(1,48.0/size),f=side/48.0,tipScale=f*ratio;
            var box=slot.box;p.X=Math.Max(0,Math.Min(side-1,Unit(slot.hot[0]*tipScale)));p.Y=Math.Max(0,Math.Min(side-1,Unit(slot.hot[1]*tipScale)));
            p.Tip=new Rectangle(Unit(box[0]*tipScale),Unit(box[1]*tipScale),Math.Max(1,Unit(box[2]*tipScale)),Math.Max(1,Unit(box[3]*tipScale)));
            double[] fit;
            if(id==slot.pick){
                // Use the next smaller collision-tested pose envelope between calibrated steps.
                int key=size>=128?128:size>=95?96:size>=80?80:size>=64?64:48;
                fit=slot.fits[key.ToString()];
            }else{
                double reserve=27*ratio;
                fit=height>width?new[]{reserve,1.0,47-reserve,46.0}:new[]{1.0,reserve,46.0,47-reserve};
            }
            p.Art=Contain(width,height,fit[0],fit[1],fit[2],fit[3],f);return p;
        }
    }
    sealed class Render {
        readonly Catalog catalog;
        public Render(Catalog c){catalog=c;}
        static Bitmap New(int x,int y){return new Bitmap(x,y,PixelFormat.Format32bppArgb);}
        public static BitmapSource FromPng(byte[] bytes){
            var b=new BitmapImage();using(var ms=new MemoryStream(bytes,false)){b.BeginInit();b.CacheOption=BitmapCacheOption.OnLoad;b.StreamSource=ms;b.EndInit();}b.Freeze();return b;
        }
        static BitmapSource Image(byte[] raw,int size){var b=BitmapSource.Create(size,size,96,96,System.Windows.Media.PixelFormats.Bgra32,null,raw,size*4);b.Freeze();return b;}
        static Graphics Painter(Bitmap canvas){
            var g=Graphics.FromImage(canvas);g.SmoothingMode=SmoothingMode.HighQuality;g.InterpolationMode=InterpolationMode.HighQualityBicubic;g.PixelOffsetMode=PixelOffsetMode.Half;g.CompositingQuality=CompositingQuality.HighQuality;return g;
        }
        static byte[] ReadPixels(Bitmap bmp){int n=bmp.Width;var raw=new byte[n*n*4];var bits=bmp.LockBits(new Rectangle(0,0,n,n),ImageLockMode.ReadOnly,PixelFormat.Format32bppArgb);
            try{Marshal.Copy(bits.Scan0,raw,0,raw.Length);}finally{bmp.UnlockBits(bits);}return raw;
        }
        static void Draw(Graphics g,Bitmap source,Rectangle target){g.DrawImage(source,target,0,0,source.Width,source.Height,GraphicsUnit.Pixel);}
        Bitmap Marker(Profile p,Slot s,Placement layout,int side){
            var overlay=New(side,side);
            using(var mem=new MemoryStream(catalog.Read("tips/"+p.style+"/"+s.n),false))using(var bmp=new Bitmap(mem))using(var pen=Painter(overlay)){
                if(p.style=="bear"&&(s.win=="IBeam"||s.win=="Crosshair")){
                    using(var white=new ImageAttributes()){
                        var matrix=new ColorMatrix();matrix.Matrix40=matrix.Matrix41=matrix.Matrix42=1;white.SetColorMatrix(matrix);
                        int e=Math.Max(1,(int)Math.Round((double)side/p.size*.75));
                        foreach(var v in new[]{new Point(0,e),new Point(0,-e),new Point(e,0),new Point(-e,0)}){
                            var r=layout.Tip;r.Offset(v);pen.DrawImage(bmp,r,0,0,bmp.Width,bmp.Height,GraphicsUnit.Pixel,white);
                        }
                    }
                }
                Draw(pen,bmp,layout.Tip);
            }
            return overlay;
        }
        // One composition path for the WPF stage, the local preview cursor and the exported ANI.
        Placement RenderClip(string id,Profile p,Slot s,int side,bool poster,Action<byte[],int> emit){
            using(var clip=new DeltaClip(catalog.Read("art/"+id)))using(var src=New(clip.Width,clip.Height))using(var dst=New(side,side)){
                Placement layout=s==null?new Placement():Placement.For(s,p,id,side,clip.Width,clip.Height);
                if(s==null){double scale=(double)(side-2)/Math.Max(clip.Width,clip.Height);int w=(int)Math.Round(scale*clip.Width),h=(int)Math.Round(scale*clip.Height);layout.Art=new Rectangle((side-w)/2,(side-h)/2,w,h);}
                using(Bitmap layer=s==null?null:Marker(p,s,layout,side))using(Graphics g=Painter(dst)){
                    for(int j=0;j<(poster?1:clip.Count);j++){
                        clip.Next(src);g.Clear(Color.Transparent);Draw(g,src,layout.Art);if(layer!=null)g.DrawImageUnscaled(layer,0,0);g.Flush();
                        emit(ReadPixels(dst),clip.Duration);
                    }
                }
                return layout;
            }
        }
        public Motion Display(string id,Profile p,Slot s,int side,bool poster){
            var frames=new List<BitmapSource>();var times=new List<int>();
            if(id=="-"){frames.Add(FromPng(catalog.Read("before/"+s.win)));times.Add(1000);}
            else RenderClip(id,p,s,side,poster,(raw,ms)=>{frames.Add(Image(raw,side));times.Add(ms);});
            return new Motion(frames,times);
        }
        public NativeFile Compile(Family family,Profile p,int index,int side){
            var s=family.steps[index];string id=p.picks[index];if(id=="-")throw new InvalidOperationException("此状态保留原指针。");
            if(side<32||side>256)throw new ArgumentOutOfRangeException("side");
            using(var clip=new DeltaClip(catalog.Read("art/"+id))){
                var layout=Placement.For(s,p,id,side,clip.Width,clip.Height);
                var output=new AniWriter(side,layout.X,layout.Y,clip.Count);
                RenderClip(id,p,s,side,false,output.Append);
                return new NativeFile{Slot=s,Id=id,Side=side,X=layout.X,Y=layout.Y,Count=clip.Count,Data=output.Complete()};
            }
        }
    }
}
