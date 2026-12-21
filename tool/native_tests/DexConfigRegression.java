package com.miaugu.injector.engine;
import java.nio.file.*;
import java.lang.reflect.Method;
import java.util.*;
public class DexConfigRegression {
 public static void main(String[] args) throws Exception {
  byte[] original = Files.readAllBytes(Paths.get(args[0]));
  Config cfg = new Config();
  Method key = ApkInjector.class.getDeclaredMethod("findEmbeddedDhKey",byte[].class);key.setAccessible(true);
  cfg.serverPubKey = (String)key.invoke(null,(Object)original);
  DexConfigVerifier.verify(original,cfg);
  cfg.appId="1105"; reject(original,cfg,"stale APP_ID");
  cfg.noticeId=0;cfg.shopId=0;cfg.heartTime=15000;cfg.heartErrorCount=3;cfg.version="1.2.3";cfg.appKey="testfixturekey12";cfg.home="qa.test:8443";
  Map<String,String> strings=new HashMap<>();strings.put("6432815552287156",cfg.appKey);strings.put("yz.blyfw.cn",cfg.home);strings.put("1.0.0",cfg.version);
  // The production rewriter supports growth; this fixture keeps strings within original slots.
  cfg.home="qa.test";strings.put("yz.blyfw.cn",cfg.home);
  byte[] patched=DexConfigPatch.patchStrings(original,strings);
  Map<String,Integer> ints=new HashMap<>();ints.put("APP_ID",1105);ints.put("NOTICE_ID",0);ints.put("SHOP_ID",0);ints.put("HEART_TIME",15000);ints.put("HEART_ERROR_COUNT",3);
  patched=DexConfigPatch.patchStaticInts(patched,"Lload/tencent/lib/InjectActivator;",ints);
  patched=DexConfigPatch.patchClinitInts(patched,"Lload/tencent/lib/InjectActivator;",ints);
  DexConfigVerifier.verify(patched,cfg);
  cfg.version="9.9.9";reject(patched,cfg,"stale VERSION");cfg.version="1.2.3";
  cfg.heartErrorCount=4;reject(patched,cfg,"stale HEART_ERROR_COUNT");cfg.heartErrorCount=3;
  cfg.appKey="wrong";reject(patched,cfg,"stale APP_KEY");cfg.appKey="testfixturekey12";
  cfg.home="wrong.test";reject(patched,cfg,"stale HOME_HOST");
  System.out.println("PASS: original SDK, patched IDs/zero variables/heartbeat/version/key/domain and 5 stale-field rejection cases");
 }
 static void reject(byte[] bytes,Config cfg,String label) {
  try {DexConfigVerifier.verify(bytes,cfg);throw new AssertionError(label+" was accepted");}
  catch(IllegalStateException expected){}
 }
}
