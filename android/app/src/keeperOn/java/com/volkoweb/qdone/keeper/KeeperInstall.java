package com.volkoweb.qdone.keeper;

import java.io.*;

/** Same-filesystem directory rotation; no task/history storage is involved. */
public final class KeeperInstall {
    private KeeperInstall(){}
    public static void clear(File file)throws IOException{
        if(!file.exists())return;
        if(file.isDirectory()){
            File[] list=file.listFiles();if(list==null)throw new IOException("Installation directory unavailable");
            for(File child:list)clear(child);
        }
        if(!file.delete())throw new IOException("Installation cleanup failed");
    }
    private static void move(File from,File to)throws IOException{
        if(to.exists()||!from.renameTo(to))throw new IOException("Installation rename failed");
    }
    /** Handles interruption at either rename boundary. Stage is never activated by recovery. */
    public static void recover(File current,File previous)throws Exception{
        if(!previous.exists())return;
        if(!current.exists()){KeeperPack.verify(previous);move(previous,current);return;}
        try { KeeperPack.verify(current); }
        catch(Exception badCurrent){
            KeeperPack.verify(previous);
            clear(current);move(previous,current);return;
        }
        // Both are present: do not discard previous until current actually opens.
        // Kotlin finishes cleanup only after reopening the ORT session.
    }
    /** The caller must smoke-test the verified stage, release the session and recover first. */
    public static void promote(File current,File stage,File previous)throws Exception{
        KeeperPack.verify(stage);
        if(previous.exists())throw new IOException("Prior installation needs recovery");
        if(current.exists())move(current,previous);
        try {move(stage,current);}
        catch(Exception failure){
            try {if(previous.exists()&&!current.exists())move(previous,current);}
            catch(Exception recovery){failure.addSuppressed(recovery);}
            throw failure;
        }
    }
    /** Restore the old installation if opening the freshly promoted graph fails. */
    public static void rollback(File current,File previous)throws Exception{
        clear(current);if(previous.exists())move(previous,current);
    }
    public static void finish(File previous)throws IOException{clear(previous);}
}
