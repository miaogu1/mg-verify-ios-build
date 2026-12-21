import 'dart:convert';
import 'dart:typed_data';

import 'package:cookieweb_app/pages/docking/template_injector.dart';
import 'package:flutter_test/flutter_test.dart';

/// 构造一个最小可用的 thin arm64 Mach-O 主程序：
/// - __TEXT 段：fileoff 0，filesize/vmsize 0x8000
/// - 一个 __text section：offset 0x1000 size 0x1000
/// - LC_MAIN：原入口 0x1000
/// - 尾部 0x2000..0x8000 为全 0 空隙，可放自检代码
Uint8List buildSyntheticMain({int fileSize = 0x8000, int textSize = 0x1000}) {
  final dylibPath = '@executable_path/Frameworks/HuantyAuth.dylib';
  final dylibName = utf8.encode(dylibPath);
  final dylibCmdSize = ((24 + dylibName.length + 1) + 7) & ~7;
  const segCmdSize = 72 + 80; // segment_command_64 + 1 section_64
  const mainCmdSize = 24;
  final sizeofcmds = segCmdSize + mainCmdSize + dylibCmdSize;

  final out = Uint8List(fileSize);
  final bd = ByteData.sublistView(out);
  // mach_header_64
  bd.setUint32(0, 0xfeedfacf, Endian.little);
  bd.setUint32(4, 0x0100000c, Endian.little); // CPU_TYPE_ARM64
  bd.setUint32(8, 0, Endian.little);
  bd.setUint32(12, 2, Endian.little); // MH_EXECUTE
  bd.setUint32(16, 3, Endian.little); // ncmds
  bd.setUint32(20, sizeofcmds, Endian.little);
  bd.setUint32(24, 0, Endian.little);
  bd.setUint32(28, 0, Endian.little);

  int off = 32;
  // LC_SEGMENT_64 __TEXT
  bd.setUint32(off, 0x19, Endian.little);
  bd.setUint32(off + 4, segCmdSize, Endian.little);
  out.setRange(off + 8, off + 8 + 6, utf8.encode('__TEXT'));
  bd.setUint64(off + 24, 0x100000000, Endian.little); // vmaddr
  bd.setUint64(off + 32, fileSize, Endian.little); // vmsize
  bd.setUint64(off + 40, 0, Endian.little); // fileoff
  bd.setUint64(off + 48, fileSize, Endian.little); // filesize
  bd.setUint32(off + 56, 5, Endian.little);
  bd.setUint32(off + 60, 5, Endian.little);
  bd.setUint32(off + 64, 1, Endian.little); // nsects
  bd.setUint32(off + 68, 0, Endian.little);
  // section_64 __text
  final so = off + 72;
  out.setRange(so, so + 6, utf8.encode('__text'));
  out.setRange(so + 16, so + 16 + 6, utf8.encode('__TEXT'));
  bd.setUint64(so + 32, 0x100000000 + 0x1000, Endian.little); // addr
  bd.setUint64(so + 40, textSize, Endian.little); // size
  bd.setUint32(so + 48, 0x1000, Endian.little); // offset
  bd.setUint32(so + 52, 2, Endian.little);
  off += segCmdSize;

  // LC_MAIN
  bd.setUint32(off, 0x80000028, Endian.little);
  bd.setUint32(off + 4, mainCmdSize, Endian.little);
  bd.setUint64(off + 8, 0x1000, Endian.little); // entryoff
  bd.setUint64(off + 16, 0, Endian.little);
  off += mainCmdSize;

  // LC_LOAD_DYLIB（模拟已注入主库）
  bd.setUint32(off, 0xc, Endian.little);
  bd.setUint32(off + 4, dylibCmdSize, Endian.little);
  bd.setUint32(off + 8, 24, Endian.little);
  out.setRange(off + 24, off + 24 + dylibName.length, dylibName);
  return out;
}

void main() {
  test('主程序自检：写入 __TEXT 空隙、改 LC_MAIN 入口、补丁值正确', () {
    final src = buildSyntheticMain();
    final out = TemplateInjector.machoEmbedSelfCheckForTest(src);
    final bd = ByteData.sublistView(out);
    final ncmds = bd.getUint32(16, Endian.little);
    int off = 32;
    int? entry;
    for (int i = 0; i < ncmds; i++) {
      final cmd = bd.getUint32(off, Endian.little);
      final cs = bd.getUint32(off + 4, Endian.little);
      if (cmd == 0x80000028) entry = bd.getUint64(off + 8, Endian.little);
      off += cs;
    }
    // 尾部空隙从 0x2000 开始（16 字节对齐）
    expect(entry, 0x2000, reason: 'LC_MAIN 应改为自检代码入口');
    // C = 0x2000，原入口 entryoff = 0x1000
    final loC = 0x2000 & 0xffff, hiC = (0x2000 >> 16) & 0xffff;
    expect(bd.getUint32(0x2000 + 0x08, Endian.little),
        0xD2800000 | (loC << 5) | 17);
    expect(bd.getUint32(0x2000 + 0x0c, Endian.little),
        0xF2A00000 | (hiC << 5) | 17);
    final loE = 0x1000 & 0xffff, hiE = (0x1000 >> 16) & 0xffff;
    expect(bd.getUint32(0x2000 + 0x58, Endian.little),
        0xD2800000 | (loE << 5) | 17);
    expect(bd.getUint32(0x2000 + 0x5c, Endian.little),
        0xF2A00000 | (hiE << 5) | 17);
    // 末尾 brk 指令仍在
    expect(bd.getUint32(0x2000 + 0x68, Endian.little), 0xD4200020);
    // 原 __text 内容不应被改动
    for (int i = 0x1000; i < 0x2000; i++) {
      expect(out[i], 0);
    }
  });

  test('主程序自检：没有可用全零空隙时抛异常（由调用方降级守护库）', () {
    final src = buildSyntheticMain(fileSize: 0x2000, textSize: 0x1000);
    // 把 load commands 之后的头部空洞填非零（真实 App 头部常含其它数据），只剩无空隙
    final lcend = 32 + ByteData.sublistView(src).getUint32(20, Endian.little);
    for (int i = lcend; i < 0x1000; i++) {
      src[i] = 0xAA;
    }
    expect(() => TemplateInjector.machoEmbedSelfCheckForTest(src),
        throwsA(isA<Exception>()));
  });

  test('LC_LOAD_DYLIB 注入：正确按 section.offset 计算空洞，不误用 size', () {
    final src = buildSyntheticMain();
    final out = TemplateInjector.machoInjectLoadDylibsForTest(
        src, ['@executable_path/Frameworks/Other.dylib']);
    final bd = ByteData.sublistView(out);
    expect(bd.getUint32(16, Endian.little), 4, reason: 'ncmds 应加 1');
    final ncmds = bd.getUint32(16, Endian.little);
    int off = 32;
    bool foundDup = false;
    for (int i = 0; i < ncmds; i++) {
      final cmd = bd.getUint32(off, Endian.little);
      final cs = bd.getUint32(off + 4, Endian.little);
      if (cmd == 0xc) {
        final no = bd.getUint32(off + 8, Endian.little);
        final name = String.fromCharCodes(out.sublist(off + no, off + cs))
            .replaceAll(RegExp(r'\x00+$'), '');
        if (name == '@executable_path/Frameworks/Other.dylib') {
          foundDup = true;
        }
      }
      off += cs;
    }
    expect(foundDup, isTrue);
  });
}
