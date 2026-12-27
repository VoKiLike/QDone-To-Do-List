// Host-only private owner-supplied packs; do not copy any weights into this repo.
package com.volkoweb.qdone.keeper;
import java.io.*;
import java.util.*;
import java.util.zip.*;

public final class PackUpgradeProbe {
    static void same(String expected,String actual){
        if(!expected.equals(actual))throw new AssertionError(expected+" != "+actual);
    }
    static void extract(File pack,File dest,String version)throws Exception{
        if(!dest.mkdir())throw new IOException("Fresh directory required");
        try(InputStream f=new FileInputStream(pack)){same(version,KeeperPack.unpack(f,dest));}
        same(version,KeeperPack.verify(dest));
    }
    static void rejected(File root,byte[] pack)throws Exception{
        File bad=new File(root,"bad-"+System.nanoTime());if(!bad.mkdir())throw new IOException();
        try { KeeperPack.unpack(new ByteArrayInputStream(pack),bad);throw new AssertionError("Invalid pack accepted"); }
        catch(IOException expected) {} finally { KeeperInstall.clear(bad); }
    }
    static Map<String,byte[]> files(File f)throws Exception{
        Map<String,byte[]> out=new LinkedHashMap<>();
        try(ZipInputStream in=new ZipInputStream(new FileInputStream(f))){
            for(ZipEntry e;(e=in.getNextEntry())!=null;)out.put(e.getName(),in.readAllBytes());
        }return out;
    }
    static byte[] zip(Map<String,byte[]> files)throws Exception{
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();
        try(ZipOutputStream z=new ZipOutputStream(bytes)){
            for(Map.Entry<String,byte[]> e:files.entrySet()){
                z.putNextEntry(new ZipEntry(e.getKey()));z.write(e.getValue());z.closeEntry();
            }
        }return bytes.toByteArray();
    }
    static void smoke(File directory)throws Exception{
        try(KeeperSession session=new KeeperSession(directory)){
            if(!session.predict("Завтра в 10:00 проверить список","").containsKey("intent"))throw new AssertionError();
        }
    }
    public static void main(String[] args)throws Exception{
        File old=new File(args[0]),latest=new File(args[1]),root=new File(args[2]);
        String version=args[3];
        if(!root.mkdir())throw new IOException("Use a fresh destination");
        File current=new File(root,"keeper-lite-v09"),stage=new File(root,"keeper-stage-v09"),previous=new File(root,"keeper-previous-v09"),tasks=new File(root,"unrelated-db");
        try(FileOutputStream s=new FileOutputStream(tasks)){s.write(73);}
        extract(old,current,"0.9");smoke(current);KeeperInstall.recover(current,previous);
        same("0.9",KeeperPack.verify(current));

        Map<String,byte[]> mixed=files(latest);
        mixed.put("contract.json",files(old).get("contract.json"));rejected(root,zip(mixed));
        Map<String,byte[]> invalid=files(latest);
        invalid.get("model.int8.onnx")[30]^=1;rejected(root,zip(invalid));
        rejected(root,new byte[0]);rejected(root,zip(Collections.singletonMap("../outside",new byte[]{9})));
        Map<String,byte[]> oversized=new LinkedHashMap<>();oversized.put("tokenizer.json",new byte[468146]);rejected(root,zip(oversized));
        Map<String,byte[]> incomplete=files(latest);incomplete.remove("BASE_MODEL_CARD.md");rejected(root,zip(incomplete));
        same("0.9",KeeperPack.verify(current));smoke(current);

        // Recover process interruption between old->backup and stage->active.
        extract(latest,stage,version);smoke(stage);
        if(!current.renameTo(previous))throw new IOException("Simulate crash");
        KeeperInstall.recover(current,previous);same("0.9",KeeperPack.verify(current));
        // Explicit promotion; retain old install until new opens.
        KeeperInstall.promote(current,stage,previous);
        same(version,KeeperPack.verify(current));same("0.9",KeeperPack.verify(previous));
        smoke(current);
        // Simulate reopen failure; restore prior complete bytes.
        KeeperInstall.rollback(current,previous);same("0.9",KeeperPack.verify(current));smoke(current);
        extract(latest,stage,version);KeeperInstall.promote(current,stage,previous);
        same(version,KeeperPack.verify(current));smoke(current);
        // Recovery after completed activation but before cleanup keeps the new graph.
        KeeperInstall.recover(current,previous);same(version,KeeperPack.verify(current));
        same("0.9",KeeperPack.verify(previous)); // cold-open failure still has old bytes
        smoke(current);KeeperInstall.finish(previous);
        if(previous.exists())throw new AssertionError("Backup cleanup");
        // User explicitly imports old pack again to downgrade.
        extract(old,stage,"0.9");smoke(stage);KeeperInstall.promote(current,stage,previous);
        same("0.9",KeeperPack.verify(current));smoke(current);KeeperInstall.finish(previous);
        if(previous.exists()||stage.exists()||!tasks.exists()||tasks.length()!=1||new File(root,"outside").exists())throw new AssertionError();
        try(FileInputStream s=new FileInputStream(tasks)){if(s.read()!=73)throw new AssertionError();}
        System.out.println("PASS: verified old/new; 6 bad packs rejected; failed import preserves old; upgrade, interrupted-rename recovery, rollback, cleanup and downgrade; unrelated data untouched");
    }
}
