// Source proposal only. Extraction does not establish driver trust/boot readiness.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Text.Json;
using System.Threading;

namespace IPXease.Servicing {
public sealed class DriverExtractionRequest {
    public int schemaVersion {get;set;}
    public string jobID {get;set;}
    public string nonce {get;set;}
    public Worker.FileDescription input {get;set;}
    public string format {get;set;}
    public int maximumFiles {get;set;}
    public long maximumExpandedBytes {get;set;}
    public long maximumFileBytes {get;set;}
    public int maximumCompressionRatio {get;set;}
    public long expiresAt {get;set;}
}
public sealed class ArchiveMember {
    public string relativePath;
    public long expandedBytes,compressedBytes;
    public bool directory;
    public uint crc32;
    public int attributes;
    public string extractedSHA256;
}
public sealed class ArchivePolicy {
    readonly DriverExtractionRequest request;
    readonly Dictionary<string,bool> names=new Dictionary<string,bool>(StringComparer.OrdinalIgnoreCase);
    readonly HashSet<string> directories=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    public long ExpandedBytes {get;private set;}
    public int FileCount {get;private set;}
    public ArchivePolicy(DriverExtractionRequest request) {
        this.request=request;
        Wire.Require(request!=null&&request.schemaVersion==1&&request.input!=null&&request.input.byteCount>0&&request.input.byteCount<=1024L*1024*1024&&
            request.maximumFiles>0&&request.maximumFiles<=2048&&request.maximumExpandedBytes>0&&request.maximumExpandedBytes<=4L*1024*1024*1024&&
            request.maximumFileBytes>0&&request.maximumFileBytes<=512L*1024*1024&&request.maximumCompressionRatio>0&&request.maximumCompressionRatio<=100,"Archive policy exceeds the fixed worker limits.");
    }
    public static string Name(string name,bool directory) {
        Wire.Require(!String.IsNullOrEmpty(name),"An archive entry has no name.");
        name=name.Replace('\\','/');if(directory&&name.EndsWith("/",StringComparison.Ordinal))name=name.Substring(0,name.Length-1);
        Wire.Require(name==name.Normalize(NormalizationForm.FormC),"Archive entry names must use canonical Unicode NFC; review an independently repacked archive.");
        Wire.Require(Encoding.UTF8.GetByteCount(name)<=512&&!name.StartsWith("/",StringComparison.Ordinal)&&!name.Contains(':')&&!name.Any(Char.IsControl),"An archive entry uses an absolute or unsafe path.");
        foreach(string part in name.Split('/')) {
            string prefix=part.Split('.')[0].ToUpperInvariant();
            bool device=new[]{"CON","PRN","AUX","NUL","CONIN$","CONOUT$","COM¹","COM²","COM³","LPT¹","LPT²","LPT³"}.Contains(prefix)||Enumerable.Range(1,9).Any(x=>prefix=="COM"+x||prefix=="LPT"+x);
            Wire.Require(part.Length>0&&part.Length<=255&&!part.StartsWith(".",StringComparison.Ordinal)&&!part.EndsWith(".",StringComparison.Ordinal)&&!part.EndsWith(" ",StringComparison.Ordinal)&&part.IndexOfAny(new[]{'<','>','"','|','?','*'})<0&&!device,"An archive entry contains a traversal/device/ambiguous Windows component.");
        }
        return name;
    }
    public void Add(ArchiveMember member,bool zip) {
        member.relativePath=Name(member.relativePath,member.directory);
        uint attributes=unchecked((uint)member.attributes);uint mode=(attributes>>16)&0xf000;
        Wire.Require((attributes&0x400)==0&&((attributes&0x10)==0||member.directory)&&(zip||(attributes&0x40)==0)&&(mode==0||mode==(member.directory?0x4000u:0x8000u)),"Archive symbolic/hard links or special-file attributes are unsupported.");
        Wire.Require(member.expandedBytes>=0&&member.expandedBytes<=request.maximumFileBytes,"An archive member exceeds the file limit.");
        Wire.Require(!member.directory||member.expandedBytes==0,"A directory entry carries payload data.");
        Wire.Require(!names.ContainsKey(member.relativePath),"Archive paths collide after Windows case folding.");
        Wire.Require(member.directory||!directories.Contains(member.relativePath),"A file conflicts with an archive directory.");
        string[] parts=member.relativePath.Split('/');
        for(int i=1;i<parts.Length;i++) {
            string parent=String.Join("/",parts.Take(i));bool kind;
            Wire.Require(!names.TryGetValue(parent,out kind)||kind,"An archive file is used as an ancestor directory.");directories.Add(parent);
        }
        names.Add(member.relativePath,member.directory);
        if(member.directory)directories.Add(member.relativePath);
        else {
            FileCount++;Wire.Require(FileCount<=request.maximumFiles,"The archive contains too many files.");
            Wire.Require(member.expandedBytes<=request.maximumExpandedBytes-ExpandedBytes,"The archive expanded-byte budget is exceeded.");ExpandedBytes+=member.expandedBytes;
            if(zip)Wire.Require(member.compressedBytes>=0&&member.expandedBytes<=Math.Max(1,member.compressedBytes)*(long)request.maximumCompressionRatio,"A ZIP member exceeds the compression ratio limit.");
        }
        Wire.Require(names.Count<=request.maximumFiles*2&&directories.Count<=request.maximumFiles*4&&ExpandedBytes<=request.input.byteCount*(long)request.maximumCompressionRatio,"The archive node/overall compression budget is exceeded.");
    }
    public void CheckWritten(ArchiveMember member,long written){Wire.Require(written>=0&&written<=member.expandedBytes&&written<=request.maximumFileBytes,"Streaming extraction exceeded the preflight member size.");}
}

public static class DriverSourceExtractionWorker {
    const string Root=Worker.Root,Jobs=Root+@"\jobs",State=Root+@"\state",Lease=State+@"\active-job.json";
    static string Owner {get{return WindowsIdentity.GetCurrent().User.Value;}}
    static long Now {get{return DateTimeOffset.UtcNow.ToUnixTimeSeconds();}}
    static string Job(string id){return Path.Combine(Jobs,id);}
    static string LedgerPath(string id,string nonce){return Path.Combine(State,"extraction-"+id+"."+nonce+".json");}
    static object Challenge(string id,string nonce,string hash){return new {jobID=id,nonce=nonce,manifestSHA256=hash};}
    static void Save(Ledger l){Paths.ReplacePrivate(LedgerPath(l.jobID,l.nonce),Wire.Canonical(l));}
    public static string Execute(string action,string id,string nonce,string hash) {
        id=Wire.ID(id);nonce=Wire.ID(nonce);Wire.Require(Wire.IsDigest(hash)&&OperatingSystem.IsWindows()&&Environment.Is64BitProcess,"A validated x64 Windows extraction challenge is required.");
        using(var identity=WindowsIdentity.GetCurrent())Wire.Require(new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator),"An elevated dedicated worker is required.");
        Paths.RequireDirectory(Root);Paths.RequireDirectory(Jobs);Paths.RequireDirectory(State);
        var config=Worker.ReadConfig();
        foreach(var h in new[]{config.cabinetDLLSHA256,config.setupAPIDLLSHA256,config.extractionScriptSHA256,config.extractionSourceSHA256})Wire.Require(Wire.IsDigest(h),"Enrolled extraction tool/source pins are required.");
        using(var f=Paths.OpenImmutable(Path.Combine(Root,"WindowsDriverSourceExtractionWorker.ps1"),1024*1024))Wire.Require(Paths.Hash(f)==config.extractionScriptSHA256,"The extraction script pin changed.");
        using(var f=Paths.OpenImmutable(Path.Combine(Root,"WindowsDriverSourceExtractionWorker.cs"),4*1024*1024))Wire.Require(Paths.Hash(f)==config.extractionSourceSHA256,"The extraction source pin changed.");
        using(var key=Worker.OpenKey(config)) {
            if(action=="Cancel") {
                var l=Read(id,nonce,hash);string marker=Path.Combine(Job(id),"extraction-cancel.json");
                if(!File.Exists(marker))Paths.WriteExclusive(marker,Wire.Canonical(Challenge(id,nonce,hash)));
                else using(var f=Paths.OpenImmutable(marker,1024))Wire.Require(Paths.ReadBytes(f,1024).SequenceEqual(Wire.Canonical(Challenge(id,nonce,hash))),"Extraction cancellation identity changed.");
                return Worker.Envelope(new {challenge=Challenge(id,nonce,hash),cancellationRequested=true},key);
            }
            using(var mutex=new Mutex(false,@"Global\IPXease.Servicing.Admission")) {
                bool acquired=false;try {
                    try{acquired=mutex.WaitOne(0);}catch(AbandonedMutexException){acquired=true;}
                    Wire.Require(acquired,"An owned servicing/extraction operation still occupies this worker.");
                    if(action=="Authenticate")return Authenticate(config,key,id,nonce,hash);
                    if(action=="Completion"&&Paths.IsStrictlyAbsent(Job(id)))return Absent(config,key,id,nonce,hash);
                    var l=Read(id,nonce,hash);
                    if(action=="Extract")return Extract(config,key,l);
                    if(action=="Completion")return Completion(config,key,l);
                    throw new InvalidDataException("Unknown fixed extraction action.");
                } finally{if(acquired)mutex.ReleaseMutex();}
            }
        }
    }
    static Ledger Read(string id,string nonce,string hash,bool absent=false) {
        if(!absent)Paths.RequireDirectory(Job(id));
        using(var f=Paths.OpenImmutable(LedgerPath(id,nonce),1024*1024)) {
            var l=JsonSerializer.Deserialize<Ledger>(Paths.ReadBytes(f,1024*1024));
            Wire.Require(l!=null&&l.schemaVersion==1&&l.jobID==id&&l.nonce==nonce&&l.manifestSHA256==hash&&l.ownerSID==Owner,"Extraction ledger identity/owner is not bound to this request.");return l;
        }
    }
    static Ledger NewLedger(string id,string nonce,string hash,string phase,string jobName) {
        var p=Process.GetCurrentProcess();return new Ledger{jobID=id,nonce=nonce,manifestSHA256=hash,ownerSID=Owner,ownerPID=p.Id,ownerCreationTicks=p.StartTime.ToUniversalTime().Ticks,
            kernelJobName=jobName,disposition=phase,expiresAt=Now+3600,contextSHA256=""};
    }
    static Dictionary<string,string> NativePins(WorkerConfiguration c) {
        using(var cab=new ReviewedSystemDLL("cabinet.dll",c.cabinetDLLSHA256))
        using(var setup=new ReviewedSystemDLL("setupapi.dll",c.setupAPIDLLSHA256))return new Dictionary<string,string>{{"cabinetDLLSHA256",cab.Digest},{"setupAPIDLLSHA256",setup.Digest}};
    }
    static string Authenticate(WorkerConfiguration c,RSACng key,string id,string nonce,string hash) {
        Wire.Require(Paths.IsStrictlyAbsent(Lease)&&Paths.IsStrictlyAbsent(Job(id))&&Paths.IsStrictlyAbsent(LedgerPath(id,nonce)),"An existing job or retained lease cannot be overwritten.");
        Paths.CreateDirectoryExclusive(Job(id));
        var l=NewLedger(id,nonce,hash,"authenticating","Global\\IPXease.Servicing.Extraction.Auth."+id+"."+nonce);
        Paths.WriteExclusive(LedgerPath(id,nonce),Wire.Canonical(l));Paths.WriteExclusive(Lease,Wire.Canonical(Challenge(id,nonce,hash)));
        var job=KernelJob.AttachCurrent(l.kernelJobName);l.kernelJobAssigned=true;Save(l);var timer=job.Watch(TimeSpan.FromSeconds(60),null);
        try {
            Dictionary<string,string> stack;using(var tools=new Tools(c))stack=tools.ObserveStack();var pins=NativePins(c);
            job.WaitOnlyCurrent(TimeSpan.FromSeconds(10));
            var context=new {challenge=Challenge(id,nonce,hash),stack=stack,extractionTools=pins,expiresAt=l.expiresAt};l.contextSHA256=Wire.Digest(context);l.disposition="authenticated";Save(l);
            string result=Worker.Envelope(context,key);Paths.WriteExclusive(Path.Combine(Job(id),"extraction-context.json"),Encoding.UTF8.GetBytes(result));return result;
        }finally{timer.Dispose();job.RetainUntilHostExit();}
    }
    static string Extract(WorkerConfiguration c,RSACng key,Ledger l) {
        Wire.Require(l.disposition=="authenticated"&&!l.physicalCompletionConfirmed&&l.expiresAt>Now,"The exact extraction cannot be repeated or run after expiry.");
        KernelJob.RequireExactProcessExited(l.ownerPID,l.ownerCreationTicks);KernelJob.RequireJobExited(l.kernelJobName);
        using(var lease=Paths.OpenImmutable(Lease,1024))Wire.Require(Paths.ReadBytes(lease,1024).SequenceEqual(Wire.Canonical(Challenge(l.jobID,l.nonce,l.manifestSHA256))),"Another job owns extraction admission.");
        var p=Process.GetCurrentProcess();l.ownerPID=p.Id;l.ownerCreationTicks=p.StartTime.ToUniversalTime().Ticks;l.kernelJobName="Global\\IPXease.Servicing.Extraction.Extract."+l.jobID+"."+l.nonce;l.kernelJobAssigned=false;l.disposition="running";Save(l);
        var job=KernelJob.AttachCurrent(l.kernelJobName);l.kernelJobAssigned=true;Save(l);
        string root=Job(l.jobID),cancel=Path.Combine(root,"extraction-cancel.json");var timer=job.Watch(TimeSpan.FromSeconds(Math.Min(1800,l.expiresAt-Now)),cancel);
        try {
            using(var request=Paths.OpenImmutable(Path.Combine(root,"extraction-request.json"),1024*1024)) {
                byte[] bytes=Paths.ReadBytes(request,1024*1024);Wire.Require(Wire.SHA(bytes)==l.manifestSHA256,"Extraction request hash differs from its authenticated challenge.");
                using(var document=JsonDocument.Parse(bytes)) {
                    Wire.Require(Wire.Canonical(document.RootElement).SequenceEqual(bytes),"Extraction request is not canonical.");
                    Wire.ExactKeys(document.RootElement,"schemaVersion","jobID","nonce","input","format","maximumFiles","maximumExpandedBytes","maximumFileBytes","maximumCompressionRatio","expiresAt");
                    Wire.ExactKeys(document.RootElement.GetProperty("input"),"relativePath","byteCount","sha256");
                    var r=JsonSerializer.Deserialize<DriverExtractionRequest>(bytes);new ArchivePolicy(r);
                    Wire.Require(r.jobID==l.jobID&&r.nonce==l.nonce&&r.expiresAt>Now&&r.expiresAt<=Now+3600&&r.expiresAt<=l.expiresAt&&Wire.IsDigest(r.input.sha256)&&
                        ((r.format=="zip"&&r.input.relativePath=="source.zip")||(r.format=="cab"&&r.input.relativePath=="source.cab")),"Extraction source/expiry/format does not match the fixed request.");
                    JsonElement context=Context(key,l);
                    using(var tools=new Tools(c)){var observed=tools.ObserveStack();Wire.RequireAuthenticatedStack(context.GetProperty("stack"),observed);Wire.Require(tools.API.OwnedMountCount(root)==0,"Extraction job has an unexpected WIM mount.");}
                    var pins=NativePins(c);Wire.Require(Wire.Canonical(context.GetProperty("extractionTools")).SequenceEqual(Wire.Canonical(pins)),"Extraction native API pins changed after Authenticate.");
                    using(var source=Paths.OpenImmutable(Path.Combine(root,r.input.relativePath),1024L*1024*1024)) {
                        Wire.Require(source.Length==r.input.byteCount&&Paths.Hash(source)==r.input.sha256,"The original archive bytes changed.");string before=Paths.Hash(source);
                        Wire.Require(new DriveInfo(Path.GetPathRoot(root)).AvailableFreeSpace>=r.maximumExpandedBytes+10L*1024*1024*1024,"Extraction must preserve the ten-GiB reserve.");
                        string output=Path.Combine(root,"extracted");Paths.CreateDirectoryExclusive(output);
                        Action check=()=>{Wire.Require(Now<r.expiresAt,"Extraction request expired.");if(File.Exists(cancel))throw new OperationCanceledException("The exact extraction was cancelled.");};
                        List<ArchiveMember> members;
                        if(r.format=="zip")members=BoundedZIP.Extract(source,output,r,check);
                        else using(var cab=new BoundedCabinet(c.cabinetDLLSHA256,Path.Combine(root,r.input.relativePath),output,r,check))members=cab.Extract();
                        var files=new List<Worker.FileDescription>();var retainedFiles=new List<FileStream>();
                        try {
                        foreach(var member in members.Where(x=>!x.directory).OrderBy(x=>x.relativePath,StringComparer.Ordinal)) {
                            check();var h=Paths.OpenImmutable(Paths.Beneath(output,member.relativePath),r.maximumFileBytes,true);retainedFiles.Add(h);
                                string digest=Paths.Hash(h);Wire.Require(h.Length==member.expandedBytes&&Wire.IsDigest(member.extractedSHA256)&&digest==member.extractedSHA256,"An extracted file differs from the exact bounded bytes written by this operation.");files.Add(new Worker.FileDescription{relativePath=member.relativePath,byteCount=h.Length,sha256=digest});
                        }
                        Wire.Require(files.Count>0&&files.Count<=r.maximumFiles,"The archive contains no bounded file inventory.");
                        object inventory;using(var inf=new DriverINFInventory(c.setupAPIDLLSHA256))inventory=inf.Inspect(output,files,check);
                        Wire.Require(Paths.Hash(source)==before,"The original archive changed during extraction.");check();job.WaitOnlyCurrent(TimeSpan.FromSeconds(10));
                        l.disposition="completed";l.exitCode=0;Save(l);
                        return ExtractionEnvelope(new {challenge=Challenge(l.jobID,l.nonce,l.manifestSHA256),contextSHA256=l.contextSHA256,requestSHA256=l.manifestSHA256,inputSHA256Before=before,inputSHA256After=before,
                            extractionTools=pins,files=files,inventory=inventory,requiresReview=true},key);
                        } finally {foreach(var retained in retainedFiles)retained.Dispose();}
                    }
                }
            }
        }catch{l.disposition=File.Exists(cancel)?"cancelled":"failed";l.exitCode=1;try{job.WaitOnlyCurrent(TimeSpan.FromSeconds(10));Save(l);}catch{}throw;}
        finally{timer.Dispose();job.RetainUntilHostExit();}
    }
    static string ExtractionEnvelope(object value,RSACng key) {
        byte[] payload=Wire.Canonical(value);Wire.Require(payload.Length<=4*1024*1024,"Extraction evidence exceeds its four-MiB bound.");
        byte[] signature=key.SignData(payload,HashAlgorithmName.SHA256,RSASignaturePadding.Pss);Wire.Require(signature.Length==384,"Unexpected extraction signature size.");
        return Encoding.UTF8.GetString(Wire.Canonical(new {payload=Convert.ToBase64String(payload),signature=Convert.ToBase64String(signature)}));
    }
    static JsonElement Context(RSACng key,Ledger l) {
        using(var f=Paths.OpenImmutable(Path.Combine(Job(l.jobID),"extraction-context.json"),1024*1024))
        using(var d=JsonDocument.Parse(Paths.ReadBytes(f,1024*1024))) {
            Wire.ExactKeys(d.RootElement,"payload","signature");byte[] payload=Convert.FromBase64String(d.RootElement.GetProperty("payload").GetString()),signature=Convert.FromBase64String(d.RootElement.GetProperty("signature").GetString());
            Wire.Require(key.VerifyData(payload,signature,HashAlgorithmName.SHA256,RSASignaturePadding.Pss)&&Wire.SHA(payload)==l.contextSHA256,"Retained extraction context signature changed.");
            using(var inner=JsonDocument.Parse(payload)) {
                var c=inner.RootElement.Clone();Wire.Require(Wire.Canonical(c).SequenceEqual(payload),"Noncanonical extraction context.");Wire.ExactKeys(c,"challenge","stack","extractionTools","expiresAt");
                Wire.ExactKeys(c.GetProperty("extractionTools"),"cabinetDLLSHA256","setupAPIDLLSHA256");
                Wire.Require(Wire.Canonical(c.GetProperty("challenge")).SequenceEqual(Wire.Canonical(Challenge(l.jobID,l.nonce,l.manifestSHA256)))&&c.GetProperty("expiresAt").GetInt64()==l.expiresAt&&l.expiresAt>Now,"Retained extraction context identity/expiry changed.");return c;
            }
        }
    }
    static string Completion(WorkerConfiguration c,RSACng key,Ledger l) {
        KernelJob.RequireExactProcessExited(l.ownerPID,l.ownerCreationTicks);if(l.kernelJobAssigned)KernelJob.RequireJobExited(l.kernelJobName);
        var probe=KernelJob.AttachCurrent("Global\\IPXease.Servicing.Extraction.Completion."+l.jobID+"."+l.nonce+"."+Guid.NewGuid().ToString("N"));var timer=probe.Watch(TimeSpan.FromSeconds(60),null);
        try {
            using(var tools=new Tools(c))Wire.Require(tools.API.OwnedMountCount(Job(l.jobID))==0,"Extraction never mounts WIMs; unexpected owned mount state remains blocked.");probe.WaitOnlyCurrent(TimeSpan.FromSeconds(10));
            if(l.disposition!="completed"){l.disposition=File.Exists(Path.Combine(Job(l.jobID),"extraction-cancel.json"))?"cancelled":"failed";l.exitCode=1;}
            l.physicalCompletionConfirmed=true;Save(l);ReleaseLease(l);
            return Worker.Envelope(new {challenge=Challenge(l.jobID,l.nonce,l.manifestSHA256),disposition=l.disposition,processExitCode=l.exitCode,activeMountCount=0},key);
        }finally{timer.Dispose();probe.RetainUntilHostExit();}
    }
    static void ReleaseLease(Ledger l){if(!File.Exists(Lease))return;using(var f=Paths.OpenImmutable(Lease,1024))Wire.Require(Paths.ReadBytes(f,1024).SequenceEqual(Wire.Canonical(Challenge(l.jobID,l.nonce,l.manifestSHA256))),"Another job lease must be retained.");File.Delete(Lease);}
    static string Absent(WorkerConfiguration c,RSACng key,string id,string nonce,string hash) {
        Wire.Require(Paths.IsStrictlyAbsent(Job(id))&&Paths.IsStrictlyAbsent(Lease),"The absent extraction job is not independently clear.");bool absent=Paths.IsStrictlyAbsent(LedgerPath(id,nonce));
        if(!absent){var old=Read(id,nonce,hash,true);Wire.Require(old.physicalCompletionConfirmed&&old.ownerPID==0&&!old.kernelJobAssigned&&old.disposition=="failed","Malformed or unknown ledger is not absent-work proof.");}
        KernelJob.RequireJobExited("Global\\IPXease.Servicing.Extraction.Auth."+id+"."+nonce);KernelJob.RequireJobExited("Global\\IPXease.Servicing.Extraction.Extract."+id+"."+nonce);
        var probe=KernelJob.AttachCurrent("Global\\IPXease.Servicing.Extraction.Absent."+id+"."+nonce+"."+Guid.NewGuid().ToString("N"));var timer=probe.Watch(TimeSpan.FromSeconds(60),null);
        try {
            using(var tools=new Tools(c))Wire.Require(tools.API.Mounts().Length==0,"Global mount inventory is not empty; absent extraction proof is unavailable.");probe.WaitOnlyCurrent(TimeSpan.FromSeconds(10));
            if(absent)Paths.WriteExclusive(LedgerPath(id,nonce),Wire.Canonical(new Ledger{jobID=id,nonce=nonce,manifestSHA256=hash,ownerSID=Owner,disposition="failed",exitCode=1,physicalCompletionConfirmed=true,contextSHA256=""}));
            return Worker.Envelope(new {challenge=Challenge(id,nonce,hash),disposition="failed",processExitCode=1,activeMountCount=0},key);
        }finally{timer.Dispose();probe.RetainUntilHostExit();}
    }
}

internal sealed class ReviewedSystemDLL:IDisposable {
    readonly FileStream pin;IntPtr library;public string Digest {get;private set;}
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]static extern IntPtr LoadLibraryExW(string path,IntPtr reserved,uint flags);
    [DllImport("kernel32.dll",CharSet=CharSet.Ansi,SetLastError=true)]static extern IntPtr GetProcAddress(IntPtr module,string name);
    [DllImport("kernel32.dll",SetLastError=true)]static extern bool FreeLibrary(IntPtr module);
    public ReviewedSystemDLL(string name,string digest) {
        Wire.Require(new[]{"cabinet.dll","setupapi.dll"}.Contains(name)&&Wire.IsDigest(digest),"Only enrolled cabinet/SetupAPI bytes can be loaded.");
        string path=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"System32",name);
        pin=Paths.OpenImmutable(path,64*1024*1024,false,true);
        try {Digest=Paths.Hash(pin);Wire.Require(Digest==digest,"An enrolled Windows extraction API changed.");library=LoadLibraryExW(path,IntPtr.Zero,0x100|0x800);
            if(library==IntPtr.Zero)throw new Win32Exception(Marshal.GetLastWin32Error(),"Cannot load the pinned extraction API.");
        }catch{pin.Dispose();throw;}
    }
    public T Function<T>(string name) where T:Delegate {
        Wire.Require(library!=IntPtr.Zero,"Extraction API is closed.");IntPtr p=GetProcAddress(library,name);if(p==IntPtr.Zero)throw new Win32Exception(Marshal.GetLastWin32Error(),"The pinned extraction API lacks "+name);return Marshal.GetDelegateForFunctionPointer<T>(p);
    }
    public void Dispose(){if(library!=IntPtr.Zero){Wire.Require(FreeLibrary(library),"Extraction API cannot be released; host completion remains required.");library=IntPtr.Zero;}pin.Dispose();}
}
internal static class ArchiveDestination {
    public static void Validate(string root,IEnumerable<ArchiveMember> members){foreach(var m in members)Wire.Require(Path.Combine(root,m.relativePath.Replace('/','\\')).Length<260,"Archive member exceeds the fixed Windows worker path bound; review a shorter package path.");}
    public static FileStream Create(string root,string relative) {
        string path=Paths.Beneath(root,relative),parent=Path.GetDirectoryName(path);string current=root;
        foreach(string part in Path.GetRelativePath(root,parent).Split(Path.DirectorySeparatorChar).Where(x=>x!=".")) {
            current=Path.Combine(current,part);if(!Directory.Exists(current))Paths.CreateDirectoryExclusive(current);else Paths.RequireDirectory(current);
        }
        Paths.RequireDirectory(parent);Wire.Require(Paths.IsStrictlyAbsent(path),"An archive destination must not overwrite an existing entry.");
        return new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None,1024*1024,FileOptions.WriteThrough);
    }
}
public static class ArchiveCRC32 {
    static readonly uint[] Table=Build();
    static uint[] Build(){var table=new uint[256];for(uint i=0;i<256;i++){uint v=i;for(int j=0;j<8;j++)v=(v>>1)^((v&1)!=0?0xedb88320u:0u);table[i]=v;}return table;}
    public static uint Update(uint value,byte[] bytes,int count) {
        for(int i=0;i<count;i++)value=Table[(value^bytes[i])&255]^(value>>8);return value;
    }
}
public static class BoundedZIP {
    sealed class Record {public ArchiveMember member;public byte[] name;public ushort flags,method;public long localOffset,end;}
    static ushort U16(byte[] b,int p){return (ushort)(b[p]|b[p+1]<<8);}
    static uint U32(byte[] b,int p){return (uint)(b[p]|b[p+1]<<8|b[p+2]<<16|b[p+3]<<24);}
    static byte[] Read(Stream stream,long at,int count) {
        Wire.Require(at>=0&&count>=0&&at<=stream.Length-count,"A ZIP header extends beyond the original file.");stream.Position=at;byte[] b=new byte[count];stream.ReadExactly(b);return b;
    }
    static string Decode(byte[] name,ushort flags) {
        if((flags&0x800)!=0)return new UTF8Encoding(false,true).GetString(name);
        Wire.Require(name.All(x=>x<128),"Non-UTF8 non-ASCII ZIP names require trusted independent repacking; code-page guessing is disabled.");return Encoding.ASCII.GetString(name);
    }
    static void Extra(byte[] b,int offset,int count) {
        int end=offset+count;while(offset<end){Wire.Require(end-offset>=4,"Malformed ZIP extra field.");int type=U16(b,offset),length=U16(b,offset+2);offset+=4;Wire.Require(length<=end-offset&&(type==0x5455||type==0x000a),"ZIP64, link/unknown or malformed ZIP extra fields are unsupported; only timestamp metadata is accepted.");offset+=length;}
    }
    static List<Record> Preflight(Stream source,DriverExtractionRequest request) {
        Wire.Require(source.Length==request.input.byteCount&&source.Length>=22&&U32(Read(source,0,4),0)==0x04034b50,"Only an ordinary nonempty ZIP file is supported; executable wrappers are refused.");
        byte[] tail=Read(source,Math.Max(0,source.Length-65557),(int)Math.Min(source.Length,65557));int e=-1;
        for(int i=tail.Length-22;i>=0;i--)if(U32(tail,i)==0x06054b50&&i+22+U16(tail,i+20)==tail.Length){Wire.Require(e<0,"Ambiguous ZIP end records.");e=i;}
        Wire.Require(e>=0&&U16(tail,e+4)==0&&U16(tail,e+6)==0&&U16(tail,e+8)==U16(tail,e+10),"A ZIP end record is missing or uses multiple disks.");
        int count=U16(tail,e+10);long cdSize=U32(tail,e+12),cd=U32(tail,e+16),eAt=source.Length-tail.Length+e;
        Wire.Require(count>0&&count<65535&&count<=request.maximumFiles*2&&cdSize<=16*1024*1024&&cd>=0&&cd+cdSize==eAt,"ZIP64, excessive or inconsistent central-directory metadata.");
        var records=new List<Record>();var policy=new ArchivePolicy(request);long at=cd;
        for(int i=0;i<count;i++) {
            byte[] h=Read(source,at,46);Wire.Require(U32(h,0)==0x02014b50,"Invalid ZIP central header.");ushort flags=U16(h,8),method=U16(h,10);int nameLength=U16(h,28),extraLength=U16(h,30),commentLength=U16(h,32);
            Wire.Require((flags&~0x808)==0&&(method==0||method==8)&&U16(h,34)==0&&nameLength>0&&nameLength<=2048,"ZIP encryption, unsupported compression/flags or spanning is refused.");
            long comp=U32(h,20),expanded=U32(h,24),local=U32(h,42);Wire.Require(comp<UInt32.MaxValue&&expanded<UInt32.MaxValue&&local<UInt32.MaxValue,"ZIP64 entries are unsupported.");
            byte[] rest=Read(source,at+46,nameLength+extraLength+commentLength);Extra(rest,nameLength,extraLength);byte[] raw=rest.Take(nameLength).ToArray();string name=Decode(raw,flags);
            var member=new ArchiveMember{relativePath=name,directory=name.EndsWith("/",StringComparison.Ordinal)||name.EndsWith("\\",StringComparison.Ordinal),expandedBytes=expanded,compressedBytes=comp,crc32=U32(h,16),attributes=unchecked((int)U32(h,38))};
            Wire.Require(!member.directory||comp==0,"Directory entries with compressed payload are refused.");if(method==0)Wire.Require(comp==expanded,"Stored ZIP member sizes differ.");policy.Add(member,true);
            var record=new Record{member=member,name=raw,flags=flags,method=method,localOffset=local};byte[] lh=Read(source,local,30);
            Wire.Require(local<cd&&U32(lh,0)==0x04034b50&&U16(lh,6)==flags&&U16(lh,8)==method&&U16(lh,26)==nameLength,"ZIP local/central headers disagree.");
            int lextra=U16(lh,28);byte[] lr=Read(source,local+30,nameLength+lextra);Wire.Require(lr.Take(nameLength).SequenceEqual(raw),"ZIP local/central names differ.");Extra(lr,nameLength,lextra);
            long end=local+30+nameLength+lextra+comp;Wire.Require(end<=cd,"Compressed ZIP data overlaps its central directory.");
            if((flags&8)==0)Wire.Require(U32(lh,14)==member.crc32&&U32(lh,18)==comp&&U32(lh,22)==expanded,"ZIP local/central CRC or sizes differ.");
            else {
                byte[] d=Read(source,end,16);int n=U32(d,0)==0x08074b50?4:0;
                Wire.Require(U32(d,n)==member.crc32&&U32(d,n+4)==comp&&U32(d,n+8)==expanded,"ZIP data descriptor differs from its central metadata.");end+=n+12;
            }
            Wire.Require(end<=cd,"A ZIP descriptor overlaps its directory.");record.end=end;records.Add(record);at+=46+nameLength+extraLength+commentLength;
        }
        Wire.Require(at==cd+cdSize,"ZIP central-directory size/count mismatch.");long previous=0;
        foreach(var record in records.OrderBy(x=>x.localOffset)){Wire.Require(record.localOffset>=previous,"ZIP member ranges overlap.");previous=record.end;}
        return records;
    }
    public static List<ArchiveMember> Inspect(Stream source,DriverExtractionRequest request){return Preflight(source,request).Select(x=>x.member).ToList();}
    public static List<ArchiveMember> Extract(Stream source,string destination,DriverExtractionRequest request,Action check) {
        var records=Preflight(source,request);ArchiveDestination.Validate(destination,records.Select(x=>x.member));source.Position=0;var policy=new ArchivePolicy(request);foreach(var r in records)policy.Add(r.member,true);
        using(var zip=new ZipArchive(source,ZipArchiveMode.Read,true,Encoding.ASCII)) {
            Wire.Require(zip.Entries.Count==records.Count,"ZIP reader entry count differs from preflight.");byte[] buffer=new byte[1024*1024];
            for(int i=0;i<records.Count;i++) {
                check();var r=records[i];var entry=zip.Entries[i];
                Wire.Require(ArchivePolicy.Name(entry.FullName,r.member.directory)==r.member.relativePath&&entry.Length==r.member.expandedBytes&&entry.CompressedLength==r.member.compressedBytes,"ZIP reader metadata differs from the preflight authority.");
                if(r.member.directory)continue;
                using(var input=entry.Open())using(var output=ArchiveDestination.Create(destination,r.member.relativePath))using(var hash=IncrementalHash.CreateHash(HashAlgorithmName.SHA256)) {
                    long total=0;uint crc=UInt32.MaxValue;int read;
                    while((read=input.Read(buffer,0,buffer.Length))>0){check();total+=read;policy.CheckWritten(r.member,total);crc=ArchiveCRC32.Update(crc,buffer,read);hash.AppendData(buffer,0,read);output.Write(buffer,0,read);}
                    Wire.Require(total==r.member.expandedBytes&&(crc^UInt32.MaxValue)==r.member.crc32,"ZIP expanded size/CRC validation failed.");output.Flush(true);r.member.extractedSHA256=Convert.ToHexString(hash.GetHashAndReset()).ToLowerInvariant();
                }
            }
        }
        return records.Select(x=>x.member).ToList();
    }
}

internal sealed class BoundedCabinet:IDisposable {
    [StructLayout(LayoutKind.Sequential)]struct CabinetInfo {public int bytes;public ushort folders,files,set,index;public int reserve,previous,next;}
    [StructLayout(LayoutKind.Sequential)]struct Notice {public int bytes;public IntPtr name,second,third,user,handle;public ushort date,time,attributes,set,index,folder;public int error;}
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate IntPtr Allocate(uint size);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate void Release(IntPtr pointer);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate IntPtr Open(IntPtr name,int flags,int mode);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate uint Read(IntPtr file,IntPtr buffer,uint count);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate uint Write(IntPtr file,IntPtr buffer,uint count);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate int Close(IntPtr file);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate int Seek(IntPtr file,int distance,int origin);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate IntPtr Notify(int type,IntPtr notice);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate IntPtr Create(Allocate a,Release f,Open o,Read r,Write w,Close c,Seek s,int cpu,IntPtr error);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate int IsCabinet(IntPtr context,IntPtr file,out CabinetInfo info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl,CharSet=CharSet.Ansi)]delegate int Copy(IntPtr context,string name,string path,int flags,Notify n,IntPtr decrypt,IntPtr user);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]delegate int Destroy(IntPtr context);
    sealed class Output {public FileStream file;public ArchiveMember member;public long written;public IncrementalHash hash;}
    readonly ReviewedSystemDLL library;readonly string input,destination;readonly DriverExtractionRequest request;readonly Action check;
    readonly Allocate allocate;readonly Release release;readonly Open open;readonly Read read;readonly Write write;readonly Close close;readonly Seek seek;readonly Notify notify;readonly Copy copy;readonly Destroy destroy;
    readonly Dictionary<IntPtr,FileStream> readers=new Dictionary<IntPtr,FileStream>();readonly Dictionary<IntPtr,Output> writers=new Dictionary<IntPtr,Output>();
    readonly Dictionary<IntPtr,uint> allocations=new Dictionary<IntPtr,uint>();readonly List<ArchiveMember> members=new List<ArchiveMember>();
    long allocationBytes,nextToken=1;IntPtr context,error;Exception callbackError;bool extracting;int memberIndex;ArchivePolicy policy;
    T Guard<T>(Func<T> operation,T failure){try{if(callbackError!=null)return failure;check();return operation();}catch(Exception e){callbackError=callbackError??e;return failure;}}
    static byte[] NameBytes(IntPtr p){Wire.Require(p!=IntPtr.Zero,"CAB notification has no filename.");var bytes=new List<byte>();for(int i=0;i<4096;i++){byte b=Marshal.ReadByte(p,i);if(b==0)return bytes.ToArray();bytes.Add(b);}throw new InvalidDataException("CAB filename is not bounded/null terminated.");}
    static string Name(IntPtr p,bool utf8){byte[] bytes=NameBytes(p);if(utf8)return new UTF8Encoding(false,true).GetString(bytes);Wire.Require(bytes.All(x=>x<128),"Non-UTF8 non-ASCII CAB names require trusted repacking; code-page guessing is disabled.");return Encoding.ASCII.GetString(bytes);}
    IntPtr Token(){return new IntPtr(nextToken++);}
    public BoundedCabinet(string pin,string input,string destination,DriverExtractionRequest request,Action check) {
        this.input=input;this.destination=destination;this.request=request;this.check=check;library=new ReviewedSystemDLL("cabinet.dll",pin);
        allocate=n=>Guard(()=>{Wire.Require(n>0&&n<=8*1024*1024&&allocationBytes+n<=64*1024*1024,"CAB decoder memory bound exceeded.");IntPtr p=Marshal.AllocHGlobal(checked((int)n));allocations.Add(p,n);allocationBytes+=n;return p;},IntPtr.Zero);
        release=p=>{try{if(p!=IntPtr.Zero){uint n;Wire.Require(allocations.TryGetValue(p,out n),"CAB decoder tried to release an unowned allocation.");allocations.Remove(p);allocationBytes-=n;Marshal.FreeHGlobal(p);}}catch(Exception e){callbackError=callbackError??e;}};
        open=(name,flags,mode)=>Guard(()=>{Wire.Require((flags&3)==0&&Paths.Same(Name(name,false),input),"CAB decoder requested an unrelated file or writable source.");IntPtr t=Token();readers.Add(t,Paths.OpenImmutable(input,1024L*1024*1024));return t;},new IntPtr(-1));
        read=(file,buffer,count)=>Guard(()=>{FileStream f;Wire.Require(readers.TryGetValue(file,out f)&&count<=1024*1024,"CAB reader handle/transfer is invalid.");byte[] b=new byte[(int)count];int n=f.Read(b,0,b.Length);Marshal.Copy(b,0,buffer,n);return (uint)n;},UInt32.MaxValue);
        write=(file,buffer,count)=>Guard(()=>{Output f;Wire.Require(writers.TryGetValue(file,out f)&&count<=1024*1024,"CAB writer handle/transfer is invalid.");f.written+=count;policy.CheckWritten(f.member,f.written);byte[] b=new byte[(int)count];Marshal.Copy(buffer,b,0,b.Length);f.hash.AppendData(b);f.file.Write(b,0,b.Length);return count;},UInt32.MaxValue);
        close=file=>{try{FileStream f;Output o;if(readers.TryGetValue(file,out f)){readers.Remove(file);f.Dispose();return 0;}
            if(writers.TryGetValue(file,out o)){writers.Remove(file);try{o.file.Dispose();}finally{o.hash.Dispose();}return 0;}throw new InvalidDataException("CAB close requested an unowned handle.");
            }catch(Exception e){callbackError=callbackError??e;return -1;}}; // Cleanup remains available after callback error/cancellation.
        seek=(file,distance,origin)=>Guard(()=>{FileStream f;Wire.Require(readers.TryGetValue(file,out f)&&origin>=0&&origin<=2,"CAB seek handle/origin is invalid.");long pos=f.Seek(distance,(SeekOrigin)origin);Wire.Require(pos>=0&&pos<=f.Length&&pos<=Int32.MaxValue,"CAB source seek exceeded its bound.");return (int)pos;},-1);
        notify=(type,notice)=>Guard(()=>Notification(type,Marshal.PtrToStructure<Notice>(notice)),new IntPtr(-1));
        copy=library.Function<Copy>("FDICopy");destroy=library.Function<Destroy>("FDIDestroy");error=Marshal.AllocHGlobal(12);Marshal.Copy(new byte[12],0,error,12);
        try {context=library.Function<Create>("FDICreate")(allocate,release,open,read,write,close,seek,-1,error);Wire.Require(context!=IntPtr.Zero&&callbackError==null,"Cannot create a bounded native CAB decoder.");}
        catch{Dispose();throw;}
    }
    IntPtr Notification(int type,Notice n) {
        if(type==0){Wire.Require(n.index==0,"Multi-cabinet input is unsupported.");return IntPtr.Zero;}
        if(type==5)return IntPtr.Zero; // Ordinary FDI enumeration; do not alter native positions/counts.
        Wire.Require(type!=1&&type!=4,"Partial, chained or unsupported cabinet notifications are refused.");
        if(type==2) {
            Wire.Require(n.bytes>=0&&n.folder<0xfffd,"CAB member has an invalid size or continuation folder.");
            var m=new ArchiveMember{relativePath=Name(n.name,(n.attributes&0x80)!=0),expandedBytes=n.bytes,compressedBytes=0,attributes=n.attributes,directory=false};
            if(!extracting){policy.Add(m,false);members.Add(m);return IntPtr.Zero;}
            Wire.Require(memberIndex<members.Count,"CAB extraction produced an undeclared member.");var expected=members[memberIndex++];m.relativePath=ArchivePolicy.Name(m.relativePath,false);
            Wire.Require(m.relativePath==expected.relativePath&&m.expandedBytes==expected.expandedBytes&&m.attributes==expected.attributes,"CAB extraction differs from preflight.");
            IntPtr t=Token();writers.Add(t,new Output{file=ArchiveDestination.Create(destination,m.relativePath),member=expected,hash=IncrementalHash.CreateHash(HashAlgorithmName.SHA256)});return t;
        }
        if(type==3){Output output=null;Wire.Require(extracting&&writers.TryGetValue(n.handle,out output)&&n.bytes==0,"CAB requested execution or closing an unrelated output.");Wire.Require(output.written==output.member.expandedBytes,"CAB output byte count differs from preflight.");output.file.Flush(true);output.member.extractedSHA256=Convert.ToHexString(output.hash.GetHashAndReset()).ToLowerInvariant();try{output.file.Dispose();}finally{output.hash.Dispose();}writers.Remove(n.handle);return new IntPtr(1);}
        throw new InvalidDataException("Unknown cabinet notification.");
    }
    public List<ArchiveMember> Extract() {
        IntPtr handle=Token();readers.Add(handle,Paths.OpenImmutable(input,1024L*1024*1024));CabinetInfo info;
        try {Wire.Require(library.Function<IsCabinet>("FDIIsCabinet")(context,handle,out info)!=0&&callbackError==null&&info.bytes==request.input.byteCount&&info.files>0&&info.files<=request.maximumFiles&&info.index==0&&info.previous==0&&info.next==0,"The CAB header is malformed, oversized or linked to another cabinet.");}
        finally{FileStream stream;if(readers.TryGetValue(handle,out stream)){readers.Remove(handle);stream.Dispose();}}
        policy=new ArchivePolicy(request);Pass();Wire.Require(members.Count==info.files&&members.Count>0,"CAB preflight count differs from its fixed header.");
        ArchiveDestination.Validate(destination,members);extracting=true;Pass();Wire.Require(memberIndex==members.Count&&writers.Count==0,"CAB extraction did not settle every preflight member.");return members;
    }
    void Pass(){Wire.Require(copy(context,Path.GetFileName(input),Path.GetDirectoryName(input)+"\\",0,notify,IntPtr.Zero,IntPtr.Zero)!=0&&callbackError==null,"CAB native decoding failed: "+(callbackError==null?"FDI rejected the input":callbackError.Message));Wire.Require(readers.Count==0,"CAB decoder retained an input handle after its pass.");}
    public void Dispose() {
        if(context!=IntPtr.Zero){Wire.Require(destroy(context)!=0,"CAB decoder destruction is unconfirmed; API pins remain retained until host exit.");context=IntPtr.Zero;}
        foreach(var f in readers.Values)f.Dispose();readers.Clear();foreach(var f in writers.Values){try{f.file.Dispose();}finally{f.hash.Dispose();}}writers.Clear();
        foreach(var p in allocations.Keys.ToArray())Marshal.FreeHGlobal(p);allocations.Clear();if(error!=IntPtr.Zero){Marshal.FreeHGlobal(error);error=IntPtr.Zero;}library.Dispose();
    }
}

// Architecture segment only; numeric decorated-OS constraints remain separately validated.
public static class INFInventoryPolicy {
    public static bool IsX64Decoration(string value) {return value!=null&&(String.Equals(value,"NTamd64",StringComparison.OrdinalIgnoreCase)||value.StartsWith("NTamd64.",StringComparison.OrdinalIgnoreCase));}
    public static bool IsX64CatalogKey(string value) {return value!=null&&(String.Equals(value,"CatalogFile.NTamd64",StringComparison.OrdinalIgnoreCase)||value.StartsWith("CatalogFile.NTamd64.",StringComparison.OrdinalIgnoreCase));}
    public static void RequireNoMalformedX64Decoration(string value) {Wire.Require(value==null||!value.StartsWith("NTamd64",StringComparison.OrdinalIgnoreCase)||IsX64Decoration(value),"Malformed x64 architecture token requires independent review.");}
    public static void RequireNoMalformedX64CatalogKey(string value) {Wire.Require(value==null||!value.StartsWith("CatalogFile.NTamd64",StringComparison.OrdinalIgnoreCase)||IsX64CatalogKey(value),"Malformed x64 catalog architecture token requires independent review.");}
}
internal sealed class DriverINFInventory:IDisposable {
    [StructLayout(LayoutKind.Sequential)]struct InfContext {public IntPtr inf,current;public uint section,line;}
    [UnmanagedFunctionPointer(CallingConvention.Winapi,CharSet=CharSet.Unicode,SetLastError=true)]delegate IntPtr OpenINF(string path,string infClass,uint style,out uint errorLine);
    [UnmanagedFunctionPointer(CallingConvention.Winapi)]delegate void CloseINF(IntPtr inf);
    [UnmanagedFunctionPointer(CallingConvention.Winapi,CharSet=CharSet.Unicode,SetLastError=true)]delegate int EnumSection(IntPtr inf,uint index,StringBuilder buffer,uint count,out uint required);
    [UnmanagedFunctionPointer(CallingConvention.Winapi,CharSet=CharSet.Unicode,SetLastError=true)]delegate int FirstLine(IntPtr inf,string section,string key,out InfContext context);
    [UnmanagedFunctionPointer(CallingConvention.Winapi,SetLastError=true)]delegate int NextLine(ref InfContext context,out InfContext next);
    [UnmanagedFunctionPointer(CallingConvention.Winapi)]delegate uint FieldCount(ref InfContext context);
    [UnmanagedFunctionPointer(CallingConvention.Winapi,CharSet=CharSet.Unicode,SetLastError=true)]delegate int StringField(ref InfContext context,uint index,StringBuilder buffer,uint count,out uint required);
    readonly ReviewedSystemDLL library;readonly OpenINF open;readonly CloseINF close;readonly EnumSection enumerate;readonly FirstLine first;readonly NextLine next;readonly FieldCount fieldCount;readonly StringField field;
    public DriverINFInventory(string pin) {
        library=new ReviewedSystemDLL("setupapi.dll",pin);open=library.Function<OpenINF>("SetupOpenInfFileW");close=library.Function<CloseINF>("SetupCloseInfFile");enumerate=library.Function<EnumSection>("SetupEnumInfSectionsW");first=library.Function<FirstLine>("SetupFindFirstLineW");next=library.Function<NextLine>("SetupFindNextLine");fieldCount=library.Function<FieldCount>("SetupGetFieldCount");field=library.Function<StringField>("SetupGetStringFieldW");
    }
    string Field(ref InfContext c,uint index,bool optional=false) {
        uint required;int status=field(ref c,index,null,0,out required);
        if(status==0&&optional)return "";Wire.Require(status!=0&&required>0&&required<=4096,"An INF field is missing, oversized or cannot be decoded by the pinned SetupAPI.");
        var b=new StringBuilder((int)required);Wire.Require(field(ref c,index,b,required,out required)!=0,"An INF field changed while reading.");return b.ToString();
    }
    List<string[]> Lines(IntPtr h,string section) {
        var lines=new List<string[]>();InfContext c;
        if(first(h,section,null,out c)==0){int error=Marshal.GetLastWin32Error();Wire.Require(error==unchecked((int)0xe0000101)||error==unchecked((int)0xe0000102),"An INF section cannot be inspected.");return lines;}
        do {Wire.Require(lines.Count<8192,"INF section line count exceeds its inspection budget.");uint count=fieldCount(ref c);Wire.Require(count<=256,"INF line has excessive fields.");var values=new string[count+1];values[0]=Field(ref c,0,true);for(uint i=1;i<=count;i++)values[i]=Field(ref c,i);lines.Add(values);InfContext n;if(next(ref c,out n)==0){Wire.Require(Marshal.GetLastWin32Error()==unchecked((int)0xe0000102),"INF next-line inspection failed before a confirmed end.");break;}c=n;}while(true);
        return lines;
    }
    List<string> Sections(IntPtr h) {
        var result=new List<string>();for(uint i=0;i<4096;i++){var b=new StringBuilder(4096);uint required;
            if(enumerate(h,i,b,4096,out required)==0){Wire.Require(Marshal.GetLastWin32Error()==259,"INF section enumeration failed.");return result;}result.Add(b.ToString());}
        throw new InvalidDataException("INF section count exceeds its inspection budget.");
    }
    static bool Equal(string a,string b){return String.Equals(a,b,StringComparison.OrdinalIgnoreCase);}
    static string Relative(string inf,string filename) {
        Wire.Require(filename==Path.GetFileName(filename)&&!filename.Contains('\\')&&!filename.Contains('/'),"Only a flat self-contained INF source closure is supported; externally extract/review this package.");
        string parent=inf.Contains('/')?inf.Substring(0,inf.LastIndexOf('/')+1):"";return ArchivePolicy.Name(parent+filename,false);
    }
    public object Inspect(string root,List<Worker.FileDescription> files,Action check) {
        var byPath=files.ToDictionary(x=>x.relativePath,StringComparer.OrdinalIgnoreCase);var packages=new List<object>();var unresolved=new List<object>();
        foreach(var inf in files.Where(x=>x.relativePath.EndsWith(".inf",StringComparison.OrdinalIgnoreCase)).OrderBy(x=>x.relativePath,StringComparer.Ordinal)) {
            check();if(packages.Count>=64){unresolved.Add(new {infRelativePath=inf.relativePath,reason="Package count exceeds the 64-package review bound."});continue;}
            try {
                Wire.Require(inf.byteCount>0&&inf.byteCount<=2*1024*1024,"INF size exceeds the two-MiB inspection bound.");
                using(var pin=Paths.OpenImmutable(Paths.Beneath(root,inf.relativePath),2*1024*1024)) {
                    Wire.Require(Paths.Hash(pin)==inf.sha256,"The extracted INF changed before native inspection.");uint errorLine;IntPtr h=open(Paths.Beneath(root,inf.relativePath),null,2,out errorLine);
                    if(h==new IntPtr(-1))throw new InvalidDataException("Pinned SetupAPI rejected this INF at line "+errorLine+".");
                    try {
                        var sections=Sections(h);var version=Lines(h,"Version");
                        foreach(var row in version)INFInventoryPolicy.RequireNoMalformedX64CatalogKey(row[0]);
                        var cats=version.Where(x=>x.Length>1&&(Equal(x[0],"CatalogFile")||INFInventoryPolicy.IsX64CatalogKey(x[0]))).Select(x=>Relative(inf.relativePath,x[1])).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
                        Wire.Require(cats.Count==1&&byPath.ContainsKey(cats[0])&&cats[0].EndsWith(".cat",StringComparison.OrdinalIgnoreCase),"INF has no unique present x64 catalog binding.");
                        var payload=new Dictionary<string,Worker.FileDescription>(StringComparer.OrdinalIgnoreCase);
                        foreach(string section in sections.Where(x=>Equal(x,"SourceDisksFiles")||Equal(x,"SourceDisksFiles.amd64")))foreach(var line in Lines(h,section)) {
                            check();Wire.Require(line.Length>1&&line.Skip(2).All(String.IsNullOrEmpty),"Subdirectory or extended source-file layouts require explicit external review.");string path=Relative(inf.relativePath,line[0]);
                            Wire.Require(byPath.ContainsKey(path)&&!Equal(path,inf.relativePath)&&!Equal(path,cats[0]),"INF source payload is absent or aliases INF/catalog.");payload[path]=byPath[path];
                        }
                        Wire.Require(payload.Count>0&&payload.Count<=64,"INF source payload closure is empty or exceeds the 64-file review bound.");
                        var hardware=new SortedSet<string>(StringComparer.Ordinal);var constraints=new SortedSet<string>(StringComparer.Ordinal);var installSections=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                        foreach(var manufacturer in Lines(h,"Manufacturer")) {
                            Wire.Require(manufacturer.Length>=3,"Undecorated/legacy INF models require independent review.");string models=manufacturer[1];
                            foreach(string token in manufacturer.Skip(2))INFInventoryPolicy.RequireNoMalformedX64Decoration(token);
                            foreach(string decoration in manufacturer.Skip(2).Where(INFInventoryPolicy.IsX64Decoration)) {
                                Wire.Require(decoration.Length<=128&&decoration.Split('.').Skip(1).All(x=>x.Length==0||x.All(Char.IsAsciiDigit)),"Malformed x64 decorated-OS constraint.");string section=models+"."+decoration;
                                Wire.Require(sections.Any(x=>Equal(x,section)),"A declared x64 models section is missing.");constraints.Add(decoration);
                                foreach(var model in Lines(h,section)) {
                                    Wire.Require(model.Length>=3&&model.Length<=258,"A models line lacks hardware identity.");installSections.Add(model[1]);
                                    foreach(string id in model.Skip(2)){Wire.Require(id.Length>0&&id.Length<=512&&id.All(x=>x>=32&&x<127),"INF hardware identifier is missing or unbounded.");hardware.Add(id);}
                                }
                            }
                        }
                        Wire.Require(hardware.Count>0&&hardware.Count<=256&&constraints.Count>0&&constraints.Count<=64,"INF has no bounded x64 hardware/decorated OS inventory.");
                        foreach(string section in sections)foreach(var line in Lines(h,section)) {
                            check();string key=line[0];Wire.Require(!Equal(key,"Include")&&!Equal(key,"Needs"),"INF includes external or unresolved system/package dependencies; review it separately.");
                            if(Equal(key,"CopyFiles"))foreach(string value in line.Skip(1)) {
                                if(value.StartsWith("@",StringComparison.Ordinal))Wire.Require(payload.ContainsKey(Relative(inf.relativePath,value.Substring(1))),"CopyFiles references an undeclared source member.");
                                else {Wire.Require(sections.Any(x=>Equal(x,value)),"CopyFiles section is absent.");foreach(var copyLine in Lines(h,value)) {
                                    // Native SetupAPI returns destination at field1 on unkeyed lines;
                                    // optional field2 is the source-name override.
                                    Wire.Require(copyLine.Length>=2,"Malformed file-copy entry.");string source=copyLine.Length>2&&!String.IsNullOrEmpty(copyLine[2])?copyLine[2]:copyLine[1];Wire.Require(payload.ContainsKey(Relative(inf.relativePath,source)),"A copy section requires an undeclared source member.");
                                }}
                            }
                            if(Equal(key,"ServiceBinary")&&line.Length>1)Wire.Require(payload.ContainsKey(Relative(inf.relativePath,line[1].Replace('\\','/').Split('/').Last())),"ServiceBinary requires an undeclared source member.");
                        }
                        foreach(string section in installSections)Wire.Require(sections.Any(x=>Equal(x,section)||x.StartsWith(section+".",StringComparison.OrdinalIgnoreCase)),"A model's install section is missing.");
                        Wire.Require(Paths.Hash(pin)==inf.sha256,"INF changed during native inventory.");packages.Add(new {inf=inf,catalog=byPath[cats[0]],payload=payload.Values.OrderBy(x=>x.relativePath,StringComparer.Ordinal).ToArray(),architecture="x86_64",hardwareIDs=hardware.ToArray(),decoratedOSConstraints=constraints.ToArray()});
                    }finally{close(h);}
                }
            }catch(InvalidDataException e){unresolved.Add(new {infRelativePath=inf.relativePath,reason=e.Message});}
        }
        Wire.Require(unresolved.Count<=2048,"INF unresolved inventory exceeds the archive file bound.");return new {packages=packages,unresolved=unresolved};
    }
    public void Dispose(){library.Dispose();}
}
}
