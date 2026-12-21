package com.miaugu.injector.engine;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Android Binary XML (AXML) 解析器（纯 Java，无第三方库）。
 *
 * <p>AXML 是 aapt/aapt2 把 xml 编译后的二进制格式，由若干 chunk 拼接而成：</p>
 * <pre>
 *   [ XML 头 ]  type=0x0003 headerSize=0x0008 size=整个文件
 *   [ String Pool ]  type=0x0001   字符串池
 *   [ Resource Map ] type=0x0180   字符串索引 -> android 资源 id
 *   [ Start/End Namespace ]  0x0100 / 0x0101
 *   [ StartElement ] 0x0102  [ EndElement ] 0x0103
 *   [ CDATA ] 0x0104
 * </pre>
 *
 * <p>本类负责把 AXML 文件完整读入内存模型 {@link Axml}（字符串池、资源映射、事件节点列表），
 * 上层可自由增改节点/字符串后交给 {@link AxmlWriter} 重新序列化。
 * 写入时统一输出 UTF-16 字符串池（格式在文档中明示、无二义性），读取时同时兼容 UTF-8 / UTF-16 两种池。</p>
 */
public final class Axml {

    // chunk 类型
    public static final int RES_XML_TYPE = 0x0003;
    public static final int RES_STRING_POOL_TYPE = 0x0001;
    public static final int RES_XML_RESOURCE_MAP_TYPE = 0x0180;
    public static final int RES_XML_START_NAMESPACE_TYPE = 0x0100;
    public static final int RES_XML_END_NAMESPACE_TYPE = 0x0101;
    public static final int RES_XML_START_ELEMENT_TYPE = 0x0102;
    public static final int RES_XML_END_ELEMENT_TYPE = 0x0103;
    public static final int RES_XML_CDATA_TYPE = 0x0104;

    /** String Pool UTF8 标志位 */
    public static final int UTF8_FLAG = 0x100;

    /** 字符串池（顺序即索引） */
    public final List<String> strings = new ArrayList<String>();

    /** 字符串索引 -> android 资源 id（仅记录非 0 项；写回时扩展为完整数组） */
    public final Map<Integer, Integer> resourceMap = new HashMap<Integer, Integer>();

    /** 原字符串池是否 UTF-8（读入时记录；本工程写回时固定转成 UTF-16） */
    public boolean poolUtf8;

    /** 事件节点，按文档顺序 */
    public final List<Node> nodes = new ArrayList<Node>();

    // 节点类型
    public static final int NODE_START_NS = 0;
    public static final int NODE_END_NS = 1;
    public static final int NODE_START_TAG = 2;
    public static final int NODE_END_TAG = 3;
    public static final int NODE_CDATA = 4;

    /**
     * 一个 AXML 事件节点。不同节点类型复用不同字段。
     */
    public static final class Node {
        public int type;
        public int lineNumber;

        /** 注释字符串索引，-1 表示无 */
        public int comment = -1;

        // START_NS/END_NS：命名空间前缀与 uri
        public int prefix = -1;
        public int uri = -1;

        // START_TAG/END_TAG：命名空间(uri 字符串索引，-1=无命名空间) 与元素名
        public int ns = -1;
        public int name = -1;

        // START_TAG 的属性
        public List<Attr> attrs;

        // CDATA
        public int data = -1;
    }

    /**
     * 属性。ns/name 均为字符串池索引；value 存原始 typedValue。
     */
    public static final class Attr {
        /** 属性命名空间(uri)字符串索引，-1 表示无（默认命名空间属性） */
        public int ns = -1;
        /** 属性名索引 */
        public int name;
        /** 原始字符串值索引，-1 表示无（如布尔/数值属性） */
        public int rawValue = -1;
        /** typedValue.dataType（0x03=STRING，0x10=INT_DEC，0x12=INT_BOOLEAN…） */
        public int valueType;
        /** typedValue.data 数值 */
        public long valueData;
        /** 是否为字符串类型的便捷判断 */
        public boolean isString() {
            return valueType == 0x03;
        }

        @Override
        public String toString() {
            return "Attr{name=" + name + ",ns=" + ns + ",type=" + valueType + ",data=" + valueData + "}";
        }
    }

    /* ------------------------------------------------------------------ */
    /* 解析工具（little-endian）                                            */
    /* ------------------------------------------------------------------ */

    public static int u16(byte[] d, int o) {
        return (d[o] & 0xff) | ((d[o + 1] & 0xff) << 8);
    }

    public static long u32(byte[] d, int o) {
        return (long) (d[o] & 0xff)
                | ((long) (d[o + 1] & 0xff) << 8)
                | ((long) (d[o + 2] & 0xff) << 16)
                | ((long) (d[o + 3] & 0xff) << 24);
    }

    /** 返回 (u32 截断为 int)。0xFFFFFFFF 会返回 -1，正好代表"无"。 */
    public static int u32i(byte[] d, int o) {
        return (int) u32(d, o);
    }

    /** 把全 1 的 -1 还原为无符号表示，便于与 0xFFFFFFFF 比较 */
    public static long toUnsigned(int v) {
        return v & 0xFFFFFFFFL;
    }

    /* ------------------------------------------------------------------ */
    /* 解析入口                                                            */
    /* ------------------------------------------------------------------ */

    /**
     * 解析整个 AXML 文件。
     *
     * @param data AXML 字节
     * @param start 起始偏移（通常 0）
     * @param length 长度
     */
    public static Axml parse(byte[] data, int start, int length) {
        Axml ax = new Axml();
        int end = start + length;
        // XML 头
        int fileType = u16(data, start);
        int headerSize = u16(data, start + 2);
        long fileSize = u32(data, start + 4);
        if (fileType != RES_XML_TYPE) {
            throw new IllegalArgumentException("不是 AndroidManifest 二进制 XML（type=0x" + Integer.toHexString(fileType) + "）");
        }
        int pos = start + headerSize;
        while (pos + 8 <= end) {
            int ctype = u16(data, pos);
            int ch = u16(data, pos + 2);
            int csize = (int) u32(data, pos + 4);
            if (csize < 8) {
                break;
            }
            switch (ctype) {
                case RES_STRING_POOL_TYPE:
                    readStringPool(ax, data, pos, csize);
                    break;
                case RES_XML_RESOURCE_MAP_TYPE:
                    readResourceMap(ax, data, pos, csize);
                    break;
                case RES_XML_START_NAMESPACE_TYPE:
                    readNs(ax, NODE_START_NS, data, pos);
                    break;
                case RES_XML_END_NAMESPACE_TYPE:
                    readNs(ax, NODE_END_NS, data, pos);
                    break;
                case RES_XML_START_ELEMENT_TYPE:
                    readStartTag(ax, data, pos, csize);
                    break;
                case RES_XML_END_ELEMENT_TYPE:
                    readEndTag(ax, data, pos);
                    break;
                case RES_XML_CDATA_TYPE:
                    readCData(ax, data, pos);
                    break;
                default:
                    // 未知 chunk，跳过
                    break;
            }
            pos += csize;
        }
        return ax;
    }

    /** 字符串池 */
    private static void readStringPool(Axml ax, byte[] d, int base, long size) {
        long stringCount = u32(d, base + 8);
        long styleCount = u32(d, base + 12);
        long flags = u32(d, base + 16);
        long stringsStart = u32(d, base + 20);
        boolean utf8 = (flags & UTF8_FLAG) != 0;
        ax.poolUtf8 = utf8;

        int n = (int) stringCount;
        for (int i = 0; i < n; i++) {
            int off = (int) u32(d, base + 28 + i * 4);
            int strPos = (int) (base + stringsStart) + off;
            String s = utf8 ? readUtf8String(d, strPos) : readUtf16String(d, strPos);
            ax.strings.add(s == null ? "" : s);
        }
        // styleCount 通常为 0，忽略样式区
    }

    private static String readUtf16String(byte[] d, int p) {
        int lenWord = u16(d, p);
        p += 2;
        long charLen;
        if ((lenWord & 0x8000) != 0) {
            int low = u16(d, p);
            p += 2;
            charLen = ((long) (lenWord & 0x7FFF) << 16) | low;
        } else {
            charLen = lenWord & 0xFFFF;
        }
        if (charLen <= 0) {
            return "";
        }
        // 直接按 UTF-16LE 构建
        StringBuilder sb = new StringBuilder((int) charLen);
        for (int i = 0; i < charLen; i++) {
            sb.append((char) u16(d, p + i * 2));
        }
        return sb.toString();
    }

    private static String readUtf8String(byte[] d, int p) {
        // UTF-8 字符串布局：[byteLen][charLen][utf8 bytes][0x00]
        int[] pos = new int[]{p};
        int byteLen = readUtf8Len(d, pos);
        readUtf8Len(d, pos); // charLen（utf16 字符数），此处不需要
        int cur = pos[0];
        if (byteLen <= 0) {
            return "";
        }
        try {
            return new String(d, cur, byteLen, "UTF-8");
        } catch (Exception e) {
            return "";
        }
    }

    /** 读取 UTF-8 变长长度；pos 数组传出推进后的位置 */
    private static int readUtf8Len(byte[] d, int[] pos) {
        int p = pos[0];
        int b = d[p++] & 0xff;
        if ((b & 0x80) == 0) {
            pos[0] = p;
            return b;
        }
        int b2 = d[p++] & 0xff;
        pos[0] = p;
        return ((b & 0x7F) << 8) | b2;
    }

    /** 资源映射：array[pos] -> 资源id（pos=字符串池索引） */
    private static void readResourceMap(Axml ax, byte[] d, int base, long size) {
        int count = (int) ((size - 8) / 4);
        for (int i = 0; i < count; i++) {
            long v = u32(d, base + 8 + i * 4);
            if (v != 0) {
                ax.resourceMap.put(i, (int) v);
            }
        }
    }

    private static void readNs(Axml ax, int type, byte[] d, int base) {
        Node n = new Node();
        n.type = type;
        n.lineNumber = u32i(d, base + 8);
        n.comment = u32i(d, base + 12);
        n.prefix = u32i(d, base + 16);
        n.uri = u32i(d, base + 20);
        ax.nodes.add(n);
    }

    private static void readStartTag(Axml ax, byte[] d, int base, long size) {
        Node n = new Node();
        n.type = NODE_START_TAG;
        n.lineNumber = u32i(d, base + 8);
        n.comment = u32i(d, base + 12);
        n.ns = u32i(d, base + 16);
        n.name = u32i(d, base + 20);
        int attributeStart = u16(d, base + 24);
        int attributeSize = u16(d, base + 26);
        int attributeCount = u16(d, base + 28);
        // 关键：attributeStart 是相对 ResXMLTree_attrExt 结构（元素偏移 16）的偏移，
        // 而非相对元素起点。aapt2 输出 attributeStart=20，属性实际位于元素偏移 36。
        int ap = base + 16 + attributeStart;
        n.attrs = new ArrayList<Attr>(attributeCount);
        for (int i = 0; i < attributeCount; i++) {
            Attr a = new Attr();
            a.ns = u32i(d, ap);
            a.name = u32i(d, ap + 4);
            a.rawValue = u32i(d, ap + 8); // 0xFFFFFFFF -> -1
            a.valueData = u32(d, ap + 16); // typedValue.data
            a.valueType = d[ap + 15] & 0xff; // dataType
            n.attrs.add(a);
            ap += attributeSize;
        }
        ax.nodes.add(n);
    }

    private static void readEndTag(Axml ax, byte[] d, int base) {
        Node n = new Node();
        n.type = NODE_END_TAG;
        n.lineNumber = u32i(d, base + 8);
        n.comment = u32i(d, base + 12);
        n.ns = u32i(d, base + 16);
        n.name = u32i(d, base + 20);
        ax.nodes.add(n);
    }

    private static void readCData(Axml ax, byte[] d, int base) {
        Node n = new Node();
        n.type = NODE_CDATA;
        n.lineNumber = u32i(d, base + 8);
        n.comment = u32i(d, base + 12);
        n.data = u32i(d, base + 16);
        u32i(d, base + 20); // typedValue.size
        u32i(d, base + 24); // typedValue.res0/dataType/data
        ax.nodes.add(n);
    }

    /* ------------------------------------------------------------------ */
    /* 便捷访问                                                            */
    /* ------------------------------------------------------------------ */

    /** 返回字符串索引对应的文本（-1 返回 null） */
    public String str(int idx) {
        if (idx < 0 || idx >= strings.size()) {
            return null;
        }
        return strings.get(idx);
    }

    /** intern：已存在返回原索引，否则追加并返回新索引 */
    public int intern(String s) {
        int idx = strings.indexOf(s);
        if (idx >= 0) {
            return idx;
        }
        strings.add(s);
        return strings.size() - 1;
    }

    /** 查找 src 属性中 android 命名空间的属性，返回其值；找不到返回 -1 */
    public int getAndroidAttrString(Node tag, String attrName) {
        int androidNs = strings.indexOf("http://schemas.android.com/apk/res/android");
        for (Attr a : tag.attrs) {
            if (a.ns == androidNs && attrName.equals(str(a.name)) && a.isString()) {
                return (int) a.valueData;
            }
        }
        return -1;
    }

    /** 节点是否为给定元素名（元素一般无命名空间） */
    public boolean isTag(Node n, String localName) {
        if (n.type != NODE_START_TAG) {
            return false;
        }
        return localName.equals(str(n.name));
    }
}