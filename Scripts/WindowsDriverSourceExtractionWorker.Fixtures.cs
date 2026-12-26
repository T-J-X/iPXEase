// Test fixtures only; never part of the provisioned worker or automatic launch.
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;
namespace IPXease.Servicing {
public static class ExtractionFixtures {
    public static DriverExtractionRequest Request(long bytes=4096) {return new DriverExtractionRequest{schemaVersion=1,jobID=Guid.NewGuid().ToString().ToUpperInvariant(),nonce=Guid.NewGuid().ToString().ToUpperInvariant(),
        input=new Worker.FileDescription{relativePath="source.zip",byteCount=bytes,sha256=new string('a',64)},format="zip",maximumFiles=2048,maximumExpandedBytes=4L*1024*1024*1024,maximumFileBytes=512L*1024*1024,maximumCompressionRatio=100,expiresAt=DateTimeOffset.UtcNow.ToUnixTimeSeconds()+3600};}
    public static byte[] ZIP(string[] names,bool symlink=false) {
        using(var stream=new MemoryStream()) {using(var z=new ZipArchive(stream,ZipArchiveMode.Create,true,Encoding.UTF8))foreach(string name in names) {
            var e=z.CreateEntry(name,CompressionLevel.NoCompression);if(symlink)e.ExternalAttributes=unchecked((int)0xa1ff0000);
            using(var w=e.Open()){byte[] b=Encoding.ASCII.GetBytes("driver fixture");w.Write(b,0,b.Length);}
        }return stream.ToArray();}
    }
    public static byte[] CorruptZIPCentral(byte[] source,bool encryption=false,bool size=false,bool offset=false) {
        var b=(byte[])source.Clone();for(int i=0;i<b.Length-46;i++)if(b[i]==0x50&&b[i+1]==0x4b&&b[i+2]==1&&b[i+3]==2) {
            if(encryption)b[i+8]|=1;if(size)Array.Copy(BitConverter.GetBytes(536870913u),0,b,i+24,4);if(offset)Array.Copy(BitConverter.GetBytes(UInt32.MaxValue),0,b,i+42,4);return b;
        }throw new InvalidDataException("Fixture contains no central header.");
    }
    public static byte[] CAB(string[] names) {
        byte[] payload=Encoding.ASCII.GetBytes("driver fixture");int table=names.Sum(x=>16+Encoding.ASCII.GetByteCount(x)+1),dataAt=44+table,totalData=names.Length*payload.Length;
        if(totalData>32768)throw new InvalidDataException("CAB fixture is bounded to one uncompressed block.");
        using(var s=new MemoryStream())using(var w=new BinaryWriter(s,Encoding.ASCII,true)) {
            w.Write(0x4643534du);w.Write(0u);w.Write((uint)(dataAt+8+totalData));w.Write(0u);w.Write(44u);w.Write(0u);w.Write((byte)3);w.Write((byte)1);
            w.Write((ushort)1);w.Write((ushort)names.Length);w.Write((ushort)0);w.Write((ushort)1);w.Write((ushort)0);w.Write((uint)dataAt);w.Write((ushort)1);w.Write((ushort)0);
            for(int i=0;i<names.Length;i++){w.Write((uint)payload.Length);w.Write((uint)(i*payload.Length));w.Write((ushort)0);w.Write((ushort)0);w.Write((ushort)0);w.Write((ushort)0x20);w.Write(Encoding.ASCII.GetBytes(names[i]));w.Write((byte)0);}
            w.Write(0u);w.Write((ushort)totalData);w.Write((ushort)totalData);foreach(var name in names)w.Write(payload);w.Flush();return s.ToArray();
        }
    }
    public static void WindowsOwnedFixtures(string reviewedCabinetSHA256) {
        if(!OperatingSystem.IsWindows())throw new PlatformNotSupportedException("Windows-only archive fixtures were not run.");
        string root=Path.Combine(Worker.Root,"scratch","extraction-fixture-"+Guid.NewGuid().ToString("N"));Paths.CreateDirectoryExclusive(root);var created=new List<string>();
        try {
            byte[] zip=ZIP(new[]{"package/driver.inf","package/driver.sys"});var r=Request(zip.Length);string output=Path.Combine(root,"zip-output");Paths.CreateDirectoryExclusive(output);
            using(var source=new MemoryStream(zip)) {var files=BoundedZIP.Extract(source,output,r,()=>{});Wire.Require(files.Count==2&&File.ReadAllText(Paths.Beneath(output,"package/driver.sys"))=="driver fixture","ZIP streaming fixture bytes differ.");}
            created.Add(output);
            foreach(var names in new[]{new[]{"driver.inf","driver.sys"},new[]{"../escaped.sys"},new[]{"driver.sys","DRIVER.SYS"}}) {
                byte[] cab=CAB(names);string id=Guid.NewGuid().ToString("N"),input=Path.Combine(root,id+".cab"),dest=Path.Combine(root,id+"-output");Paths.WriteExclusive(input,cab);created.Add(input);Paths.CreateDirectoryExclusive(dest);created.Add(dest);
                var cr=Request(cab.Length);cr.format="cab";cr.input.relativePath="source.cab";bool rejected=false;
                try {using(var reader=new BoundedCabinet(reviewedCabinetSHA256,input,dest,cr,()=>{})){var files=reader.Extract();Wire.Require(names.Length==2&&files.Count==2&&File.ReadAllText(Paths.Beneath(dest,"driver.sys"))=="driver fixture","CAB positive fixture bytes differ.");}}
                catch(InvalidDataException){rejected=true;}
                Wire.Require(rejected==(names[0].StartsWith("..",StringComparison.Ordinal)||names.Last()=="DRIVER.SYS"),"CAB traversal/case-fold fixture disposition differs.");
                if(rejected)Wire.Require(!Directory.EnumerateFileSystemEntries(dest).Any(),"Rejected CAB wrote output before preflight completed.");
            }
            Wire.Require(!File.Exists(Path.Combine(root,"escaped.sys")),"CAB traversal escaped its owned destination.");
        }finally{
            // Only this invocation's newly created, protected synthetic root.
            Paths.RequireDirectory(root);Wire.Require(Path.GetFileName(root).StartsWith("extraction-fixture-",StringComparison.Ordinal)&&Paths.IsBeneath(Path.Combine(Worker.Root,"scratch"),root),"Fixture cleanup lost ownership.");Directory.Delete(root,true);
        }
    }
}
}
