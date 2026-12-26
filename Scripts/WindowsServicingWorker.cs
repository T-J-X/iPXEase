// Source-only proposal: compile/runtime/Windows servicing checks are NOT_RUN.
// The endpoint has no arbitrary command, tool, source path, key or cleanup input.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Security.Cryptography.Pkcs;
using System.Security.Principal;
using System.Text;
using System.Text.Json;
using System.Threading;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

namespace IPXease.Servicing {
public static class Wire {
    public static byte[] Canonical(JsonElement element) {
        var b = new StringBuilder(); Append(b,element);
        return new UTF8Encoding(false,true).GetBytes(b.ToString());
    }
    public static byte[] Canonical(object value) {
        using (var d = JsonDocument.Parse(JsonSerializer.SerializeToUtf8Bytes(value))) return Canonical(d.RootElement);
    }
    static void Append(StringBuilder b, JsonElement e) {
        switch(e.ValueKind) {
        case JsonValueKind.Object:
            b.Append('{'); bool first=true;
            var properties=e.EnumerateObject().OrderBy(p=>p.Name,StringComparer.Ordinal).ToArray();
            if (properties.Select(p=>p.Name).Distinct(StringComparer.Ordinal).Count()!=properties.Length) throw new InvalidDataException("Duplicate JSON key.");
            foreach(var p in properties) { if(!first)b.Append(',');first=false;AppendString(b,p.Name);b.Append(':');Append(b,p.Value); }
            b.Append('}'); break;
        case JsonValueKind.Array:
            b.Append('['); first=true;foreach(var v in e.EnumerateArray()){if(!first)b.Append(',');first=false;Append(b,v);}b.Append(']');break;
        case JsonValueKind.String: AppendString(b,e.GetString());break;
        case JsonValueKind.Number:
            long n; ulong u;
            if(e.TryGetInt64(out n))b.Append(n.ToString(System.Globalization.CultureInfo.InvariantCulture));
            else if(e.TryGetUInt64(out u))b.Append(u.ToString(System.Globalization.CultureInfo.InvariantCulture));
            else throw new InvalidDataException("Only integer JSON numbers are supported.");break;
        case JsonValueKind.True:b.Append("true");break;
        case JsonValueKind.False:b.Append("false");break;
        case JsonValueKind.Null:b.Append("null");break;
        default:throw new InvalidDataException("Unsupported JSON value.");
        }
    }
    static void AppendString(StringBuilder b,string value) {
        b.Append('"');
        foreach(char c in value) {
            switch(c) {
            case '"':b.Append("\\\"");break;case '\\':b.Append("\\\\");break;
            case '\b':b.Append("\\b");break;case '\f':b.Append("\\f");break;case '\n':b.Append("\\n");break;
            case '\r':b.Append("\\r");break;case '\t':b.Append("\\t");break;
            default:if(c<32)b.Append("\\u"+((int)c).ToString("x4"));else b.Append(c);break;
            }
        }
        b.Append('"');
    }
    public static string SHA(byte[] bytes) { return Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant(); }
    public static string Digest(object value) { return SHA(Canonical(value)); }
    public static bool IsDigest(string value) { return value!=null && value.Length==64 && value.All(c=>(c>='0'&&c<='9')||(c>='a'&&c<='f')); }
    public static string ID(string value) { Guid g;if(!Guid.TryParseExact(value,"D",out g)||g==Guid.Empty)throw new InvalidDataException("Invalid nonzero identity.");return g.ToString("D").ToUpperInvariant(); }
    public static void ExactKeys(JsonElement e,params string[] keys) {
        if(e.ValueKind!=JsonValueKind.Object || !e.EnumerateObject().Select(p=>p.Name).OrderBy(x=>x,StringComparer.Ordinal)
            .SequenceEqual(keys.OrderBy(x=>x,StringComparer.Ordinal),StringComparer.Ordinal))throw new InvalidDataException("Unexpected JSON shape.");
    }
    public static string Text(JsonElement e,string key,int max=512) {
        var value=e.GetProperty(key).GetString();if(String.IsNullOrEmpty(value)||Encoding.UTF8.GetByteCount(value)>max||value.Any(Char.IsControl))throw new InvalidDataException("Invalid bounded text.");return value;
    }
    public static void Require(bool value,string message) { if(!value)throw new InvalidDataException(message); }
    public static bool MutatesGuardedPath(FileSystemRights rights,PropagationFlags propagation,bool permitCreatingUnrelatedChildren=false) {
        if((propagation&PropagationFlags.InheritOnly)!=0)return false;
        var mutation=FileSystemRights.Delete|FileSystemRights.DeleteSubdirectoriesAndFiles|FileSystemRights.ChangePermissions|FileSystemRights.TakeOwnership;
        if(!permitCreatingUnrelatedChildren)mutation|=FileSystemRights.Write;
        return (rights&mutation)!=0;
    }
    public static void RequireSourceImageBinding(JsonElement scope) {
        Require(IsDigest(Text(scope,"sourceImageSHA256")),"Invalid original ISO binding digest.");
        long bytes=scope.GetProperty("sourceImageByteCount").GetInt64();
        ulong revision=scope.GetProperty("sourceProfileRevision").GetUInt64();
        Require(bytes>0&&bytes<=64L*1024*1024*1024&&revision>0&&revision<=long.MaxValue,"Invalid original ISO/profile binding bounds.");
        // These are authoritative app-declared original ISO/profile facts bound
        // by the signed manifest hash. This worker receives/verifies input.wim,
        // not the full ISO; it must never claim it independently hashed the ISO.
    }
    public static string ServicingInputPath(int index,string relativePath) {
        Require(index>=0,"Invalid input role.");
        if(index==0) {Require(relativePath=="input.wim","The manifest input must be input.wim.");return "input.wim";}
        return "drivers/"+relativePath;
    }
    public static void RequireAuthenticatedStack(JsonElement authenticatedStack,Dictionary<string,string> observedStack) {
        ExactKeys(authenticatedStack,"hostOSBuild","hostArchitecture","targetArchitecture","adkVersion","winPEVersion","dismVersion",
            "dismExecutableSHA256","dismAPISHA256","signToolSHA256","patchEvidenceSHA256","compatibilityReviewSHA256");
        Require(Canonical(authenticatedStack).SequenceEqual(Canonical(observedStack)),"The actual worker stack changed after Authenticate; prepare a newly reviewed request.");
    }
}

public sealed class WorkerConfiguration {
    public int schemaVersion {get;set;}
    public string workerScriptSHA256 {get;set;}
    public string workerSourceSHA256 {get;set;}
    public string cngKeyName {get;set;}
    public string enrolledPublicKeySHA256 {get;set;}
    public string dismPath {get;set;}
    public string dismAPIPath {get;set;}
    public string signToolPath {get;set;}
    public string adkUninstallKey {get;set;}
    public string cabinetDLLSHA256 {get;set;}
    public string setupAPIDLLSHA256 {get;set;}
    public string extractionScriptSHA256 {get;set;}
    public string extractionSourceSHA256 {get;set;}
    public string winPEImagePath {get;set;}
    public string winPEImageSHA256 {get;set;}
    public int winPEImageIndex {get;set;}
    public string patchEvidencePath {get;set;}
    public string compatibilityReviewPath {get;set;}
    public Dictionary<string,string> stack {get;set;}
    public int maximumServiceSeconds {get;set;}
}

public sealed class Ledger {
    public int schemaVersion {get;set;}=1;
    public string jobID {get;set;}
    public string nonce {get;set;}
    public string manifestSHA256 {get;set;}
    public long expiresAt {get;set;}
    public string contextSHA256 {get;set;}
    public int ownerPID {get;set;}
    public long ownerCreationTicks {get;set;}
    public string ownerSID {get;set;}
    public string kernelJobName {get;set;}
    public bool kernelJobAssigned {get;set;}
    public bool mountMayExist {get;set;}
    public int imageIndex {get;set;}
    public string disposition {get;set;}="authenticated";
    public int exitCode {get;set;}=-1;
    public bool physicalCompletionConfirmed {get;set;}
}

public static class Worker {
    public const string Root=@"C:\ProgramData\IPXease\Servicing";
    public const string Jobs=Root+@"\jobs";
    const string State=Root+@"\state";
    const string Lease=State+@"\active-job.json";
    const long MaxWIM=16L*1024*1024*1024,MaxDrivers=4L*1024*1024*1024;
    static readonly string CurrentSID=WindowsIdentity.GetCurrent().User.Value;
    static long Now {get {return DateTimeOffset.UtcNow.ToUnixTimeSeconds();}}
    static string StatePath(string id,string nonce){return Path.Combine(State,id+"."+nonce+".json");}
    static string JobPath(string id){return Path.Combine(Jobs,id);}
    static object Challenge(string id,string nonce,string hash){return new {jobID=id,nonce=nonce,manifestSHA256=hash};}

    public static string Execute(string action,string jobID,string nonce,string hash) {
        jobID=Wire.ID(jobID);nonce=Wire.ID(nonce);Wire.Require(Wire.IsDigest(hash),"Invalid manifest digest.");
        Wire.Require(Environment.Is64BitProcess && OperatingSystem.IsWindows(),"Only x64 Windows is supported.");
        using(var identity=WindowsIdentity.GetCurrent())
            Wire.Require(new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator),"An elevated dedicated worker is required.");
        Paths.RequireDirectory(Root);Paths.RequireDirectory(Jobs);Paths.RequireDirectory(State);
        var config=ReadConfig();
        using(var key=OpenKey(config)) {
            if(action=="Cancel")return Cancel(jobID,nonce,hash,key);
            using(var mutex=new Mutex(false,@"Global\IPXease.Servicing.Admission")) {
                bool acquired=false;
                try {try{acquired=mutex.WaitOne(0);}catch(AbandonedMutexException){acquired=true;}
                    Wire.Require(acquired,"A servicing operation still owns this worker; retry Completion after it exits.");
                    if(action=="Authenticate")return Authenticate(config,key,jobID,nonce,hash);
                    if(action=="Completion"&&!Directory.Exists(JobPath(jobID)))return AbsentCompletion(config,key,jobID,nonce,hash);
                    var ledger=ReadLedger(jobID,nonce,hash);
                    if(action=="Service")return Service(config,key,ledger);
                    if(action=="Completion")return Completion(config,key,ledger);
                    throw new InvalidDataException("Unknown fixed action.");
                } finally {if(acquired)mutex.ReleaseMutex();}
            }
        }
    }
    internal static WorkerConfiguration ReadConfig() {
        using(var file=Paths.OpenImmutable(Root+@"\worker-config.json",1024*1024)) {
            var config=JsonSerializer.Deserialize<WorkerConfiguration>(Paths.ReadBytes(file,1024*1024));
            Wire.Require(config!=null&&config.schemaVersion==1&&config.maximumServiceSeconds>=60&&config.maximumServiceSeconds<=1800,"Invalid worker configuration.");
            Wire.Require(config.stack!=null&&config.stack.Count==11,"The exact reviewed stack is required.");
            var keys=new[]{"hostOSBuild","hostArchitecture","targetArchitecture","adkVersion","winPEVersion","dismVersion","dismExecutableSHA256","dismAPISHA256","signToolSHA256","patchEvidenceSHA256","compatibilityReviewSHA256"};
            // Eleven native fields; no arbitrary extra claim may be signed.
            Wire.Require(config.stack.Keys.OrderBy(x=>x,StringComparer.Ordinal).SequenceEqual(keys.OrderBy(x=>x,StringComparer.Ordinal)),"Unexpected stack fields.");
            foreach(string name in keys)Wire.Require(!String.IsNullOrEmpty(config.stack[name]),"Incomplete stack.");
            Wire.Require(config.stack["hostArchitecture"]=="x86_64"&&config.stack["targetArchitecture"]=="x86_64","Only reviewed x64 stacks are supported.");
            foreach(string name in keys.Where(x=>x.EndsWith("SHA256",StringComparison.Ordinal)))Wire.Require(Wire.IsDigest(config.stack[name]),"Invalid tool/evidence pin.");
            foreach(string digest in new[]{config.workerScriptSHA256,config.workerSourceSHA256,config.enrolledPublicKeySHA256,config.winPEImageSHA256})Wire.Require(Wire.IsDigest(digest),"Invalid worker pin.");
            using(var script=Paths.OpenImmutable(Root+@"\WindowsServicingWorker.ps1",1024*1024))Wire.Require(Paths.Hash(script)==config.workerScriptSHA256,"Worker script changed.");
            using(var source=Paths.OpenImmutable(Root+@"\WindowsServicingWorker.cs",4*1024*1024))Wire.Require(Paths.Hash(source)==config.workerSourceSHA256,"Worker source changed.");
            Wire.Require(!String.IsNullOrWhiteSpace(config.cngKeyName)&&config.cngKeyName.Length<=128,"Invalid provisioned key name.");
            return config;
        }
    }
    internal static RSACng OpenKey(WorkerConfiguration config) {
        var cng=CngKey.Open(config.cngKeyName,CngProvider.MicrosoftSoftwareKeyStorageProvider,CngKeyOpenOptions.MachineKey);
        try {
            Wire.Require(cng.IsMachineKey&&!cng.IsEphemeral&&cng.ExportPolicy==CngExportPolicies.None&&cng.AlgorithmGroup==CngAlgorithmGroup.Rsa,"A persisted nonexportable machine RSA key is required.");
            var rsa=new RSACng(cng);
            Wire.Require(rsa.KeySize==3072&&Wire.SHA(rsa.ExportRSAPublicKey())==config.enrolledPublicKeySHA256,"Worker public key does not match enrollment.");
            return rsa;
        } finally {cng.Dispose();}
    }
    internal static string Envelope(object value,RSACng key) {
        byte[] payload=Wire.Canonical(value);Wire.Require(payload.Length<=256*1024,"Worker evidence exceeds the native bound.");
        var signature=key.SignData(payload,HashAlgorithmName.SHA256,RSASignaturePadding.Pss);
        Wire.Require(signature.Length==384,"Unexpected signature size.");
        return Encoding.UTF8.GetString(Wire.Canonical(new {payload=Convert.ToBase64String(payload),signature=Convert.ToBase64String(signature)}));
    }
    static string Authenticate(WorkerConfiguration config,RSACng key,string id,string nonce,string hash) {
        Wire.Require(!File.Exists(Lease),"A retained servicing job needs authenticated Completion before another job can begin.");
        Wire.Require(!Directory.Exists(JobPath(id))&&!File.Exists(StatePath(id,nonce)),"An existing job is not adopted or overwritten.");
        Paths.CreateDirectoryExclusive(JobPath(id));
        var process=Process.GetCurrentProcess();
        var ledger=new Ledger{jobID=id,nonce=nonce,manifestSHA256=hash,expiresAt=Now+3600,contextSHA256="",
            ownerSID=CurrentSID,ownerPID=process.Id,ownerCreationTicks=process.StartTime.ToUniversalTime().Ticks,
            kernelJobName="Global\\IPXease.Servicing.Auth."+id+"."+nonce,disposition="authenticating"};
        // Challenge and admission exist before any API/provider can launch. A
        // failed Authenticate remains a recoverable owned operation, not a
        // forgotten process that a subsequent request could bypass.
        Paths.WriteExclusive(StatePath(id,nonce),Wire.Canonical(ledger));
        Paths.WriteExclusive(Lease,Wire.Canonical(Challenge(id,nonce,hash)));
        // Assign the signed endpoint before DISM API can create provider children.
        var job=KernelJob.AttachCurrent(ledger.kernelJobName);
        ledger.kernelJobAssigned=true;Save(ledger);
        var timer=job.Watch(TimeSpan.FromSeconds(60),null);
        try {
            Dictionary<string,string> stack;
            using(var tools=new Tools(config)) {stack=tools.ObserveStack();}
            job.WaitOnlyCurrent(TimeSpan.FromSeconds(10));
            var context=new {challenge=Challenge(id,nonce,hash),stack=stack,expiresAt=Now+3600};
            ledger.contextSHA256=Wire.Digest(context);ledger.expiresAt=context.expiresAt;ledger.disposition="authenticated";Save(ledger);
            var wire=Envelope(context,key);
            Paths.WriteExclusive(Path.Combine(JobPath(id),"authenticated-context.json"),Encoding.UTF8.GetBytes(wire));
            return wire;
        } finally {timer.Dispose();job.RetainUntilHostExit();}
    }
    static Ledger ReadLedger(string id,string nonce,string hash,bool allowAbsentTombstone=false) {
        if(!allowAbsentTombstone)Paths.RequireDirectory(JobPath(id));
        using(var f=Paths.OpenImmutable(StatePath(id,nonce),1024*1024)) {
            var ledger=JsonSerializer.Deserialize<Ledger>(Paths.ReadBytes(f,1024*1024));
            Wire.Require(ledger!=null&&ledger.schemaVersion==1&&ledger.jobID==id&&ledger.nonce==nonce&&ledger.manifestSHA256==hash&&ledger.ownerSID==CurrentSID,"The retained job challenge or owner does not match.");
            return ledger;
        }
    }
    static void Save(Ledger ledger){Paths.ReplacePrivate(StatePath(ledger.jobID,ledger.nonce),Wire.Canonical(ledger));}
    static string Cancel(string id,string nonce,string hash,RSACng key) {
        var ledger=ReadLedger(id,nonce,hash);
        string marker=Path.Combine(JobPath(id),"cancel.json");
        if(!File.Exists(marker))Paths.WriteExclusive(marker,Wire.Canonical(Challenge(id,nonce,hash)));
        else using(var f=Paths.OpenImmutable(marker,1024)){Wire.Require(Paths.ReadBytes(f,1024).SequenceEqual(Wire.Canonical(Challenge(id,nonce,hash))),"Cancellation marker mismatch.");}
        // A cancellation request is an acknowledgment only, not physical cleanup.
        return Envelope(new {challenge=Challenge(id,nonce,hash),cancellationRequested=true},key);
    }
    static string Service(WorkerConfiguration config,RSACng key,Ledger ledger) {
        Wire.Require(ledger.disposition=="authenticated"&&!ledger.physicalCompletionConfirmed&&ledger.expiresAt>Now,"The job cannot be serviced again or after expiry.");
        KernelJob.RequireExactProcessExited(ledger.ownerPID,ledger.ownerCreationTicks);
        Wire.Require(ledger.kernelJobAssigned,"Authentication worker ownership is incomplete.");KernelJob.RequireJobExited(ledger.kernelJobName);
        using(var lease=Paths.OpenImmutable(Lease,1024))Wire.Require(Paths.ReadBytes(lease,1024).SequenceEqual(Wire.Canonical(Challenge(ledger.jobID,ledger.nonce,ledger.manifestSHA256))),"Another retained job owns admission.");
        var process=Process.GetCurrentProcess();
        ledger.ownerPID=process.Id;ledger.ownerCreationTicks=process.StartTime.ToUniversalTime().Ticks;
        ledger.kernelJobName="Global\\IPXease.Servicing.Service."+ledger.jobID+"."+ledger.nonce;
        ledger.disposition="running";Save(ledger); // durable before any launch/mount
        var job=KernelJob.AttachCurrent(ledger.kernelJobName);
        ledger.kernelJobAssigned=true;Save(ledger);
        string root=JobPath(ledger.jobID),cancel=Path.Combine(root,"cancel.json");
        int budget=(int)Math.Min(config.maximumServiceSeconds,ledger.expiresAt-Now);
        Wire.Require(budget>0,"The worker context expired.");
        var timer=job.Watch(TimeSpan.FromSeconds(budget),cancel);
        var held=new List<FileStream>();Tools tools=null;
        bool committed=false,settled=false;
        try {
            using(var request=Paths.OpenImmutable(Path.Combine(root,"request.json"),1024*1024)) {
                byte[] bytes=Paths.ReadBytes(request,1024*1024);
                Wire.Require(Wire.SHA(bytes)==ledger.manifestSHA256,"The transferred manifest hash differs from the authenticated challenge.");
                using(var doc=JsonDocument.Parse(bytes)) {
                    var manifest=doc.RootElement;
                    Wire.Require(Wire.Canonical(manifest).SequenceEqual(bytes),"The request must use the native canonical JSON encoding.");
                    var files=ValidateManifest(manifest,ledger);
                    JsonElement authenticatedContext=default(JsonElement);
                    using(var c=Paths.OpenImmutable(Path.Combine(root,"context-envelope.json"),1024*1024)) {
                        byte[] received=Paths.ReadBytes(c,1024*1024);
                        using(var original=Paths.OpenImmutable(Path.Combine(root,"authenticated-context.json"),1024*1024))
                            Wire.Require(received.SequenceEqual(Paths.ReadBytes(original,1024*1024)),"The authenticated context envelope changed.");
                        using(var contextDoc=JsonDocument.Parse(received)) {
                            var e=contextDoc.RootElement;Wire.ExactKeys(e,"payload","signature");
                            byte[] payload=Convert.FromBase64String(e.GetProperty("payload").GetString()),signature=Convert.FromBase64String(e.GetProperty("signature").GetString());
                            Wire.Require(key.VerifyData(payload,signature,HashAlgorithmName.SHA256,RSASignaturePadding.Pss)&&Wire.SHA(payload)==ledger.contextSHA256,"Context signature mismatch.");
                            using(var parsed=JsonDocument.Parse(payload)) {
                                authenticatedContext=parsed.RootElement.Clone();
                                Wire.Require(Wire.Canonical(authenticatedContext).SequenceEqual(payload),"The retained context is not canonical.");
                                Wire.ExactKeys(authenticatedContext,"challenge","stack","expiresAt");
                                var challenge=authenticatedContext.GetProperty("challenge");Wire.ExactKeys(challenge,"jobID","nonce","manifestSHA256");
                                Wire.Require(Wire.Text(challenge,"jobID")==ledger.jobID&&Wire.Text(challenge,"nonce")==ledger.nonce&&Wire.Text(challenge,"manifestSHA256")==ledger.manifestSHA256,
                                    "The signed context challenge does not match the retained job.");
                                Wire.Require(authenticatedContext.GetProperty("expiresAt").GetInt64()==ledger.expiresAt&&ledger.expiresAt>Now,"The signed context expiry changed or expired.");
                            }
                        }
                    }
                    long sourceBytes=0;
                    for(int fileIndex=0;fileIndex<files.Count;fileIndex++) {
                        var file=files[fileIndex];
                        // Role, not spelling, determines the namespace. A
                        // driver payload named input.wim is still a driver file.
                        string path=Paths.Beneath(root,Wire.ServicingInputPath(fileIndex,file.relativePath));
                        var h=Paths.OpenImmutable(path,file.byteCount);held.Add(h);
                        Wire.Require(h.Length==file.byteCount&&Paths.Hash(h)==file.sha256,"A transferred input differs from its exact manifest identity.");sourceBytes+=h.Length;
                    }
                    var input=held[0];string before=Paths.Hash(input);
                    var drive=new DriveInfo(Path.GetPathRoot(root));
                    Wire.Require(drive.AvailableFreeSpace>=sourceBytes+input.Length+10L*1024*1024*1024,"Keep the ten-GiB reserve for derived copy and bounded servicing work.");
                    string work=Path.Combine(root,"work");Paths.CreateDirectoryExclusive(work);
                    string mount=Path.Combine(work,"mount"),scratch=Path.Combine(work,"scratch"),output=Path.Combine(root,"derived.wim");
                    Paths.CreateDirectoryExclusive(mount);Paths.CreateDirectoryExclusive(scratch);
                    using(var derived=new FileStream(output,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {input.Position=0;input.CopyTo(derived,1024*1024);derived.Flush(true);input.Position=0;}
                    tools=new Tools(config);
                    var observedStack=tools.ObserveStack();
                    Wire.Require(Wire.Digest(observedStack)==Wire.Digest(config.stack),"The provisioned compatibility stack drifted.");
                    Wire.RequireAuthenticatedStack(authenticatedContext.GetProperty("stack"),observedStack);
                    var target=manifest.GetProperty("target");tools.API.RequireImage(output,target);
                    ledger.imageIndex=target.GetProperty("index").GetInt32();Save(ledger);
                    Wire.Require(tools.API.OwnedMountCount(root)==0,"The new job has an unexpected existing mount.");
                    var signers=new List<object>();var installed=new List<object>();var verification=new List<object>();
                    var requestedIDs=HardwareIDs(manifest.GetProperty("scope").GetProperty("target").GetProperty("hardwareIDs"));
                    string log=Path.Combine(root,"dism.log");
                    // Write the possible-mount intent before DISM can act. A
                    // lost connection cannot turn an unknown mount into zero.
                    ledger.mountMayExist=true;Save(ledger);
                    tools.RunDISM(root,new[]{"/Mount-Image","/ImageFile:"+output,"/Index:"+ledger.imageIndex,"/MountDir:"+mount,"/CheckIntegrity"},cancel,TimeSpan.FromSeconds(budget));
                    tools.API.RequireOwnedMount(mount,output,ledger.imageIndex);
                    var existing=tools.API.Drivers(mount);
                    foreach(var package in manifest.GetProperty("packages").EnumerateArray()) {
                        CheckCancellation(cancel,ledger);
                        RequireFreshHardwareEvidence(manifest.GetProperty("scope"));
                        string inf=Paths.Beneath(Path.Combine(root,"drivers"),Wire.Text(package.GetProperty("inf"),"relativePath"));
                        string cat=Paths.Beneath(Path.Combine(root,"drivers"),Wire.Text(package.GetProperty("catalog"),"relativePath"));
                        var trust=tools.VerifyPackage(root,package,target,cancel);
                        signers.Add(trust);
                        tools.RunDISM(root,new[]{"/Image:"+mount,"/Add-Driver","/Driver:"+inf},cancel,TimeSpan.FromSeconds(budget));
                        // Inventory is typed, never parsed from localized DISM text.
                        var after=tools.API.Drivers(mount);
                        var added=after.Where(p=>!existing.Any(old=>old.PublishedName.Equals(p.PublishedName,StringComparison.OrdinalIgnoreCase))).ToArray();
                        Wire.Require(added.Length==1&&!added[0].InBox&&added[0].DriverSignature!=1,"The exact package did not produce one published OEM driver. Already installed or ambiguous packages need another selection.");
                        // DISM reports Unknown for some non-boot-critical drivers;
                        // independent target-OS SignTool and online chain proof
                        // already succeeded. Unknown alone never supplies trust.
                        string oem=added[0].PublishedName;
                        Wire.Require(System.Text.RegularExpressions.Regex.IsMatch(oem,@"\Aoem[0-9]+\.inf\z",System.Text.RegularExpressions.RegexOptions.IgnoreCase),"Unexpected published driver name.");
                        Wire.Require(Path.GetFileName(added[0].OriginalFileName).Equals(Path.GetFileName(inf),StringComparison.OrdinalIgnoreCase),"The published OEM driver differs from the selected INF.");
                        var applicable=tools.API.DriverHardwareIDs(mount,oem);
                        var wanted=HardwareIDs(package.GetProperty("hardwareIDs")).Intersect(requestedIDs,StringComparer.Ordinal).OrderBy(x=>x,StringComparer.Ordinal).ToArray();
                        var actual=applicable.Intersect(requestedIDs,StringComparer.Ordinal).OrderBy(x=>x,StringComparer.Ordinal).ToArray();
                        Wire.Require(actual.SequenceEqual(wanted,StringComparer.Ordinal)&&actual.Length>0,"Installed DISM hardware/architecture applicability differs from the selected package.");
                        var proof=new {packageID=Wire.ID(Wire.Text(package,"id")),closureSHA256=Wire.Text(package,"closureSHA256"),publishedINF=oem,hardwareIDs=actual,target=target};
                        installed.Add(proof);verification.Add(new {signer=trust,installed=proof});existing=after;
                    }
                    RequireFreshHardwareEvidence(manifest.GetProperty("scope"));
                    tools.RunDISM(root,new[]{"/Unmount-Image","/MountDir:"+mount,"/Commit","/CheckIntegrity"},cancel,TimeSpan.FromSeconds(budget));
                    Wire.Require(tools.API.OwnedMountCount(root)==0,"DISM did not confirm removal of the owned WIM mount.");
                    ledger.mountMayExist=false;Save(ledger);committed=true;
                    tools.API.RequireImage(output,target);
                    for(int i=0;i<files.Count;i++)Wire.Require(Paths.Hash(held[i])==files[i].sha256,"A servicing source changed while mounted.");
                    string afterInput=Paths.Hash(input);Wire.Require(afterInput==before,"The original WIM changed.");
                    Paths.WriteExclusive(Path.Combine(root,"driver-verification.json"),Wire.Canonical(new {challenge=Challenge(ledger.jobID,ledger.nonce,ledger.manifestSHA256),target=target,packages=verification}));
                    var outputFact=FileFact(root,"derived.wim",MaxWIM);
                    Wire.Require(outputFact.sha256!=before,"Servicing produced no distinct derived WIM.");
                    var logs=new[]{FileFact(root,"dism.log",16*1024*1024),FileFact(root,"driver-verification.json",16*1024*1024)};
                    tools.Dispose();tools=null;
                    job.WaitOnlyCurrent(TimeSpan.FromSeconds(10));
                    RequireFreshHardwareEvidence(manifest.GetProperty("scope"));CheckCancellation(cancel,ledger);
                    // This records children settled, but Completion separately
                    // proves this exact service host itself has physically exited.
                    ledger.disposition="completed";ledger.exitCode=0;Save(ledger);settled=true;
                    return Envelope(new {challenge=Challenge(ledger.jobID,ledger.nonce,ledger.manifestSHA256),contextSHA256=ledger.contextSHA256,
                        inputSHA256Before=before,inputSHA256After=afterInput,output=outputFact,target=target,signers=signers,installedDrivers=installed,logs=logs},key);
                }
            }
        } catch {
            ledger.disposition=File.Exists(cancel)?"cancelled":"failed";ledger.exitCode=1;
            // Cleanup is scoped to the recorded copy, never global /Cleanup-Wim.
            if(tools!=null) {
                try {DiscardOwnedMount(tools,ledger,TimeSpan.FromSeconds(120));ledger.mountMayExist=false;}
                catch {ledger.mountMayExist=true;}
                try{tools.Dispose();tools=null;}catch{}
            }
            try {job.WaitOnlyCurrent(TimeSpan.FromSeconds(10));Save(ledger);settled=true;}catch{}
            throw;
        } finally {
            foreach(var h in held)h.Dispose();
            if(tools!=null)try{tools.Dispose();}catch{}
            timer.Dispose();
            // Never close the final kill-on-close handle while this host needs
            // to write stdout. The OS closes it at host exit and kills leftovers.
            job.RetainUntilHostExit();
            if(!settled) { /* retained ledger is reconciled by Completion */ }
            if(!committed) { /* failed derived bytes stay unqualified, never originals */ }
        }
    }
    static string Completion(WorkerConfiguration config,RSACng key,Ledger ledger) {
        if(ledger.ownerPID!=0) {
            KernelJob.RequireExactProcessExited(ledger.ownerPID,ledger.ownerCreationTicks);
            if(ledger.kernelJobAssigned)KernelJob.RequireJobExited(ledger.kernelJobName);
        }
        Wire.Require(ledger.disposition!="authenticated"||File.Exists(Path.Combine(JobPath(ledger.jobID),"cancel.json")),"An authenticated job has not been serviced or cancelled.");
        var inspection=KernelJob.AttachCurrent("Global\\IPXease.Servicing.Completion."+ledger.jobID+"."+ledger.nonce+"."+Guid.NewGuid().ToString("N"));
        var timer=inspection.Watch(TimeSpan.FromSeconds(120),null);
        try {
            using(var tools=new Tools(config)) {
                // Failure, abrupt transport exit and cancellation all recover
                // through the same exact recorded mount identity.
                DiscardOwnedMount(tools,ledger,TimeSpan.FromSeconds(90));
                Wire.Require(tools.API.OwnedMountCount(JobPath(ledger.jobID))==0,"Owned mount cleanup remains unconfirmed.");
            }
            inspection.WaitOnlyCurrent(TimeSpan.FromSeconds(10));
            if(ledger.disposition!="completed") {ledger.disposition=File.Exists(Path.Combine(JobPath(ledger.jobID),"cancel.json"))?"cancelled":"failed";ledger.exitCode=1;}
            ledger.mountMayExist=false;ledger.physicalCompletionConfirmed=true;Save(ledger);
            if(File.Exists(Lease)) {
                using(var f=Paths.OpenImmutable(Lease,1024))Wire.Require(Paths.ReadBytes(f,1024).SequenceEqual(Wire.Canonical(Challenge(ledger.jobID,ledger.nonce,ledger.manifestSHA256))),"The global lease changed; do not release another job.");
                File.Delete(Lease);
            }
            return Envelope(new {challenge=Challenge(ledger.jobID,ledger.nonce,ledger.manifestSHA256),disposition=ledger.disposition,processExitCode=ledger.exitCode,activeMountCount=0},key);
        } finally {timer.Dispose();inspection.RetainUntilHostExit();}
    }
    static string AbsentCompletion(WorkerConfiguration config,RSACng key,string id,string nonce,string hash) {
        Wire.Require(Paths.IsStrictlyAbsent(Lease)&&Paths.IsStrictlyAbsent(JobPath(id)),"Absent-job recovery cannot adopt retained or malformed state.");
        bool stateAbsent=Paths.IsStrictlyAbsent(StatePath(id,nonce));
        Ledger tombstone=null;
        if(!stateAbsent) {
            tombstone=ReadLedger(id,nonce,hash,true);
            Wire.Require(tombstone.physicalCompletionConfirmed&&tombstone.disposition=="failed"&&tombstone.ownerPID==0&&!tombstone.kernelJobAssigned&&!tombstone.mountMayExist&&tombstone.exitCode==1,"An existing record is not the exact absent-job tombstone.");
        }
        // The admission mutex is held by Execute. Every work action creates its
        // exact directory before touching DISM, and all child processes belong
        // to these fixed, no-breakaway kernel jobs. Busy/unknown is not absence.
        KernelJob.RequireJobExited("Global\\IPXease.Servicing.Auth."+id+"."+nonce);
        KernelJob.RequireJobExited("Global\\IPXease.Servicing.Service."+id+"."+nonce);
        var inspection=KernelJob.AttachCurrent("Global\\IPXease.Servicing.Absent."+id+"."+nonce);
        var timer=inspection.Watch(TimeSpan.FromSeconds(60),null);
        try {
            using(var tools=new Tools(config))Wire.Require(tools.API.Mounts().Length==0,"The independent global mount audit is not empty; absent-job cleanup remains unconfirmed.");
            inspection.WaitOnlyCurrent(TimeSpan.FromSeconds(10));
            Wire.Require(Paths.IsStrictlyAbsent(Lease)&&Paths.IsStrictlyAbsent(JobPath(id)),"The absent job appeared during recovery.");
            if(stateAbsent) {
                // Prevent a delayed Authenticate with this exact nonce from
                // starting after signed absence releases native admission.
                tombstone=new Ledger{jobID=id,nonce=nonce,manifestSHA256=hash,ownerSID=CurrentSID,contextSHA256="",disposition="failed",exitCode=1,physicalCompletionConfirmed=true};
                Paths.WriteExclusive(StatePath(id,nonce),Wire.Canonical(tombstone));
            }
            return Envelope(new {challenge=Challenge(id,nonce,hash),disposition="failed",processExitCode=1,activeMountCount=0},key);
        } finally {timer.Dispose();inspection.RetainUntilHostExit();}
    }
    static void DiscardOwnedMount(Tools tools,Ledger ledger,TimeSpan timeout) {
        string root=JobPath(ledger.jobID),mount=Path.Combine(root,"work","mount"),image=Path.Combine(root,"derived.wim");
        var mounts=tools.API.Mounts().Where(x=>Paths.IsBeneath(root,x.MountPath)||Paths.IsBeneath(root,x.ImageFilePath)).ToArray();
        if(mounts.Length==0)return;
        Wire.Require(mounts.Length==1&&ledger.imageIndex>0&&Paths.Same(mounts[0].MountPath,mount)&&Paths.Same(mounts[0].ImageFilePath,image)&&mounts[0].ImageIndex==ledger.imageIndex,"An unexpected mount identity blocks cleanup.");
        Paths.RequireDirectory(Path.Combine(root,"work"));
        tools.RunDISM(root,new[]{"/Unmount-Image","/MountDir:"+mount,"/Discard"},null,timeout);
        Wire.Require(tools.API.OwnedMountCount(root)==0,"Discard did not remove the exact owned mount.");
    }
    static void CheckCancellation(string path,Ledger ledger) {
        Wire.Require(ledger.expiresAt>Now,"The worker context expired.");
        if(File.Exists(path))throw new OperationCanceledException("The exact servicing job was cancelled.");
    }
    public sealed class FileDescription {
        public string relativePath {get;set;}
        public long byteCount {get;set;}
        public string sha256 {get;set;}
    }
    static FileDescription FileFact(string root,string name,long max) {
        using(var h=Paths.OpenImmutable(Paths.Beneath(root,name),max))return new FileDescription{relativePath=name,byteCount=h.Length,sha256=Paths.Hash(h)};
    }
    static string[] HardwareIDs(JsonElement e) {
        Wire.Require(e.ValueKind==JsonValueKind.Array&&e.GetArrayLength()>0&&e.GetArrayLength()<=256,"Invalid hardware inventory.");
        var values=e.EnumerateArray().Select(v=>v.GetString()).ToArray();
        Wire.Require(values.All(s=>!String.IsNullOrEmpty(s)&&s.Length<=160&&s.All(c=>c<=127&&!Char.IsWhiteSpace(c)&&!Char.IsControl(c))&&s==s.ToUpperInvariant()),"Hardware IDs must be canonical bounded ASCII.");
        Wire.Require(values.Distinct(StringComparer.Ordinal).Count()==values.Length,"Duplicate hardware IDs.");return values;
    }
    static List<FileDescription> ValidateManifest(JsonElement m,Ledger ledger) {
        Wire.ExactKeys(m,"schemaVersion","jobID","scope","input","target","packages");
        Wire.Require(m.GetProperty("schemaVersion").GetInt32()==1&&Wire.ID(Wire.Text(m,"jobID"))==ledger.jobID,"Unsupported manifest/job identity.");
        var scope=m.GetProperty("scope");Wire.ExactKeys(scope,"imageID","profileID","catalogRevision","generationID","hardwareEvidenceSHA256","hardwareEvidenceProvenance","hardwareEvidenceReviewedAt","hardwareEvidenceExpiresAt","sourceImageSHA256","sourceImageByteCount","sourceProfileRevision","target");
        Wire.ID(Wire.Text(scope,"imageID"));Wire.ID(Wire.Text(scope,"profileID"));Wire.ID(Wire.Text(scope,"generationID"));
        Wire.Require(scope.GetProperty("catalogRevision").GetUInt64()>0&&scope.GetProperty("catalogRevision").GetUInt64()<=long.MaxValue&&Wire.IsDigest(Wire.Text(scope,"hardwareEvidenceSHA256")),"Invalid source scope.");
        RequireFreshHardwareEvidence(scope);Wire.RequireSourceImageBinding(scope);
        var inventory=scope.GetProperty("target");Wire.ExactKeys(inventory,"architecture","operatingSystem","hardwareIDs");
        Wire.Require(Wire.Text(inventory,"architecture")=="x86_64","Only x64 target inventory is supported.");
        string os=Wire.Text(inventory,"operatingSystem");var wanted=HardwareIDs(inventory.GetProperty("hardwareIDs"));
        var target=m.GetProperty("target");Wire.ExactKeys(target,"index","architecture","build","servicingBuild","edition","imageName","installationType");
        Wire.Require(target.GetProperty("index").GetInt32()>0&&Wire.Text(target,"architecture")=="x86_64"&&target.GetProperty("build").GetUInt32()>=10240,"Invalid target WIM.");
        target.GetProperty("servicingBuild").GetUInt32();Wire.Text(target,"edition");Wire.Text(target,"imageName");
        Wire.Require(new[]{"Client","WindowsPE"}.Contains(Wire.Text(target,"installationType")),"Only offline client/WinPE images are supported.");
        var input=ReadFile(m.GetProperty("input"),MaxWIM);Wire.Require(input.relativePath=="input.wim","Only input.wim may be serviced.");
        var files=new List<FileDescription>{input};var folded=new Dictionary<string,FileDescription>(StringComparer.OrdinalIgnoreCase);
        var ids=new HashSet<string>(StringComparer.Ordinal);var covered=new HashSet<string>(StringComparer.Ordinal);long total=0;
        var packages=m.GetProperty("packages");Wire.Require(packages.ValueKind==JsonValueKind.Array&&packages.GetArrayLength()>0&&packages.GetArrayLength()<=64,"Invalid package count.");
        foreach(var p in packages.EnumerateArray()) {
            Wire.ExactKeys(p,"id","sourceID","inf","catalog","payload","hardwareIDs","operatingSystems","provider","provenance","license","closureSHA256");
            Wire.Require(ids.Add(Wire.ID(Wire.Text(p,"id"))),"Duplicate package.");Wire.ID(Wire.Text(p,"sourceID"));
            foreach(var k in new[]{"provider","provenance","license"})Wire.Text(p,k);
            var closure=new List<FileDescription>{ReadFile(p.GetProperty("inf"),MaxDrivers),ReadFile(p.GetProperty("catalog"),MaxDrivers)};
            Wire.Require(closure[0].relativePath.EndsWith(".inf",StringComparison.OrdinalIgnoreCase)&&closure[1].relativePath.EndsWith(".cat",StringComparison.OrdinalIgnoreCase),"INF/CAT extensions are required.");
            var payload=p.GetProperty("payload");Wire.Require(payload.ValueKind==JsonValueKind.Array&&payload.GetArrayLength()>0&&payload.GetArrayLength()<=256,"Invalid payload closure.");
            closure.AddRange(payload.EnumerateArray().Select(x=>ReadFile(x,MaxDrivers)));
            Wire.Require(closure.Select(f=>f.relativePath).Distinct(StringComparer.OrdinalIgnoreCase).Count()==closure.Count,"Duplicate package closure path.");
            string digest=Wire.Text(p,"closureSHA256");Wire.Require(Wire.IsDigest(digest)&&Wire.Digest(closure.OrderBy(f=>f.relativePath,StringComparer.Ordinal).ToArray())==digest,"The selected closure hash does not match its bytes.");
            var matching=HardwareIDs(p.GetProperty("hardwareIDs")).Intersect(wanted,StringComparer.Ordinal).ToArray();Wire.Require(matching.Length>0,"The selected package covers no requested hardware.");foreach(var h in matching)covered.Add(h);
            var systems=p.GetProperty("operatingSystems");Wire.Require(systems.ValueKind==JsonValueKind.Array&&systems.GetArrayLength()>0&&systems.GetArrayLength()<=32&&systems.EnumerateArray().Any(x=>x.GetString()==os),"The selected package OS constraints do not match.");
            foreach(var file in closure) {
                FileDescription old;
                if(folded.TryGetValue(file.relativePath,out old))Wire.Require(old.relativePath==file.relativePath&&old.byteCount==file.byteCount&&old.sha256==file.sha256,"Conflicting driver path declaration.");
                else {folded.Add(file.relativePath,file);files.Add(file);total+=file.byteCount;Wire.Require(total<=MaxDrivers&&folded.Count<=1024,"Driver closure exceeds the bounded budget.");}
            }
        }
        Wire.Require(covered.SetEquals(wanted),"The closure does not cover every requested hardware ID.");
        // Files outside this manifest are not passed to DISM: each /Driver is a
        // single selected INF, and its package directory is checked below.
        var driverRoot=Path.Combine(JobPath(ledger.jobID),"drivers");Paths.RequireDirectory(driverRoot);
        var actual=Paths.EnumerateRegularFiles(driverRoot).Select(p=>Path.GetRelativePath(driverRoot,p).Replace('\\','/')).ToHashSet(StringComparer.Ordinal);
        Wire.Require(actual.SetEquals(folded.Keys),"The transferred driver directory contains files outside the exact closure.");return files;
    }
    static FileDescription ReadFile(JsonElement e,long max) {
        Wire.ExactKeys(e,"relativePath","byteCount","sha256");string relative=Wire.Text(e,"relativePath");Paths.ValidateRelative(relative);
        long size=e.GetProperty("byteCount").GetInt64();string hash=Wire.Text(e,"sha256");Wire.Require(size>0&&size<=max&&Wire.IsDigest(hash),"Invalid exact file identity.");
        return new FileDescription{relativePath=relative,byteCount=size,sha256=hash};
    }
    static void RequireFreshHardwareEvidence(JsonElement scope) {
        Wire.Text(scope,"hardwareEvidenceProvenance");
        long reviewed=scope.GetProperty("hardwareEvidenceReviewedAt").GetInt64(),expires=scope.GetProperty("hardwareEvidenceExpiresAt").GetInt64();
        Wire.Require(reviewed>0&&reviewed>=Now-3600&&reviewed<=Now+60&&expires>Now&&expires>reviewed&&expires-reviewed<=3600,"The operator-reviewed hardware evidence expired or its provenance/time bounds are invalid.");
        // Manual inventory is accepted as reviewed input, never represented as
        // physical discovery or actual hardware acceptance.
    }
}

internal sealed class Tools:IDisposable {
    readonly WorkerConfiguration config;
    readonly List<FileStream> pins=new List<FileStream>();
    public readonly DismAPI API;
    public Tools(WorkerConfiguration config) {
        this.config=config;
        try {
            Pin(config.dismPath,config.stack["dismExecutableSHA256"],64*1024*1024,true);
            Pin(config.dismAPIPath,config.stack["dismAPISHA256"],64*1024*1024,true);
            Pin(config.signToolPath,config.stack["signToolSHA256"],64*1024*1024,true);
            Pin(config.patchEvidencePath,config.stack["patchEvidenceSHA256"],16*1024*1024,false);
            Pin(config.compatibilityReviewPath,config.stack["compatibilityReviewSHA256"],16*1024*1024,false);
            Wire.Require(Path.GetFileName(config.dismPath).Equals("dism.exe",StringComparison.OrdinalIgnoreCase)&&Path.GetFileName(config.dismAPIPath).Equals("DismApi.dll",StringComparison.OrdinalIgnoreCase)&&Path.GetFileName(config.signToolPath).Equals("signtool.exe",StringComparison.OrdinalIgnoreCase),"Only fixed reviewed servicing/signature tools are supported.");
            Paths.RequireDirectory(Path.GetDirectoryName(config.dismPath));Paths.RequireDirectory(Path.GetDirectoryName(config.dismAPIPath));Paths.RequireDirectory(Path.GetDirectoryName(config.signToolPath));
            Wire.Require(Paths.Same(Path.GetDirectoryName(config.dismPath),Path.GetDirectoryName(config.dismAPIPath)),"DISM executable and API must belong to the same protected reviewed kit directory.");
            API=new DismAPI(config.dismAPIPath);
        } catch {foreach(var f in pins)f.Dispose();throw;}
    }
    void Pin(string path,string hash,long max,bool pe) {
        Wire.Require(Path.IsPathFullyQualified(path)&&!path.StartsWith("\\\\",StringComparison.Ordinal),"Tool/evidence paths must be local preprovisioned absolute paths.");
        var h=Paths.OpenImmutable(path,max);pins.Add(h);
        Wire.Require(Paths.Hash(h)==hash,"An exact tool or reviewed evidence pin changed.");
        if(pe) {
            h.Position=0;using(var reader=new BinaryReader(h,Encoding.UTF8,true)) {
                Wire.Require(reader.ReadUInt16()==0x5a4d,"A tool is not a PE binary.");h.Position=0x3c;uint offset=reader.ReadUInt32();
                Wire.Require(offset<=h.Length-24,"Invalid PE header offset.");h.Position=offset;
                Wire.Require(reader.ReadUInt32()==0x00004550&&reader.ReadUInt16()==0x8664,"Only native x64 tools are supported.");
            }h.Position=0;
        }
    }
    public Dictionary<string,string> ObserveStack() {
        var observed=new Dictionary<string,string>(config.stack,StringComparer.Ordinal);
        var version=new Native.OSVersion{size=(uint)Marshal.SizeOf<Native.OSVersion>()};
        Wire.Require(Native.RtlGetVersion(ref version)==0,"Cannot observe the actual Windows host version.");
        using(var registry=RegistryKey.OpenBaseKey(RegistryHive.LocalMachine,RegistryView.Registry64))
        using(var key=registry.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion",false)) {
            object ubr=key==null?null:key.GetValue("UBR");Wire.Require(ubr is int&&((int)ubr)>=0,"Cannot observe the installed servicing build.");
            observed["hostOSBuild"]=version.major+"."+version.minor+"."+version.build+"."+(int)ubr;
        }
        observed["hostArchitecture"]=RuntimeInformation.OSArchitecture==Architecture.X64?"x86_64":"unsupported";
        observed["targetArchitecture"]="x86_64";
        observed["dismVersion"]=FileVersionInfo.GetVersionInfo(config.dismPath).FileVersion;
        // Observe the preselected installed ADK product registration rather than
        // relabeling DISM's file version as an ADK installation version.
        Guid adkProduct;
        Wire.Require(Guid.TryParse(config.adkUninstallKey,out adkProduct)&&adkProduct!=Guid.Empty,"An exact installed ADK product registration is required.");
        var versions=new List<string>();
        foreach(var view in new[]{RegistryView.Registry32,RegistryView.Registry64})
        using(var registry=RegistryKey.OpenBaseKey(RegistryHive.LocalMachine,view))
        using(var product=registry.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\"+config.adkUninstallKey,false)) {
            if(product==null)continue;
            string name=product.GetValue("DisplayName") as string,value=product.GetValue("DisplayVersion") as string;
            Wire.Require(name!=null&&name.Contains("Assessment and Deployment Kit",StringComparison.OrdinalIgnoreCase)&&!String.IsNullOrWhiteSpace(value),"The configured installed product is not the Windows ADK.");versions.Add(value);
        }
        Wire.Require(versions.Count>0&&versions.Distinct(StringComparer.Ordinal).Count()==1,"The installed ADK registration is absent or ambiguous.");
        observed["adkVersion"]=versions[0];
        using(var pe=Paths.OpenImmutable(config.winPEImagePath,16L*1024*1024*1024)) {
            Wire.Require(Paths.Hash(pe)==config.winPEImageSHA256,"The pinned WinPE kit image changed.");
            var image=API.Images(config.winPEImagePath).SingleOrDefault(x=>x.ImageIndex==config.winPEImageIndex);
            Wire.Require(image!=null&&image.Architecture==9&&image.MajorVersion==10&&image.MinorVersion==0,"The reviewed WinPE kit must contain the exact x64 Windows PE image.");
            Wire.Require(image.InstallationType=="WindowsPE","The configured WinPE image is not Windows PE.");
            observed["winPEVersion"]=image.MajorVersion+"."+image.MinorVersion+"."+image.Build+"."+image.SpBuild;
        }
        Wire.Require(Wire.Digest(observed)==Wire.Digest(config.stack),"Observed OS/tool/WinPE versions do not match the independently approved stack.");
        return observed;
    }
    public void RunDISM(string root,string[] arguments,string cancellation,TimeSpan timeout) {
        string scratch=Path.Combine(root,"work","scratch"),log=Path.Combine(root,"dism.log");
        Paths.RequireDirectory(scratch);
        Run(config.dismPath,new[]{"/English","/LogPath:"+log,"/LogLevel:3","/ScratchDir:"+scratch}.Concat(arguments).ToArray(),cancellation,timeout);
    }
    static void Run(string executable,string[] arguments,string cancellation,TimeSpan timeout) {
        // No shell and no input-selected executable. Every child inherits the
        // endpoint's no-breakaway kernel job before it can run.
        var info=new ProcessStartInfo(executable){UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true};
        foreach(string a in arguments)info.ArgumentList.Add(a);
        // Inherited SSH/user injection is not a tool loading/search authority.
        info.Environment.Clear();
        info.Environment["SystemRoot"]=Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        info.Environment["WINDIR"]=Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        info.Environment["PATH"]=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"System32");
        info.Environment["TEMP"]=Worker.Root+@"\scratch"; // preprovisioned private scratch, never the source/tool directory
        info.Environment["TMP"]=info.Environment["TEMP"];
        var started=Stopwatch.StartNew();
        using(var p=Process.Start(info)) {
            Wire.Require(p!=null,"A fixed tool did not launch.");
            var stdout=System.Threading.Tasks.Task.Run(()=>Drain(p.StandardOutput));
            var stderr=System.Threading.Tasks.Task.Run(()=>Drain(p.StandardError));
            while(!p.WaitForExit(100)) {
                if((cancellation!=null&&File.Exists(cancellation))||started.Elapsed>=timeout) {
                    // Terminating this tracked tool is not proof its descendants
                    // exited. The endpoint later queries the kernel job count.
                    p.Kill(true);Wire.Require(p.WaitForExit(10000),"The owned tool did not physically exit after cancellation.");
                    throw new OperationCanceledException("The bounded owned tool was cancelled or exceeded its deadline.");
                }
            }
            Wire.Require(System.Threading.Tasks.Task.WaitAll(new System.Threading.Tasks.Task[]{stdout,stderr},10000),"Owned tool output did not close after process exit.");
            Wire.Require(p.ExitCode==0,"The fixed tool failed or returned warnings (exit "+p.ExitCode+").");
        }
    }
    static void Drain(StreamReader stream) {
        var buffer=new char[4096];long count=0;int got;
        while((got=stream.Read(buffer,0,buffer.Length))>0){count+=got;Wire.Require(count<=16*1024*1024,"Owned tool output exceeded its bound.");}
    }
    public object VerifyPackage(string root,JsonElement package,JsonElement target,string cancellation) {
        string drivers=Path.Combine(root,"drivers"),catalog=Paths.Beneath(drivers,Wire.Text(package.GetProperty("catalog"),"relativePath"));
        string os="2:10.0."+target.GetProperty("build").GetUInt32();
        // /kp selects kernel-mode policy; /o binds the actual selected target.
        // /c forbids discovery/fallback to some unrelated installed catalog.
        Run(config.signToolPath,new[]{"verify","/kp","/all","/o",os,catalog},cancellation,TimeSpan.FromSeconds(120));
        var members=new[]{package.GetProperty("inf")}.Concat(package.GetProperty("payload").EnumerateArray());
        foreach(var member in members)Run(config.signToolPath,new[]{"verify","/kp","/all","/o",os,"/c",catalog,Paths.Beneath(drivers,Wire.Text(member,"relativePath"))},cancellation,TimeSpan.FromSeconds(120));
        // Read the actual bounded signed catalog as CMS/PKCS#7. This avoids
        // obsolete ambiguous X509 signed-file import while retaining signer
        // identity and the separate online trust check. SignTool above already
        // applied kernel/target-OS/catalog-membership policy to these bytes.
        var cms=new SignedCms();
        using(var catalogFile=Paths.OpenImmutable(catalog,16*1024*1024))cms.Decode(Paths.ReadBytes(catalogFile,16*1024*1024));
        cms.CheckSignature(true);
        Wire.Require(cms.SignerInfos.Count>0&&cms.SignerInfos.Count<=16,"The catalog has no bounded CMS signer set.");
        var certificate=cms.SignerInfos[0].Certificate;
        Wire.Require(certificate!=null,"The actual CMS signer certificate is absent.");
        using(var chain=new X509Chain()) {
            chain.ChainPolicy.ExtraStore.AddRange(cms.Certificates);
            DateTime now=DateTime.UtcNow;
            chain.ChainPolicy.RevocationMode=X509RevocationMode.Online;
            chain.ChainPolicy.RevocationFlag=X509RevocationFlag.ExcludeRoot;
            chain.ChainPolicy.VerificationFlags=X509VerificationFlags.NoFlag;
            chain.ChainPolicy.VerificationTime=now;
            chain.ChainPolicy.UrlRetrievalTimeout=TimeSpan.FromSeconds(15);
            Wire.Require(chain.Build(certificate)&&chain.ChainStatus.Length==0&&chain.ChainElements.Count>=2,"The catalog signer chain or online revocation status is not verified.");
            var certificates=chain.ChainElements.Cast<X509ChainElement>().Select(x=>x.Certificate).ToArray();
            Wire.Require(certificates.All(c=>c.NotBefore.ToUniversalTime()<=now&&c.NotAfter.ToUniversalTime()>now),"A catalog chain certificate is outside its current validity.");
            return new {packageID=Wire.ID(Wire.Text(package,"id")),closureSHA256=Wire.Text(package,"closureSHA256"),catalogSHA256=Wire.Text(package.GetProperty("catalog"),"sha256"),
                signerCertificateSHA256=Wire.SHA(certificate.RawData),rootCertificateSHA256=Wire.SHA(certificates[certificates.Length-1].RawData),target=target,status="verified",
                verificationPolicy="kernel-mode-catalog-membership-target-os-v1",revocationCheckedAt=DateTimeOffset.UtcNow.ToUnixTimeSeconds(),validUntil=new DateTimeOffset(certificates.Min(c=>c.NotAfter.ToUniversalTime())).ToUnixTimeSeconds()};
        }
    }
    public void Dispose(){if(API!=null)API.Dispose();foreach(var f in pins)f.Dispose();}
}

/// Inert production lifecycle policy, also exercised without native calls.
/// Failed shutdown poisons further API calls and retains the DLL plus tool pins
/// until host teardown; recovery uses a fresh Completion process.
public sealed class DismLifetimePolicy {
    enum State { Active,Closed,Uncertain }
    State state=State.Active;
    public bool CanReleaseLibrary {get{return state==State.Closed;}}
    public void RequireActive(){Wire.Require(state==State.Active,"DISM API lifetime is uncertain or closed; defer recovery to a fresh Completion process.");}
    public void Shutdown(Action shutdown) {
        RequireActive();
        try{shutdown();state=State.Closed;}catch{state=State.Uncertain;throw;}
    }
}

internal sealed class DismAPI:IDisposable {
    IntPtr library;
    DismLifetimePolicy lifetime;
    [UnmanagedFunctionPointer(CallingConvention.Winapi,CharSet=CharSet.Unicode)]delegate int Initialize(uint level,string log,string scratch);
    [UnmanagedFunctionPointer(CallingConvention.Winapi)]delegate int Shutdown();
    [UnmanagedFunctionPointer(CallingConvention.Winapi,CharSet=CharSet.Unicode)]delegate int Open(string root,string windows,string drive,out uint session);
    [UnmanagedFunctionPointer(CallingConvention.Winapi)]delegate int Close(uint session);
    [UnmanagedFunctionPointer(CallingConvention.Winapi)]delegate int Delete(IntPtr pointer);
    [UnmanagedFunctionPointer(CallingConvention.Winapi,CharSet=CharSet.Unicode)]delegate int GetImages(string image,out IntPtr list,out uint count);
    [UnmanagedFunctionPointer(CallingConvention.Winapi)]delegate int GetMounts(out IntPtr list,out uint count);
    [UnmanagedFunctionPointer(CallingConvention.Winapi)]delegate int GetDrivers(uint session,[MarshalAs(UnmanagedType.Bool)]bool all,out IntPtr list,out uint count);
    [UnmanagedFunctionPointer(CallingConvention.Winapi,CharSet=CharSet.Unicode)]delegate int GetDriverInfo(uint session,string driver,out IntPtr list,out uint count,out IntPtr package);
    Initialize initialize;Shutdown shutdown;Open open;Close close;Delete delete;
    GetImages getImages;GetMounts getMounts;GetDrivers getDrivers;GetDriverInfo getDriverInfo;
    T Export<T>(string name)where T:Delegate {
        var address=Native.GetProcAddress(library,name);Wire.Require(address!=IntPtr.Zero,"The pinned DISM API export is missing: "+name);return Marshal.GetDelegateForFunctionPointer<T>(address);
    }
    public DismAPI(string path) {
        Paths.RequireDirectory(Worker.Root+@"\scratch");
        // LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|LOAD_LIBRARY_SEARCH_SYSTEM32:
        // no application directory, current directory or ambient USER_DIRS.
        library=Native.LoadLibraryExW(path,IntPtr.Zero,0x100|0x800);
        if(library==IntPtr.Zero)throw new Win32Exception(Marshal.GetLastWin32Error(),"Cannot load the exact reviewed DISM API.");
        try {
            initialize=Export<Initialize>("DismInitialize");shutdown=Export<Shutdown>("DismShutdown");open=Export<Open>("DismOpenSession");close=Export<Close>("DismCloseSession");delete=Export<Delete>("DismDelete");
            getImages=Export<GetImages>("DismGetImageInfo");getMounts=Export<GetMounts>("DismGetMountedImageInfo");getDrivers=Export<GetDrivers>("DismGetDrivers");getDriverInfo=Export<GetDriverInfo>("DismGetDriverInfo");
            Check(initialize(2,Worker.Root+@"\worker-api.log",Worker.Root+@"\scratch"));lifetime=new DismLifetimePolicy();
        } catch {Native.FreeLibrary(library);library=IntPtr.Zero;throw;}
    }
    static void Check(int hr){if(hr!=0)throw new InvalidOperationException("The typed DISM API failed: 0x"+unchecked((uint)hr).ToString("x8"));}
    static T[] Copy<T>(IntPtr list,uint count)where T:struct {
        Wire.Require(count<=65536&&(count==0||list!=IntPtr.Zero),"The native DISM result exceeds its bound.");
        int stride=Marshal.SizeOf<T>();var result=new T[count];
        for(int i=0;i<result.Length;i++)result[i]=Marshal.PtrToStructure<T>(IntPtr.Add(list,checked(i*stride)));return result;
    }
    public sealed class Image {
        public uint ImageIndex,Architecture,MajorVersion,MinorVersion,Build,SpBuild;
        public string ImageName,EditionId,InstallationType;
    }
    [StructLayout(LayoutKind.Sequential)]struct ImageNative {
        public uint ImageType,ImageIndex;public IntPtr ImageName,ImageDescription;public ulong ImageSize;public uint Architecture;
        public IntPtr ProductName,EditionId,InstallationType,Hal,ProductType,ProductSuite;
        public uint MajorVersion,MinorVersion,Build,SpBuild,SpLevel,Bootable;public IntPtr SystemRoot,Language;
        public uint LanguageCount,DefaultLanguageIndex;public IntPtr CustomizedInfo;
    }
    public Image[] Images(string path) {
        lifetime.RequireActive();
        IntPtr p=IntPtr.Zero;uint count=0;
        try {Check(getImages(path,out p,out count));return Copy<ImageNative>(p,count).Select(x=>new Image{ImageIndex=x.ImageIndex,Architecture=x.Architecture,MajorVersion=x.MajorVersion,MinorVersion=x.MinorVersion,Build=x.Build,SpBuild=x.SpBuild,ImageName=String(x.ImageName),EditionId=String(x.EditionId),InstallationType=String(x.InstallationType)}).ToArray();}
        finally{if(p!=IntPtr.Zero)Check(delete(p));}
    }
    public void RequireImage(string path,JsonElement target) {
        var image=Images(path).SingleOrDefault(x=>x.ImageIndex==target.GetProperty("index").GetInt32());
        Wire.Require(image!=null&&image.Architecture==9&&image.MajorVersion==10&&image.MinorVersion==0&&image.Build==target.GetProperty("build").GetUInt32()&&image.SpBuild==target.GetProperty("servicingBuild").GetUInt32()&&image.EditionId==Wire.Text(target,"edition")&&image.ImageName==Wire.Text(target,"imageName")&&image.InstallationType==Wire.Text(target,"installationType"),"Actual WIM identity differs from the selected target.");
    }
    [StructLayout(LayoutKind.Sequential)]struct MountNative {public IntPtr MountPath,ImageFilePath;public uint ImageIndex,MountMode,MountStatus;}
    public sealed class Mounted {public string MountPath,ImageFilePath;public uint ImageIndex,MountMode,MountStatus;}
    public Mounted[] Mounts() {
        lifetime.RequireActive();
        IntPtr p=IntPtr.Zero;uint count=0;
        try{Check(getMounts(out p,out count));return Copy<MountNative>(p,count).Select(x=>new Mounted{MountPath=String(x.MountPath),ImageFilePath=String(x.ImageFilePath),ImageIndex=x.ImageIndex,MountMode=x.MountMode,MountStatus=x.MountStatus}).ToArray();}
        finally{if(p!=IntPtr.Zero)Check(delete(p));}
    }
    public int OwnedMountCount(string root){return Mounts().Count(x=>Paths.IsBeneath(root,x.MountPath)||Paths.IsBeneath(root,x.ImageFilePath));}
    public void RequireOwnedMount(string mount,string image,int index) {
        var list=Mounts().Where(x=>Paths.Same(x.MountPath,mount)||Paths.Same(x.ImageFilePath,image)).ToArray();
        Wire.Require(list.Length==1&&Paths.Same(list[0].MountPath,mount)&&Paths.Same(list[0].ImageFilePath,image)&&list[0].ImageIndex==index&&list[0].MountMode==0&&list[0].MountStatus==0,"The mounted WIM identity or state is unexpected.");
    }
    [StructLayout(LayoutKind.Sequential)]struct SystemTime {public ushort year,month,dayOfWeek,day,hour,minute,second,milliseconds;}
    [StructLayout(LayoutKind.Sequential)]struct PackageNative {
        public IntPtr PublishedName,OriginalFileName;[MarshalAs(UnmanagedType.Bool)]public bool InBox;
        public IntPtr CatalogFile,ClassName,ClassGuid,ClassDescription;[MarshalAs(UnmanagedType.Bool)]public bool BootCritical;
        public uint DriverSignature;public IntPtr ProviderName;public SystemTime Date;public uint MajorVersion,MinorVersion,Build,Revision;
    }
    public sealed class DriverPackage {public string PublishedName,OriginalFileName;public bool InBox;public uint DriverSignature;}
    public DriverPackage[] Drivers(string mount) {
        lifetime.RequireActive();
        uint session=0;bool opened=false;IntPtr p=IntPtr.Zero;uint count=0;
        try{Check(open(mount,null,null,out session));opened=true;Check(getDrivers(session,false,out p,out count));return Copy<PackageNative>(p,count).Select(x=>new DriverPackage{PublishedName=String(x.PublishedName),OriginalFileName=String(x.OriginalFileName),InBox=x.InBox,DriverSignature=x.DriverSignature}).ToArray();}
        finally{try{if(p!=IntPtr.Zero)Check(delete(p));}finally{if(opened)Check(close(session));}}
    }
    [StructLayout(LayoutKind.Sequential)]struct DriverNative {public IntPtr ManufacturerName,HardwareDescription,HardwareId;public uint Architecture;public IntPtr ServiceName,CompatibleIds,ExcludeIds;}
    public string[] DriverHardwareIDs(string mount,string publishedName) {
        lifetime.RequireActive();
        uint session=0;bool opened=false;IntPtr p=IntPtr.Zero,package=IntPtr.Zero;uint count=0;
        try {
            Check(open(mount,null,null,out session));opened=true;
            Check(getDriverInfo(session,publishedName,out p,out count,out package));
            Wire.Require(package!=IntPtr.Zero,"DISM did not identify the published package.");
            var summary=Marshal.PtrToStructure<PackageNative>(package);
            Wire.Require(String(summary.PublishedName).Equals(publishedName,StringComparison.OrdinalIgnoreCase)&&!summary.InBox,"DISM driver info is not bound to the published OEM package.");
            var ids=Copy<DriverNative>(p,count).Where(x=>x.Architecture==9).Select(x=>String(x.HardwareId).ToUpperInvariant()).Distinct(StringComparer.Ordinal).OrderBy(x=>x,StringComparer.Ordinal).ToArray();
            Wire.Require(ids.Length>0&&ids.Length<=65536,"DISM returned no applicable x64 hardware.");return ids;
        } finally {
            try{if(p!=IntPtr.Zero)Check(delete(p));}finally{try{if(package!=IntPtr.Zero)Check(delete(package));}finally{if(opened)Check(close(session));}}
        }
    }
    static string String(IntPtr pointer){if(pointer==IntPtr.Zero)return "";var s=Marshal.PtrToStringUni(pointer);Wire.Require(s!=null&&s.Length<=32768,"An API string exceeds its bound.");return s;}
    public void Dispose(){
        if(library==IntPtr.Zero)return;
        lifetime.Shutdown(()=>Check(shutdown()));
        Wire.Require(lifetime.CanReleaseLibrary,"DISM shutdown is unconfirmed; retain library and pinned bytes.");
        Wire.Require(Native.FreeLibrary(library),"The DISM API library could not be released.");library=IntPtr.Zero;
    }
}

internal static class Paths {
    static readonly string CurrentSID=WindowsIdentity.GetCurrent().User.Value;
    static readonly HashSet<string> Trusted=new HashSet<string>(new[]{"S-1-5-18","S-1-5-32-544",CurrentSID,
        "S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464"},StringComparer.Ordinal);
    public static bool Same(string a,string b){return Path.GetFullPath(a).TrimEnd('\\').Equals(Path.GetFullPath(b).TrimEnd('\\'),StringComparison.OrdinalIgnoreCase);}
    public static bool IsBeneath(string root,string path) {
        if(String.IsNullOrEmpty(path))return false;
        return Path.GetFullPath(path).StartsWith(Path.GetFullPath(root).TrimEnd('\\')+"\\",StringComparison.OrdinalIgnoreCase);
    }
    public static void ValidateRelative(string path) {
        Wire.Require(!String.IsNullOrEmpty(path)&&Encoding.UTF8.GetByteCount(path)<=512&&!Path.IsPathFullyQualified(path)&&!path.Contains('\\')&&!path.Contains(':')&&!path.Any(Char.IsControl),"Unsafe relative driver path.");
        foreach(string part in path.Split('/')) {
            var reserved=new[]{"CON","PRN","AUX","NUL"}.Concat(Enumerable.Range(1,9).Select(x=>"COM"+x)).Concat(Enumerable.Range(1,9).Select(x=>"LPT"+x));
            Wire.Require(part.Length>0&&!part.StartsWith(".",StringComparison.Ordinal)&&!part.EndsWith(".",StringComparison.Ordinal)&&!part.EndsWith(" ",StringComparison.Ordinal)&&part.IndexOfAny(new[]{'<','>','"','|','?','*'})<0&&!reserved.Contains(part.Split('.')[0].ToUpperInvariant()),"Unsafe Windows path component.");
        }
    }
    public static string Beneath(string root,string relative){ValidateRelative(relative);string path=Path.GetFullPath(Path.Combine(root,relative.Replace('/','\\')));Wire.Require(IsBeneath(root,path),"Relative path escaped its owned root.");return path;}
    static void CheckAncestors(string path) {
        var full=Path.GetFullPath(path);Wire.Require(!full.StartsWith("\\\\",StringComparison.Ordinal)&&Path.GetPathRoot(full).Length==3,"Only a local drive path is supported.");
        string current=Path.GetPathRoot(full);
        foreach(var component in full.Substring(current.Length).Split('\\').Where(p=>p.Length>0)) {
            current=Path.Combine(current,component);
            using(var h=Native.CreateFileW(current,0,FileShare.Read|FileShare.Write|FileShare.Delete,IntPtr.Zero,3,0x02000000|0x00200000,IntPtr.Zero)) {
                if(h.IsInvalid)throw new Win32Exception(Marshal.GetLastWin32Error(),"Cannot inspect a physical path component.");
                Native.FileInfo information;
                Wire.Require(Native.GetFileInformationByHandle(h,out information)&&(information.attributes&0x400)==0,"A physical path contains a reparse point.");
            }
        }
    }
    static void CheckACL(string path,bool directory) {
        FileSystemSecurity acl=directory?(FileSystemSecurity)new DirectoryInfo(path).GetAccessControl():new FileInfo(path).GetAccessControl();
        Wire.Require(Trusted.Contains(acl.GetOwner(typeof(SecurityIdentifier)).Value),"A servicing path has an untrusted owner.");
        foreach(FileSystemAccessRule rule in acl.GetAccessRules(true,true,typeof(SecurityIdentifier)))
            if(rule.AccessControlType==AccessControlType.Allow&&Wire.MutatesGuardedPath(rule.FileSystemRights,rule.PropagationFlags))
                Wire.Require(Trusted.Contains(rule.IdentityReference.Value),"An untrusted principal can mutate a servicing path.");
    }
    public static void RequireDirectory(string path){CheckAncestors(path);Wire.Require(Directory.Exists(path),"The provisioned directory is missing.");CheckACL(path,true);}
    public static bool IsStrictlyAbsent(string path) {
        RequireDirectory(Path.GetDirectoryName(path));
        using(var handle=Native.CreateFileW(path,0,FileShare.Read|FileShare.Write|FileShare.Delete,IntPtr.Zero,3,0x02000000|0x00200000,IntPtr.Zero)) {
            if(!handle.IsInvalid)return false;
            int error=Marshal.GetLastWin32Error();Wire.Require(error==2||error==3,"Path absence is unconfirmed; preserve the retained job.");return true;
        }
    }
    public static FileStream OpenImmutable(string path,long maximum,bool allowEmpty=false,bool reviewedSystemDLL=false) {
        CheckAncestors(path);CheckACL(path,false);
        // No write/delete sharing: this exact descriptor remains authoritative
        // through hashing/copy/servicing. Hard links and reparse files are rejected.
        var parents=new List<SafeFileHandle>();SafeFileHandle h=null;
        try {
            string parent=Path.GetPathRoot(Path.GetFullPath(path));
            foreach(string component in Path.GetFullPath(Path.GetDirectoryName(path)).Substring(parent.Length).Split('\\').Where(p=>p.Length>0)) {
                parent=Path.Combine(parent,component);
                var directory=Native.CreateFileW(parent,0x80,FileShare.Read|FileShare.Write,IntPtr.Zero,3,0x02000000|0x00200000,IntPtr.Zero);parents.Add(directory);
                Native.FileInfo metadata;
                Wire.Require(!directory.IsInvalid&&Native.GetFileInformationByHandle(directory,out metadata)&&(metadata.attributes&0x10)!=0&&(metadata.attributes&0x400)==0,"An immutable parent directory is linked or unavailable.");
            }
            h=Native.CreateFileW(path,0x80000000,FileShare.Read,IntPtr.Zero,3,0x00200000|0x08000000,IntPtr.Zero);
            if(h.IsInvalid)throw new Win32Exception(Marshal.GetLastWin32Error(),"Cannot open immutable servicing input.");
            Native.FileInfo info;
            if(reviewedSystemDLL)Wire.Require(Same(Path.GetDirectoryName(path),Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"System32"))&&
                new[]{"cabinet.dll","setupapi.dll"}.Contains(Path.GetFileName(path),StringComparer.OrdinalIgnoreCase),"Only explicitly pinned OS cabinet/INF APIs permit system hardlink topology.");
            Wire.Require(Native.GetFileInformationByHandle(h,out info)&&(info.attributes&(0x10|0x400))==0&&
                (reviewedSystemDLL?info.links>=1:info.links==1),"A servicing input is linked or special.");
            CheckACL(path,false);
            var file=new ImmutableFile(h,parents);
            Wire.Require((allowEmpty?file.Length>=0:file.Length>0)&&file.Length<=maximum,"A servicing file exceeds its bound.");return file;
        } catch {if(h!=null)h.Dispose();foreach(var p in parents)p.Dispose();throw;}
    }
    sealed class ImmutableFile:FileStream {
        readonly List<SafeFileHandle> parents;
        public ImmutableFile(SafeFileHandle file,List<SafeFileHandle> parents):base(file,FileAccess.Read,1024*1024,false){this.parents=parents;}
        protected override void Dispose(bool disposing){try{base.Dispose(disposing);}finally{if(disposing)foreach(var p in parents)p.Dispose();}}
    }
    public static byte[] ReadBytes(FileStream file,int maximum){Wire.Require(file.Length<=maximum,"Bounded JSON/file exceeded its limit.");file.Position=0;var data=new byte[(int)file.Length];file.ReadExactly(data);file.Position=0;return data;}
    public static string Hash(FileStream file){file.Position=0;var digest=SHA256.HashData(file);file.Position=0;return Convert.ToHexString(digest).ToLowerInvariant();}
    public static void CreateDirectoryExclusive(string path) {
        RequireDirectory(Path.GetDirectoryName(path));
        Wire.Require(!Directory.Exists(path)&&!File.Exists(path),"A destination already exists; no owned bytes are replaced.");
        if(!Native.CreateDirectoryW(path,IntPtr.Zero))throw new Win32Exception(Marshal.GetLastWin32Error(),"Cannot exclusively create an owned directory.");
        RequireDirectory(path);
    }
    public static void WriteExclusive(string path,byte[] bytes) {
        RequireDirectory(Path.GetDirectoryName(path));
        using(var f=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {f.Write(bytes);f.Flush(true);}
        CheckAncestors(path);CheckACL(path,false);
    }
    public static void ReplacePrivate(string path,byte[] bytes) {
        RequireDirectory(Path.GetDirectoryName(path));
        using(var existing=OpenImmutable(path,1024*1024)){} // no existing symlink/hardlink adoption
        string temporary=path+".new."+Guid.NewGuid().ToString("N");
        WriteExclusive(temporary,bytes);
        // Atomic same-volume replace. The preprovisioned state directory is
        // writable only by this dedicated owner, Administrators and SYSTEM.
        if(!Native.MoveFileExW(temporary,path,1|8))throw new Win32Exception(Marshal.GetLastWin32Error(),"Cannot durably replace the exact owned journal.");
        using(var result=OpenImmutable(path,1024*1024))Wire.Require(ReadBytes(result,1024*1024).SequenceEqual(bytes),"The durable ledger replacement did not persist its exact bytes.");
    }
    public static IEnumerable<string> EnumerateRegularFiles(string root) {
        var stack=new Stack<string>();stack.Push(root);int visited=0;
        while(stack.Count>0) {
            string directory=stack.Pop();RequireDirectory(directory);
            foreach(string entry in Directory.EnumerateFileSystemEntries(directory)) {
                Wire.Require(++visited<=2048,"The package tree exceeds its bound.");CheckAncestors(entry);
                if(Directory.Exists(entry))stack.Push(entry);else {using(var f=OpenImmutable(entry,4L*1024*1024*1024)){}yield return entry;}
            }
        }
    }
}

internal sealed class KernelJob {
    readonly IntPtr handle;
    KernelJob(IntPtr handle){this.handle=handle;}
    public static KernelJob AttachCurrent(string name) {
        IntPtr h=Native.CreateJobObjectW(IntPtr.Zero,name);int error=Marshal.GetLastWin32Error();
        if(h==IntPtr.Zero)throw new Win32Exception(error,"Cannot create the owned kernel job.");
        if(error==183){Native.CloseHandle(h);throw new InvalidOperationException("A kernel job identity already exists; do not adopt it.");}
        var job=new KernelJob(h);
        try {
            var limits=new Native.ExtendedLimits();limits.basic.limitFlags=0x2000; // KILL_ON_JOB_CLOSE; no breakaway flags
            Wire.Require(Native.SetInformationJobObject(h,9,ref limits,(uint)Marshal.SizeOf<Native.ExtendedLimits>()),"Cannot set non-breakaway job lifetime.");
            Wire.Require(Native.AssignProcessToJobObject(h,Native.GetCurrentProcess()),"Cannot admit the endpoint into its kernel job.");
            return job;
        } catch {Native.CloseHandle(h);throw;}
    }
    public Timer Watch(TimeSpan deadline,string cancellation) {
        var clock=Stopwatch.StartNew();
        return new Timer(_=>{
            if(clock.Elapsed>=deadline||(cancellation!=null&&File.Exists(cancellation))) {
                // Includes this host and every descendant. A timer never clears
                // admission or asserts cleanup; retained Completion must do that.
                Native.TerminateJobObject(handle,1);
            }
        },null,100,100);
    }
    uint Active() {
        Native.Accounting information;
        Wire.Require(Native.QueryInformationJobObject(handle,1,out information,(uint)Marshal.SizeOf<Native.Accounting>(),IntPtr.Zero),"Cannot query actual kernel job ownership.");return information.activeProcesses;
    }
    public void WaitOnlyCurrent(TimeSpan timeout) {
        var clock=Stopwatch.StartNew();
        while(true){uint count=Active();if(count==1)return;Wire.Require(count>0&&clock.Elapsed<timeout,"Owned descendants have not physically exited.");Thread.Sleep(25);}
    }
    public void RetainUntilHostExit(){GC.KeepAlive(this);} // raw handle intentionally stays open until OS host teardown
    public static void RequireExactProcessExited(int pid,long birth) {
        Wire.Require(pid>0&&birth>0,"A retained service process identity is incomplete.");
        Process process;
        try{process=Process.GetProcessById(pid);}catch(ArgumentException){return;}
        using(process) {
            // Access denied or an unreadable birth time stays uncertain. A
            // different birth proves the old PID exited and never authorizes
            // terminating the replacement process.
            if(process.StartTime.ToUniversalTime().Ticks!=birth)return;
            Wire.Require(process.HasExited,"The exact retained servicing process is still alive.");
        }
    }
    public static void RequireJobExited(string name) {
        Wire.Require(!String.IsNullOrEmpty(name)&&name.StartsWith("Global\\IPXease.Servicing.",StringComparison.Ordinal),"A retained kernel-job identity is invalid.");
        IntPtr h=Native.OpenJobObjectW(4,false,name);
        if(h==IntPtr.Zero) {
            Wire.Require(Marshal.GetLastWin32Error()==2,"The retained kernel job cannot be inspected.");
            // Windows destroys the job only after its last handle closes and
            // associated processes terminate. KILL_ON_JOB_CLOSE is enforced by
            // the fixed endpoint before any child or DISM provider launch.
            return;
        }
        try{Native.Accounting account;Wire.Require(Native.QueryInformationJobObject(h,1,out account,(uint)Marshal.SizeOf<Native.Accounting>(),IntPtr.Zero)&&account.activeProcesses==0,"Owned kernel-job processes remain active or uninspectable.");}
        finally{Native.CloseHandle(h);}
    }
}

internal static class Native {
    [StructLayout(LayoutKind.Sequential)]public struct FileInfo {
        public uint attributes;public System.Runtime.InteropServices.ComTypes.FILETIME creation,access,write;
        public uint volume,sizeHigh,sizeLow,links,indexHigh,indexLow;
    }
    [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]public struct OSVersion {
        public uint size,major,minor,build,platform;[MarshalAs(UnmanagedType.ByValTStr,SizeConst=128)]public string servicePack;
    }
    [StructLayout(LayoutKind.Sequential)]public struct BasicLimits {
        public long processTime,jobTime;public uint limitFlags;public UIntPtr minimumWorkingSet,maximumWorkingSet;public uint activeProcessLimit;
        public UIntPtr affinity;public uint priority,scheduling;
    }
    [StructLayout(LayoutKind.Sequential)]public struct IOCount {public ulong readOperations,writeOperations,otherOperations,readBytes,writeBytes,otherBytes;}
    [StructLayout(LayoutKind.Sequential)]public struct ExtendedLimits {public BasicLimits basic;public IOCount io;public UIntPtr processMemory,jobMemory,peakProcessMemory,peakJobMemory;}
    [StructLayout(LayoutKind.Sequential)]public struct Accounting {
        public long totalUser,totalKernel,periodUser,periodKernel;public uint pageFaults,totalProcesses,activeProcesses,terminatedProcesses;
    }
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]public static extern SafeFileHandle CreateFileW(string name,uint access,FileShare share,IntPtr security,uint creation,uint flags,IntPtr template);
    [DllImport("kernel32.dll",SetLastError=true)][return:MarshalAs(UnmanagedType.Bool)]public static extern bool GetFileInformationByHandle(SafeFileHandle handle,out FileInfo information);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)][return:MarshalAs(UnmanagedType.Bool)]public static extern bool CreateDirectoryW(string path,IntPtr security);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)][return:MarshalAs(UnmanagedType.Bool)]public static extern bool MoveFileExW(string existing,string replacement,uint flags);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]public static extern IntPtr CreateJobObjectW(IntPtr security,string name);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]public static extern IntPtr OpenJobObjectW(uint access,[MarshalAs(UnmanagedType.Bool)]bool inherit,string name);
    [DllImport("kernel32.dll",SetLastError=true)][return:MarshalAs(UnmanagedType.Bool)]public static extern bool SetInformationJobObject(IntPtr handle,uint cls,ref ExtendedLimits info,uint length);
    [DllImport("kernel32.dll",SetLastError=true)][return:MarshalAs(UnmanagedType.Bool)]public static extern bool QueryInformationJobObject(IntPtr handle,uint cls,out Accounting info,uint length,IntPtr resultLength);
    [DllImport("kernel32.dll",SetLastError=true)][return:MarshalAs(UnmanagedType.Bool)]public static extern bool AssignProcessToJobObject(IntPtr job,IntPtr process);
    [DllImport("kernel32.dll",SetLastError=true)][return:MarshalAs(UnmanagedType.Bool)]public static extern bool TerminateJobObject(IntPtr job,uint code);
    [DllImport("kernel32.dll")][return:MarshalAs(UnmanagedType.Bool)]public static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll")]public static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]public static extern IntPtr LoadLibraryExW(string name,IntPtr file,uint flags);
    [DllImport("kernel32.dll",CharSet=CharSet.Ansi)]public static extern IntPtr GetProcAddress(IntPtr library,string name);
    [DllImport("kernel32.dll")][return:MarshalAs(UnmanagedType.Bool)]public static extern bool FreeLibrary(IntPtr library);
    [DllImport("ntdll.dll")]public static extern int RtlGetVersion(ref OSVersion info);
}
}
