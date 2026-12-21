# ==== APK 注入引擎 ProGuard / R8 规则 ====
# 内置注入引擎（dexlib2 / apksig / guava）依赖了若干仅编译期使用的注解类
# （javax.annotation.* / org.checkerframework.* / google j2objc.annotations.* 等），
# 这些类在 R8 全量缺失类检查时会被误报并导致构建失败，但运行期完全用不到。
# 统一忽略缺失类警告，避免 release 打包失败。
-ignorewarnings
-dontwarn javax.annotation.**
-dontwarn com.google.j2objc.annotations.**
-dontwarn org.checkerframework.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn com.google.common.annotations.**
-dontwarn org.codehaus.mojo.animal_sniffer.**

# 注入引擎核心类：不混淆，保留 dex/签名相关入口（防止 smali/dex 处理逻辑被改名破坏）
-keep class com.miaugu.injector.** { *; }
-keep class org.jf.dexlib2.** { *; }
# ★ apksig 签名器必须完整保留：release 的 R8 一旦混淆/收缩 apksig，
#   真机 v1 签名会抛 "Failed to sign using signer"（桌面用未处理的原始 jar，故不现形）。
#   必须【不允许混淆】也不允许收缩——之前 allowobfuscation 允许改名成 k0.a 导致运行时崩。
-keep class com.android.apksig.** { *; }
-keepattributes Signature,InnerClasses,EnclosingMethod,Annotation,SourceFile,LineNumberTable
-dontwarn com.android.apksig.**