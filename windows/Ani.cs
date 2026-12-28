using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;

namespace AnimatedPointer {
    sealed class NativeFile {
        internal Slot Slot;
        internal string Id;
        internal int Side,X,Y,Count;
        internal byte[] Data;
        internal string Name {get{return Slot.n+"-"+Slot.win+"-"+Id+".ani";}}
    }
    // Windows RIFF ACON with 32-bit CUR frames, alpha, a 1-bit AND mask and per-step jiffy timing.
    sealed class AniWriter {
        readonly int side,x,y,n,maskStride,frameSize;
        readonly MemoryStream stream;
        readonly BinaryWriter w;
        readonly int[] periods;
        readonly long ratePosition;
        int totalMs,ticks,count;
        void FourCC(string s){w.Write(Encoding.ASCII.GetBytes(s));}
        public AniWriter(int side,int x,int y,int frames){
            this.side=side;this.x=x;this.y=y;n=frames;
            maskStride=(side+31)/32*4;frameSize=22+40+(side*4+maskStride)*side;
            int framLength=4+(8+frameSize)*n;
            int length=12+44+8+n*4+8+framLength;
            stream=new MemoryStream(length);w=new BinaryWriter(stream);periods=new int[n];
            FourCC("RIFF");w.Write(length-8);FourCC("ACON");FourCC("anih");w.Write(36);
            foreach(int v in new int[]{36,n,n,0,0,0,0,6,1})w.Write(v);
            FourCC("rate");w.Write(n*4);ratePosition=stream.Position;w.Write(new byte[n*4]);
            FourCC("LIST");w.Write(framLength);FourCC("fram");
        }
        public void Append(byte[] bgra,int milliseconds){
            totalMs+=milliseconds;
            int delta=Math.Max(1,(totalMs*60+500)/1000-ticks);ticks+=delta;periods[count++]=delta;
            FourCC("icon");w.Write(frameSize);
            w.Write((ushort)0);w.Write((ushort)2);w.Write((ushort)1);
            w.Write((byte)(side==256?0:side));w.Write((byte)(side==256?0:side));w.Write((ushort)0);
            w.Write((ushort)x);w.Write((ushort)y);w.Write(frameSize-22);w.Write(22);
            w.Write(40);w.Write(side);w.Write(side*2);w.Write((ushort)1);w.Write((ushort)32);w.Write(0);w.Write(bgra.Length);
            w.Write(0);w.Write(0);w.Write(0);w.Write(0);
            byte[] mask=new byte[side*maskStride];
            for(int j=0;j<side;j++){
                int start=(side-1-j)*side*4;
                for(int i=0;i<side;i++){
                    int offset=start+i*4;
                    if(bgra[offset+3]!=0)continue;
                    bgra[offset]=bgra[offset+1]=bgra[offset+2]=0;
                    mask[j*maskStride+(i>>3)]|=(byte)(128>>(i&7));
                }
                w.Write(bgra,start,side*4);
            }
            w.Write(mask);
        }
        public byte[] Complete(){
            if(count!=n||stream.Length!=stream.Capacity)throw new InvalidDataException("光标帧数或长度异常。");
            stream.Position=48;w.Write(periods[0]);stream.Position=ratePosition;
            foreach(int t in periods)w.Write(t);w.Flush();var bytes=stream.GetBuffer();w.Dispose();return bytes;
        }
    }
    static class Exporter {
        static void Add(ZipArchive zip,string name,byte[] data){using(var s=zip.CreateEntry(name,CompressionLevel.Optimal).Open())s.Write(data,0,data.Length);}
        internal static void Save(string path,Family family,Profile draft,int pixels,Render render){
            if(draft.Count==0)throw new InvalidOperationException("请先选至少一张动图。");
            string temporary=path+"."+Guid.NewGuid().ToString("N")+".tmp";
            try {
                using(var disk=new FileStream(temporary,FileMode.CreateNew,FileAccess.Write,FileShare.None))using(var z=new ZipArchive(disk,ZipArchiveMode.Create,false,Encoding.UTF8)){
                    var list=new StringBuilder("顺序\t状态\t系统名称\t动图\t动作\t帧数\t热点 X\t热点 Y\t来源\r\n");
                    for(int i=0;i<family.steps.Length;i++){
                        Slot slot=family.steps[i];string key=draft.picks[i];if(key=="-"){list.AppendLine(slot.n+"\t"+slot.name+"\t"+slot.win+"\t保留原样");continue;}
                        var a=family.byId[key];var item=render.Compile(family,draft,i,pixels);
                        using(var handle=Native.Open(item)){Native.Verify(item,handle);}
                        Add(z,item.Name,item.Data);list.AppendLine(string.Join("\t",slot.n,slot.name,slot.win,key,a.title,item.Count.ToString(),item.X.ToString(),item.Y.ToString(),a.page));
                    }
                    var utf=new UTF8Encoding(false);
                    Add(z,"方案.txt",utf.GetBytes("\uFEFF"+draft.Text(family)));
                    Add(z,"光标与来源.tsv",utf.GetBytes("\uFEFF"+list));
                    Add(z,"说明.txt",utf.GetBytes("\uFEFF"+family.title+" · "+draft.Caption+"\r\n已导出 "+draft.Count+" 个 Windows 动态光标。界面尺寸 "+draft.size+" px，文件尺寸 "+pixels+" × "+pixels+" 像素。\r\n\r\n完整解压后，可以在 Windows 的鼠标属性 → 指针中为相应状态选择 .ani 文件。系统面板可能会按系统设置缩放，建议用动态鼠标工具应用。\r\n使用工具时，可把「方案.txt」的内容粘贴到「导入方案」以恢复选图。\r\n素材版权归原作者或权利人，使用前请确认授权范围。\r\n"));
                }
                if(File.Exists(path))File.Replace(temporary,path,null);else File.Move(temporary,path);
            }finally{if(File.Exists(temporary))File.Delete(temporary);}
        }
    }
}
