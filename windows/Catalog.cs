using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Web;
using System.Web.Script.Serialization;

namespace AnimatedPointer {
    public sealed class Art {
        public string id, title, tag, source, page, terms;
        public int n, ms;
        public bool words;
    }
    public sealed class Slot {
        public string n, name, win, purpose, pick, desc, anchor, altAnchor;
        public string[] options;
        public int[] hot, now;
        public double[] box;
        public Dictionary<string,double[]> fits;
    }
    public sealed class Family {
        public string role, title;
        public Art[] items;
        public Slot[] steps;
        internal Dictionary<string,Art> byId;
        public string DefaultStyle { get {return role=="bear" ? "bear":"orange";} }
        public bool Good(string id) { return id=="-" || (id!=null && byId.ContainsKey(id)); }
        public bool HasStyle(string s) {return s==DefaultStyle || (role=="lulu" && s=="candy");}
        public Profile Initial() {return new Profile {style=DefaultStyle, size=95, picks=steps.Select(s=>s.pick).ToArray()};}
        public Profile Clean(Profile p) {
            var result=Initial(); if(p==null)return result;
            if(HasStyle(p.style))result.style=p.style;
            if(p.size>=32 && p.size<=128)result.size=p.size;
            if(p.picks!=null && (p.picks.Length==12 || p.picks.Length==steps.Length))for(int i=0;i<p.picks.Length;i++) if(Good(p.picks[i]))result.picks[i]=p.picks[i];
            return result;
        }
    }
    public sealed class Profile {
        public string style; public int size; public string[] picks;
        public Profile Copy(){return new Profile{style=style,size=size,picks=(string[])picks.Clone()};}
        public string Caption {get {return style=="bear"?"Windows 原指针":style=="orange"?"小橘叶":"棒棒糖";}}
        public int Count {get{return picks.Count(x=>x!="-");}}
        public string Fingerprint { get{return style+"/"+size+"/"+string.Join(",",picks);} }
        public string Tip(Slot s) {return style=="candy"&&!string.IsNullOrEmpty(s.altAnchor)?s.altAnchor:s.anchor;}
        public string Link(Family f) {return Catalog.Web+f.role+"/?set="+string.Join(",",picks)+(f.role=="lulu"?"&style="+style:"")+"&px="+size;}
        public string Text(Family f) {
            var b=new StringBuilder(f.title+" · "+Caption+" · 鼠标指针审核清单\r\n");
            for(int i=0;i<f.steps.Length;i++){var s=f.steps[i];var k=picks[i];b.AppendLine(s.n+" "+s.name+"　"+(k=="-"?"保留原样":k+" "+f.byId[k].title));}
            b.AppendLine("其余 2 项保留 Windows 原指针。");b.AppendLine("预览尺寸 "+size+" 页面像素。");b.AppendLine(Link(f));return b.ToString();
        }
    }
    public sealed class Preferences {
        public string current="bear";
        public Profile bear,lulu;
        public Profile Active {get {return current=="lulu"?lulu:bear;}}
        public void Set(string role, Profile p) {current=role;if(role=="bear")bear=p;else lulu=p;}
    }
    public sealed class Catalog:IDisposable {
        public const int StateCount=15;
        public const string Web="https://iamdrivenbymywonderfullife.github.io/something/";
        public static readonly string Home=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"BearLuluPointers");
        public static readonly string PrefPath=Path.Combine(Home,"choices.json");
        public static readonly JavaScriptSerializer Json=new JavaScriptSerializer();
        readonly ZipArchive archive;
        public Dictionary<string,Family> Groups;
        public Catalog(){
            archive=new ZipArchive(Assembly.GetExecutingAssembly().GetManifestResourceStream("assets.zip"),ZipArchiveMode.Read);
            Groups=Json.Deserialize<Dictionary<string,Family>>(Encoding.UTF8.GetString(Read("library.json")));
            foreach(var g in Groups.Values){
                if(g.steps.Length!=StateCount||g.steps.Select(s=>s.win).Distinct().Count()!=StateCount||g.steps.Any(s=>!Native.Ids.ContainsKey(s.win)))throw new InvalidDataException("状态数据不完整。");
                g.byId=g.items.ToDictionary(a=>a.id);
                if(g.steps.Any(s=>!g.byId.ContainsKey(s.pick)))throw new InvalidDataException("初始选图不完整。");
            }
        }
        public byte[] Read(string key){
            lock(archive){var e=archive.GetEntry(key);if(e==null)throw new InvalidDataException("缺少内嵌素材 "+key);
                using(var input=e.Open())using(var mem=new MemoryStream((int)e.Length)){input.CopyTo(mem);return mem.ToArray();}}
        }
        public Preferences Load(bool clean){
            Preferences cfg=null;
            try{if(!clean&&File.Exists(PrefPath)&&new FileInfo(PrefPath).Length<32768)cfg=Json.Deserialize<Preferences>(File.ReadAllText(PrefPath));}catch(Exception){}
            if(cfg==null)cfg=new Preferences();cfg.current=cfg.current=="lulu"?"lulu":"bear";
            cfg.bear=Groups["bear"].Clean(cfg.bear);cfg.lulu=Groups["lulu"].Clean(cfg.lulu);return cfg;
        }
        public static bool Save(Preferences p){
            try {
                Directory.CreateDirectory(Home);string temp=PrefPath+".new";
                File.WriteAllText(temp,Json.Serialize(new{p.current,bear=new{p.bear.style,p.bear.picks,p.bear.size},lulu=new{p.lulu.style,p.lulu.picks,p.lulu.size}}),new UTF8Encoding(false));
                if(File.Exists(PrefPath))File.Replace(temp,PrefPath,null);else File.Move(temp,PrefPath);return true;
            }catch(Exception){return false;}
        }
        public Profile Import(string text,out Family family){
            if(string.IsNullOrWhiteSpace(text)||text.Length>32768)throw new FormatException("请粘贴网页中的方案链接或完整的 15 项清单或旧版 12 项清单。");
            string src=text.Trim();var m=Regex.Match(src,@"https?://[^\s]+",RegexOptions.IgnoreCase);Profile result;
            if(m.Success){
                Uri u;if(!Uri.TryCreate(m.Value,UriKind.Absolute,out u))throw new FormatException("链接格式不正确。");
                var args=HttpUtility.ParseQueryString(u.Query);var raw=args["set"];
                if(string.IsNullOrEmpty(raw))throw new FormatException("请到网页的「分享导出」复制方案链接。普通首页链接不含选图信息。");
                var role=u.AbsolutePath.Contains("/lulu/")?"lulu":u.AbsolutePath.Contains("/bear/")?"bear":null;
                if(role==null)throw new FormatException("未找到所属套装。");family=Groups[role];result=family.Initial();
                result.picks=raw.ToUpperInvariant().Split(',');if(!string.IsNullOrEmpty(args["style"]))result.style=args["style"];
                if(result.picks.Length==12)result.picks=result.picks.Concat(family.steps.Skip(12).Select(s=>s.pick)).ToArray();
                int px;if(args["px"]!=null){if(!int.TryParse(args["px"],out px))throw new FormatException("尺寸无效。");result.size=px;}
            }else{
                family=Groups[src.Contains("水豚噜噜")||Regex.IsMatch(src,@"\bL\d{3}\b")?"lulu":"bear"];result=family.Initial();
                if(src.Contains("棒棒糖"))result.style="candy";
                var found=new HashSet<int>();
                foreach(string line in src.Split('\n')){
                    var entry=Regex.Match(line.Trim(),@"^(0[1-9]|1[0-5])\s+.*?\s+([BL]\d{3}|保留原样)(?:\s|$)" );
                    if(!entry.Success){
                        if(Regex.IsMatch(line.Trim(),@"^\d{2}(?:\s|$)"))throw new FormatException("清单中的状态或动图编号无效。");
                        continue;
                    }
                    int k=int.Parse(entry.Groups[1].Value)-1;if(!found.Add(k))throw new FormatException("清单有重复状态。");
                    string item=entry.Groups[2].Value;result.picks[k]=item=="保留原样"?"-":item;
                }
                if(found.Count!=family.steps.Length&&!found.SetEquals(Enumerable.Range(0,12)))
                    throw new FormatException("请粘贴完整的 15 项清单或旧版 12 项清单。");
                var sz=Regex.Match(src,@"预览尺寸\s*(\d{1,3})");if(sz.Success)result.size=int.Parse(sz.Groups[1].Value);
            }
            if(result.picks.Length!=family.steps.Length||!result.picks.All(family.Good)||!family.HasStyle(result.style)||result.size<32||result.size>128)throw new FormatException("请检查角色、15 个动图编号和尺寸。两套角色不能混用。");
            return result;
        }
        public void Dispose(){archive.Dispose();}
    }
}
