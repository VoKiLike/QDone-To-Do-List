package com.volkoweb.qdone.keeper;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/**
 * The pinned cased BERT WordPiece configuration only. Offsets always index the original Java/Dart
 * UTF-16 string. Inputs outside the covered normalization domain abstain rather than improvise.
 */
public final class KeeperTokens {
    private final Map<String,Integer> vocab;
    public KeeperTokens(Map<String,Integer> vocab) { this.vocab=vocab; }
    public static final class Piece {
        public final int id, type, word, lo, hi;
        Piece(int id,int type,int word,int lo,int hi){this.id=id;this.type=type;this.word=word;this.lo=lo;this.hi=hi;}
    }
    private static Piece special(int id,int type){return new Piece(id,type,-1,0,0);}
    private static boolean punctuation(int c) {
        int t=Character.getType(c);
        return (c>=33 && c<=47)||(c>=58 && c<=64)||(c>=91 && c<=96)||(c>=123 && c<=126)||
               t==Character.CONNECTOR_PUNCTUATION || t==Character.DASH_PUNCTUATION ||
               t==Character.START_PUNCTUATION || t==Character.END_PUNCTUATION ||
               t==Character.INITIAL_QUOTE_PUNCTUATION || t==Character.FINAL_QUOTE_PUNCTUATION ||
               t==Character.OTHER_PUNCTUATION;
    }
    private static boolean cjk(int c) {
        return (c>=0x4e00&&c<=0x9fff)||(c>=0x3400&&c<=0x4dbf)||(c>=0x20000&&c<=0x2a6df)||
               (c>=0x2a700&&c<=0x2b73f)||(c>=0x2b740&&c<=0x2b81f)||(c>=0x2b820&&c<=0x2ceaf)||
               (c>=0xf900&&c<=0xfaff)||(c>=0x2f800&&c<=0x2fa1f);
    }
    private static int kind(int cp){
        if(cp==32||cp==9||cp==10||cp==13||Character.getType(cp)==Character.SPACE_SEPARATOR) return 0;
        int t=Character.getType(cp);
        if(cp==0xfffd||t==Character.CONTROL||t==Character.FORMAT||t==Character.PRIVATE_USE||
            t==Character.SURROGATE||t==Character.UNASSIGNED||t==Character.LINE_SEPARATOR||t==Character.PARAGRAPH_SEPARATOR)
            throw new IllegalArgumentException("Unsupported control or unassigned character");
        return punctuation(cp)||cjk(cp)?1:2;
    }
    private void word(List<Piece> out,String s,int a,int b,int index,int type) {
        int original=out.size();
        if(s.codePointCount(a,b)<=100) {
            for(int start=a;start<b;) {
                int end=b; Integer found=null;
                for(;start<end;end=s.offsetByCodePoints(end,-1)) {
                    String part=(start==a?"":"##")+s.substring(start,end);
                    found=vocab.get(part); if(found!=null) break;
                }
                if(found==null) { while(out.size()>original) out.remove(out.size()-1); break; }
                out.add(new Piece(found,type,index,start,end));start=end;
                if(start==b) return;
            }
        }
        out.add(new Piece(1,type,index,a,b));
    }
    private void sequence(List<Piece> out,String s,int type) {
        if(s.length()>2000) throw new IllegalArgumentException("Input too long");
        for(String control:new String[]{"[PAD]","[UNK]","[CLS]","[SEP]","[MASK]"})
            if(s.contains(control)) throw new IllegalArgumentException("Literal special token");
        for(int p=0,wi=0;p<s.length();) {
            int cp=s.codePointAt(p), k=kind(cp), a=p;
            p+=Character.charCount(cp);if(k==0) continue;
            if(k==2) while(p<s.length()&&kind(s.codePointAt(p))==2) p+=Character.charCount(s.codePointAt(p));
            word(out,s,a,p,wi++,type);
            if(out.size()>128) throw new IllegalArgumentException("Input exceeds 128 tokens");
        }
    }
    public List<Piece> pair(String text,String context){
        List<Piece> out=new ArrayList<>(128);out.add(special(2,0));sequence(out,text,0);out.add(special(3,0));
        if(!context.isEmpty()){sequence(out,context,1);out.add(special(3,1));}
        if(out.size()>128) throw new IllegalArgumentException("Input exceeds 128 tokens");
        return out;
    }
}
