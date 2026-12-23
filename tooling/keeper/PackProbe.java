// Host-only installer tests against the private owner-supplied deployment pack.
package com.volkoweb.qdone.keeper;
import java.io.*;
import java.util.zip.*;
public final class PackProbe {
    static void reject(File root,byte[] bad)throws Exception {
        File d=new File(root,"bad-"+System.nanoTime());if(!d.mkdir())throw new IOException();
        try { KeeperPack.unpack(new ByteArrayInputStream(bad),d);throw new AssertionError("Expected rejection"); }
        catch(IOException expected) {}
    }
    static byte[] zip(String name,byte[] data)throws Exception {
        ByteArrayOutputStream b=new ByteArrayOutputStream();
        try(ZipOutputStream z=new ZipOutputStream(b)){z.putNextEntry(new ZipEntry(name));z.write(data);z.closeEntry();}
        return b.toByteArray();
    }
    public static void main(String[] args)throws Exception {
        File root=new File(args[1]);File ok=new File(root,"verified");
        if(!ok.mkdirs())throw new IOException("Use a fresh destination");
        try(InputStream f=new FileInputStream(args[0])){KeeperPack.unpack(f,ok);}KeeperPack.verify(ok);
        reject(root,zip("../outside",new byte[]{9}));reject(root,zip("tokenizer.json",new byte[468146]));
        reject(root,zip("tokenizer.json",new byte[468145]));reject(root,new byte[0]);
        try(RandomAccessFile r=new RandomAccessFile(new File(ok,"model.int8.onnx"),"rw")){r.seek(30);r.write(r.read()^1);}
        try{KeeperPack.verify(ok);throw new AssertionError("Tampered install accepted");}catch(IOException expected){}
        if(new File(root,"outside").exists())throw new AssertionError();
        System.out.println("valid pack and 5 invalid/tampered cases checked");
    }
}
