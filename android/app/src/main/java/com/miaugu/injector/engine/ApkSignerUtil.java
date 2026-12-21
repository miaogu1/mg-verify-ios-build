package com.miaugu.injector.engine;

import com.android.apksig.ApkSigner;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.cert.Certificate;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * 内嵌 apksig 签名器：直接在应用内调用 com.android.apksig.ApkSigner 完成 v1+v2+v3 签名。
 * 兼容 JKS / PKCS12 两种 keystore 格式。
 */
public final class ApkSignerUtil {

    private ApkSignerUtil() {
    }

    public static void sign(File unsignedApk, File signedApk,
                            byte[] keystoreBytes, String storePass,
                            String keyAlias, String keyPass,
                            int minSdk, InjectCallback cb) throws Exception {
        if (cb != null) {
            cb.onProgress("签名：读取 keystore...");
        }
        KeyStore ks = loadKeyStore(keystoreBytes, storePass);
        String alias = keyAlias != null ? keyAlias : "androiddebugkey";
        if (!ks.containsAlias(alias)) {
            // 若指定别名不存在，尝试取第一个私钥条目
            alias = firstPrivateKeyAlias(ks);
        }
        PrivateKey privateKey = (PrivateKey) ks.getKey(alias, keyPass.toCharArray());
        List<X509Certificate> certs = new ArrayList<X509Certificate>();
        Certificate[] chain = ks.getCertificateChain(alias);
        if (chain == null) {
            Certificate cert = ks.getCertificate(alias);
            if (cert != null) {
                chain = new Certificate[]{cert};
            }
        }
        if (chain == null || chain.length == 0) {
            throw new IllegalArgumentException("keystore 中找不到证书链，alias=" + alias);
        }
        for (Certificate c : chain) {
            certs.add((X509Certificate) c);
        }

        ApkSigner.SignerConfig signerConfig =
                new ApkSigner.SignerConfig.Builder("injector", privateKey, certs).build();

        if (cb != null) {
            cb.onProgress("签名：v1+v2+v3 写入...");
        }
        ApkSigner signer = new ApkSigner.Builder(Collections.singletonList(signerConfig))
                .setInputApk(unsignedApk)
                .setOutputApk(signedApk)
                .setV1SigningEnabled(true)
                .setV2SigningEnabled(true)
                .setV3SigningEnabled(true)
                .setMinSdkVersion(minSdk)
                .setDebuggableApkPermitted(true)
                .build();
        signer.sign();
    }

    private static KeyStore loadKeyStore(byte[] data, String pass) throws Exception {
        // ★ 真机闪退修复：Android 系统没有 JKS provider（JKS 只在桌面 JDK 有），
        //   真机上 KeyStore.getInstance("JKS") 会抛异常导致签名崩溃。
        //   故把 PKCS12 放第一位（Android 原生完全支持），JKS 仅作桌面兜底。
        String[] types = {"PKCS12", "JKS"};
        Exception last = null;
        for (String t : types) {
            try {
                KeyStore ks = KeyStore.getInstance(t);
                ks.load(new ByteArrayInputStream(data), pass.toCharArray());
                return ks;
            } catch (Exception e) {
                last = e;
            }
        }
        throw new IllegalArgumentException("无法加载 keystore：" + (last == null ? "未知" : last.getMessage()));
    }

    private static String firstPrivateKeyAlias(KeyStore ks) throws Exception {
        java.util.Enumeration<String> en = ks.aliases();
        while (en.hasMoreElements()) {
            String a = en.nextElement();
            if (ks.isKeyEntry(a) || ks.isCertificateEntry(a)) {
                return a;
            }
        }
        throw new IllegalArgumentException("keystore 为空");
    }
}