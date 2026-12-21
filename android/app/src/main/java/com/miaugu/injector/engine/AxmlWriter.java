package com.miaugu.injector.engine;

import com.miaugu.injector.engine.Axml.Attr;
import com.miaugu.injector.engine.Axml.Node;

import java.io.ByteArrayOutputStream;

/**
 * 把 {@link Axml} 内存模型序列化回二进制 AXML。
 *
 * <p>要点：</p>
 * <ul>
 *   <li>字符串池统一输出为 <b>UTF-16</b>（flags=0）。UTF-16 池每个字符串是
 *       [length u16][UTF-16LE 序列][0x0000 结束符]，编码无二义性，安装稳定性最高。</li>
 *   <li>为保证原有字符串索引不被破坏，写入时按 <b>原有顺序</b>输出全部字符串，
 *       仅在最末尾追加新字符串；因此所有旧节点对字符串池的引用自动保持有效。</li>
 *   <li>资源映射 array[pos] = 资源id（pos 是字符串池索引）。新属性名若带有
 *       android 命名空间，会补齐其资源 id。</li>
 * </ul>
 */
public final class AxmlWriter {

    private AxmlWriter() {
    }

    public static byte[] write(Axml ax) {
        byte[] pool = buildStringPool(ax);
        byte[] resMap = buildResourceMap(ax);
        byte[] body = buildNodes(ax);

        int total = 8 + pool.length + resMap.length + body.length;
        ByteArrayOutputStream out = new ByteArrayOutputStream(total);
        // XML 头
        putU16(out, Axml.RES_XML_TYPE);
        putU16(out, 0x0008);
        putU32(out, total);
        out.write(pool, 0, pool.length);
        out.write(resMap, 0, resMap.length);
        out.write(body, 0, body.length);
        return out.toByteArray();
    }

    /* ---------------- 字符串池（UTF-16） ---------------- */

    private static byte[] buildStringPool(Axml ax) {
        int n = ax.strings.size();
        int offsetTableBytes = n * 4;
        int stringsStart = 28 + offsetTableBytes;

        // 先算每个字符串的字节大小，从而得到偏移
        int[] offsets = new int[n];
        int[] sizes = new int[n];
        int cursor = 0;
        for (int i = 0; i < n; i++) {
            offsets[i] = cursor;
            sizes[i] = lenOfString16(ax.strings.get(i));
            cursor += sizes[i];
        }

        ByteArrayOutputStream out = new ByteArrayOutputStream(stringsStart + cursor);
        putU16(out, Axml.RES_STRING_POOL_TYPE);   // type
        putU16(out, 0x001C);                       // headerSize = 28
        putU32(out, stringsStart + cursor);        // size（占位，下面可能补零对齐）
        putU32(out, n);                            // stringCount
        putU32(out, 0);                            // styleCount
        putU32(out, 0);                            // flags = 0 (UTF-16)
        putU32(out, stringsStart);                 // stringsStart
        putU32(out, 0);                            // stylesStart
        for (int i = 0; i < n; i++) {
            putU32(out, offsets[i]);
        }
        for (int i = 0; i < n; i++) {
            writeString16(out, ax.strings.get(i));
        }
        // aapt2 / ResXMLTree 要求每个 chunk 的 size 4 字节对齐。
        // 字符串数据整体未必是 4 的倍数，这里在末尾补零把池大小对齐到 4。
        int poolSize = stringsStart + cursor;
        int padded = (poolSize + 3) & ~3;
        while (out.size() < padded) {
            out.write(0);
        }
        // 回填真正的 size（含补零）
        byte[] bytes = out.toByteArray();
        putU32At(bytes, 4, bytes.length);
        return bytes;
    }

    private static void putU32At(byte[] d, int off, long v) {
        d[off] = (byte) (v & 0xff);
        d[off + 1] = (byte) ((v >>> 8) & 0xff);
        d[off + 2] = (byte) ((v >>> 16) & 0xff);
        d[off + 3] = (byte) ((v >>> 24) & 0xff);
    }

    private static int lenOfString16(String s) {
        int len = s.length();
        int n = 2; // length word
        if (len > 0x7FFF) {
            n += 2; // 高位字
        }
        return n + len * 2 + 2; // + len*2 字符 + 2 终止符
    }

    private static void writeString16(ByteArrayOutputStream out, String s) {
        int len = s.length();
        if (len > 0x7FFF) {
            int high = len >>> 16;
            int low = len & 0xFFFF;
            putU16(out, 0x8000 | high);
            putU16(out, low);
        } else {
            putU16(out, len);
        }
        for (int i = 0; i < len; i++) {
            putU16(out, s.charAt(i));
        }
        putU16(out, 0); // 终止符
    }

    /* ---------------- 资源映射 ---------------- */

    private static byte[] buildResourceMap(Axml ax) {
        if (ax.resourceMap.isEmpty()) {
            return new byte[0];
        }
        int maxKey = 0;
        for (Integer k : ax.resourceMap.keySet()) {
            if (k > maxKey) {
                maxKey = k;
            }
        }
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        putU16(out, Axml.RES_XML_RESOURCE_MAP_TYPE);
        putU16(out, 0x0008);
        putU32(out, 8 + (maxKey + 1) * 4L);
        for (int i = 0; i <= maxKey; i++) {
            Integer id = ax.resourceMap.get(i);
            putU32(out, id == null ? 0L : id.longValue());
        }
        return out.toByteArray();
    }

    /* ---------------- 节点 ---------------- */

    private static byte[] buildNodes(Axml ax) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        for (Node n : ax.nodes) {
            switch (n.type) {
                case Axml.NODE_START_NS:
                case Axml.NODE_END_NS:
                    writeNs(out, n);
                    break;
                case Axml.NODE_START_TAG:
                    writeStartTag(out, n);
                    break;
                case Axml.NODE_END_TAG:
                    writeEndTag(out, n);
                    break;
                case Axml.NODE_CDATA:
                    writeCData(out, n);
                    break;
                default:
                    break;
            }
        }
        return out.toByteArray();
    }

    private static void writeNs(ByteArrayOutputStream out, Node n) {
        int type = n.type == Axml.NODE_START_NS
                ? Axml.RES_XML_START_NAMESPACE_TYPE : Axml.RES_XML_END_NAMESPACE_TYPE;
        putU16(out, type);
        putU16(out, 0x0010); // headerSize=16
        putU32(out, 24);     // size
        putU32(out, n.lineNumber);
        putU32(out, n.comment < 0 ? 0xFFFFFFFFL : n.comment);
        putU32(out, n.prefix < 0 ? 0xFFFFFFFFL : n.prefix);
        putU32(out, n.uri < 0 ? 0xFFFFFFFFL : n.uri);
    }

    private static void writeStartTag(ByteArrayOutputStream out, Node n) {
        int attrCount = n.attrs == null ? 0 : n.attrs.size();
        long size = 36L + (long) attrCount * 20;
        putU16(out, Axml.RES_XML_START_ELEMENT_TYPE);
        putU16(out, 0x0010);   // headerSize=16
        putU32(out, size);
        putU32(out, n.lineNumber);
        putU32(out, n.comment < 0 ? 0xFFFFFFFFL : n.comment);
        putU32(out, n.ns < 0 ? 0xFFFFFFFFL : n.ns);
        putU32(out, n.name < 0 ? 0xFFFFFFFFL : n.name);
        putU16(out, 20);           // attributeStart（相对 attrExt 结构=偏移16，故 16+20=36 处为属性区）
        putU16(out, 20);           // attributeSize
        putU16(out, attrCount);    // attributeCount
        putU16(out, 0);            // idIndex
        putU16(out, 0);            // classIndex
        putU16(out, 0);            // styleIndex
        if (n.attrs != null) {
            for (Attr a : n.attrs) {
                putU32(out, a.ns < 0 ? 0xFFFFFFFFL : a.ns);
                putU32(out, a.name);
                putU32(out, a.rawValue < 0 ? 0xFFFFFFFFL : a.rawValue);
                putU16(out, 8);    // typedValue.size
                out.write(0);      // res0
                out.write(a.valueType & 0xff); // dataType
                putU32(out, a.valueData);
            }
        }
    }

    private static void writeEndTag(ByteArrayOutputStream out, Node n) {
        putU16(out, Axml.RES_XML_END_ELEMENT_TYPE);
        putU16(out, 0x0010);
        putU32(out, 24);
        putU32(out, n.lineNumber);
        putU32(out, n.comment < 0 ? 0xFFFFFFFFL : n.comment);
        putU32(out, n.ns < 0 ? 0xFFFFFFFFL : n.ns);
        putU32(out, n.name < 0 ? 0xFFFFFFFFL : n.name);
    }

    private static void writeCData(ByteArrayOutputStream out, Node n) {
        putU16(out, Axml.RES_XML_CDATA_TYPE);
        putU16(out, 0x0010);
        putU32(out, 28);
        putU32(out, n.lineNumber);
        putU32(out, n.comment < 0 ? 0xFFFFFFFFL : n.comment);
        putU32(out, n.data < 0 ? 0xFFFFFFFFL : n.data);
        putU16(out, 8);
        out.write(0);
        out.write(0x03); // STRING（CDATA 一般是字符串）
        putU32(out, n.data < 0 ? 0xFFFFFFFFL : n.data);
    }

    /* ---------------- 基础写入 ---------------- */

    private static void putU16(ByteArrayOutputStream out, int v) {
        out.write(v & 0xff);
        out.write((v >>> 8) & 0xff);
    }

    private static void putU32(ByteArrayOutputStream out, long v) {
        out.write((int) (v & 0xff));
        out.write((int) ((v >>> 8) & 0xff));
        out.write((int) ((v >>> 16) & 0xff));
        out.write((int) ((v >>> 24) & 0xff));
    }

    /**
     * 便捷：构造一个不带命名空间的元素开始节点。
     */
    public static Node startTag(String name) {
        Node n = new Node();
        n.type = Axml.NODE_START_TAG;
        n.ns = -1;
        return n;
    }

    /**
     * 便捷：构造与开始节点配对的无属性结束节点。
     */
    public static Node endTag(Node start) {
        Node n = new Node();
        n.type = Axml.NODE_END_TAG;
        n.ns = start.ns;
        n.name = start.name;
        return n;
    }
}