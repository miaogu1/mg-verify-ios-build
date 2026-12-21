package com.miaugu.injector.engine;

/**
 * 注入用到的预置资源（通常读取自注入器 App 自身的 assets/）。
 * 纯 Java 重做后不再注入任何 .so，只注入 verify dex。
 */
public class InjectionAssets {

    /** verify dex 内容 */
    public byte[] verifyDex;

    /** 签名 keystore 内容与口令 */
    public byte[] keystore;
    public String storePass = "android";
    public String keyAlias = "androiddebugkey";
    public String keyPass = "android";

    /** 校验是否已加载完整 */
    public boolean isComplete() {
        return verifyDex != null && keystore != null;
    }
}