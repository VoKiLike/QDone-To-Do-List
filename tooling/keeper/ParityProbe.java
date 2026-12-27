// Host-only parity harness. Fixtures, graph, tokenizer and vocab stay outside Git.
package com.volkoweb.qdone.keeper;
import java.io.*;
import java.util.*;
import org.json.*;
public final class ParityProbe {
    public static void main(String[] args) throws Exception {
        File model=new File(args[0]);
        JSONObject v=new JSONObject(KeeperSession.read(new File(model,"tokenizer.json")))
          .getJSONObject("model").getJSONObject("vocab");
        Map<String,Integer> map=new HashMap<>();for(String k:v.keySet())map.put(k,v.getInt(k));
        KeeperTokens tok=new KeeperTokens(map);
        try(KeeperSession s=new KeeperSession(model);BufferedReader in=new BufferedReader(new InputStreamReader(System.in,"UTF-8"))){
            for(String line;(line=in.readLine())!=null;){
                JSONObject q=new JSONObject(line);String a=q.getString("text"),b=q.getString("context");
                JSONObject out=new JSONObject();try{
                    JSONArray ids=new JSONArray(), types=new JSONArray(), positions=new JSONArray();
                    for(KeeperTokens.Piece p:tok.pair(a,b)){
                        ids.put(p.id);types.put(p.type);
                        positions.put(new JSONArray(Arrays.asList(p.word,p.lo,p.hi)));
                    }
                    out.put("ids",ids);out.put("types",types);out.put("positions",positions);
                    if(q.optBoolean("run"))out.put("result",new JSONObject(s.predict(a,b)));
                } catch(IllegalArgumentException ex){out.put("abstain",true);}
                System.out.println(out);
            }
        }
    }
}
