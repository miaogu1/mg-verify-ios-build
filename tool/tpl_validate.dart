import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';

void main() {
  final base = '/workspace/cookieweb_app/assets/docking_templates';
  var pass = 0, fail = 0;

  void check(String name, bool ok) {
    print('${ok ? "PASS" : "FAIL"}  $name');
    ok ? pass++ : fail++;
  }

  // 1) Lua 文本替换
  {
    final raw = File('$base/lua-rc4_template.lua').readAsBytesSync();
    var t = utf8.decode(raw);
    final before = t.contains('local appId = 6');
    t = t.replaceAll('local appId = 6', 'local appId = 777');
    t = t.replaceAll('local encryptKey = "fedndJmWsPhMfa6sTDi74mjbcWtxJs2T"',
        'local encryptKey = "NEWENCKEYYY"');
    check('lua 找到占位行并替换',
        before && t.contains('local appId = 777') && t.contains('NEWENCKEYYY'));
  }

  // 2) Shell zip 保二进制 + 替换 main.sh
  {
    final bytes = File('$base/shell-rc4_template.zip').readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);
    var touched = 0;
    var binaryPreserved = 0;
    final out = Archive();
    for (final f in archive) {
      var c = f.content as List<int>;
      if (f.name.endsWith('shell/main.sh')) {
        final s = utf8.decode(c);
        if (s.contains('local appId="65"')) touched++;
        c = utf8.encode(s.replaceAll('local appId="65"', 'local appId="888"'));
      } else if (f.name.contains('network-go-cli')) {
        binaryPreserved++;
      }
      out.addFile(ArchiveFile(f.name, c.length, c));
    }
    final zipped = ZipEncoder().encode(out);
    final back = ZipDecoder().decodeBytes(zipped!);
    var found = false;
    for (final f in back) {
      if (f.name.endsWith('shell/main.sh')) {
        found = utf8.decode(f.content as List<int>).contains('local appId="888"');
      }
    }
    check('shell 替换 main.sh 且保留二进制', touched == 1 && binaryPreserved == 3 && found);
  }

  // 3) 中文目录 java-aide + 替换 MainActivity
  {
    final bytes = File('$base/java-aide_template.zip').readAsBytesSync();
    final a = ZipDecoder().decodeBytes(bytes);
    var hit = false;
    final out = Archive();
    for (final f in a) {
      var c = f.content as List<int>;
      if (f.name.endsWith('MainActivity.java')) {
        final s = utf8.decode(c);
        hit = s.contains('private static final int APPID = 1480;');
        c = utf8.encode(s.replaceAll(
            'private static final int APPID = 1480;',
            'private static final int APPID = 12345;'));
      }
      out.addFile(ArchiveFile(f.name, c.length, c));
    }
    final zipped = ZipEncoder().encode(out);
    final back = ZipDecoder().decodeBytes(zipped!);
    var found = false;
    for (final f in back) {
      if (f.name.endsWith('MainActivity.java')) {
        found = utf8.decode(f.content as List<int>).contains('APPID = 12345;');
      }
    }
    check('java-aide 解包含中文目录+替换 MainActivity', hit && found);
  }

  // 4) h5 解出 html
  {
    final bytes = File('$base/h5-rc4_template.zip').readAsBytesSync();
    final a = ZipDecoder().decodeBytes(bytes);
    check('h5 可解包出 html',
        a.any((f) => f.name.toLowerCase().endsWith('.html')));
  }

  // 5) python 替换
  {
    final bytes = File('$base/python-rc4_template.zip').readAsBytesSync();
    final a = ZipDecoder().decodeBytes(bytes);
    var hit = false;
    final out = Archive();
    for (final f in a) {
      var c = f.content as List<int>;
      if (f.name.endsWith('excel_handler/main.py')) {
        hit = utf8.decode(c).contains('app_id = 73');
      }
      out.addFile(ArchiveFile(f.name, c.length, c));
    }
    ZipEncoder().encode(out);
    check('python 可解包并定位 main.py', hit);
  }

  print('\n== pass=$pass fail=$fail ==');
  exit(fail == 0 ? 0 : 1);
}