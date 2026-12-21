package com.miaugu.injector.engine;

import java.util.HashMap;
import java.util.Map;
import org.jf.dexlib2.Opcodes;
import org.jf.dexlib2.dexbacked.DexBackedDexFile;
import org.jf.dexlib2.iface.*;
import org.jf.dexlib2.iface.instruction.*;
import org.jf.dexlib2.iface.reference.*;
import org.jf.dexlib2.iface.value.*;

/** Verify the shipped SDK's static configuration after both rewriting and integer patching. */
public final class DexConfigVerifier {
    static final String TYPE = "Lload/tencent/lib/InjectActivator;";
    public static void verify(byte[] bytes, Config cfg) {
        Map<String, Object> values = new HashMap<>();
        for (ClassDef cls : new DexBackedDexFile(Opcodes.getDefault(), bytes).getClasses()) {
            if (!TYPE.equals(cls.getType())) continue;
            for (Field field : cls.getStaticFields()) {
                EncodedValue v = field.getInitialValue();
                if (v instanceof IntEncodedValue) values.put(field.getName(), ((IntEncodedValue)v).getValue());
                if (v instanceof StringEncodedValue) values.put(field.getName(), ((StringEncodedValue)v).getValue());
            }
            for (Method method : cls.getDirectMethods()) {
                if (!"<clinit>".equals(method.getName()) || method.getImplementation() == null) continue;
                Map<Integer, Object> regs = new HashMap<>();
                for (Instruction i : method.getImplementation().getInstructions()) {
                    String op = i.getOpcode().name();
                    if (i instanceof OneRegisterInstruction && op.startsWith("CONST")) {
                        int reg = ((OneRegisterInstruction)i).getRegisterA();
                        if (i instanceof NarrowLiteralInstruction) regs.put(reg, ((NarrowLiteralInstruction)i).getNarrowLiteral());
                        if (i instanceof ReferenceInstruction && ((ReferenceInstruction)i).getReference() instanceof StringReference)
                            regs.put(reg, ((StringReference)((ReferenceInstruction)i).getReference()).getString());
                    } else if (op.startsWith("SPUT") && i instanceof ReferenceInstruction && i instanceof OneRegisterInstruction) {
                        FieldReference f = (FieldReference)((ReferenceInstruction)i).getReference();
                        if (TYPE.equals(f.getDefiningClass())) values.put(f.getName(), regs.get(((OneRegisterInstruction)i).getRegisterA()));
                    } else if (i instanceof OneRegisterInstruction && op.startsWith("MOVE_RESULT")) {
                        regs.remove(((OneRegisterInstruction)i).getRegisterA());
                    }
                }
            }
        }
        check(values, "APP_ID", Integer.parseInt(cfg.appId));
        check(values, "APP_KEY", cfg.appKey);
        check(values, "NOTICE_ID", cfg.noticeId);
        check(values, "SHOP_ID", cfg.shopId);
        check(values, "HEART_TIME", cfg.heartTime);
        check(values, "HEART_ERROR_COUNT", cfg.heartErrorCount);
        check(values, "VERSION", cfg.version);
        check(values, "HOME_HOST", cfg.home);
        check(values, "SERVER_PUBLIC_KEY_HEX", cfg.serverPubKey);
    }
    private static void check(Map<String, Object> values, String name, Object expected) {
        if (!expected.equals(values.get(name))) throw new IllegalStateException("验证 DEX 参数未正确写入: " + name);
    }
}
