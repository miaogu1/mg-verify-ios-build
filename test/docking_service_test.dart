import 'package:flutter_test/flutter_test.dart';

import 'package:cookieweb_app/pages/docking/docking_service.dart';
import 'package:cookieweb_app/pages/docking/docking_api.dart';

/// 内存假后端：完整模拟一键对接的 4 步所需接口。
/// 初始状态：无版本号、无变量、安全配置为「空加密」，对应一个全新应用。
/// 跑完 fetchAll 后应被自动补齐为 java_aide 所需的 RC4/16进制/MD5 全加密配置。
class FakeDockingApi implements DockingApi {
  bool confirmResult = true; // 是否同意改写配置
  bool saveReject = false; // 模拟保存被拒
  int _varSeq = 100;

  // 内存变量表
  final List<Map<String, dynamic>> _vars = [];

  // 当前安全配置（初始与 java_aide 要求不一致 → 应触发确认）
  Map<String, dynamic> _secConfig = {
    'appId': 1,
    'encryptType': 0,
    'encodeType': 1,
    'reqType': 0,
    'resType': 0,
    'safeCode': 0,
    'signType': 0,
    'signRule': 0,
    'signTimeSub': 0,
    'signAlgorithm': '{"all":[]}',
    'encryptKey': <String, dynamic>{},
  };

  // 记录调用，便于断言
  int configSaveCount = 0;
  final List<Map<String, dynamic>> savedConfigs = [];
  bool versionEnsured = false;

  @override
  Future<Map<String, dynamic>> getAppList(Map<String, dynamic> data) async =>
      _ok({
        'data': [
          {
            'id': 1,
            'name': '测试单码应用',
            'appKey': 'TESTAPPKEY1234567890',
            'type': 0,
            'isDisable': 0,
            'isDelete': 0,
          },
          {
            'id': 2,
            'name': '停用应用',
            'appKey': 'DISABLEDKEY',
            'type': 0,
            'isDisable': 1,
            'isDelete': 0,
          },
        ]
      });

  @override
  Future<Map<String, dynamic>> getVersionList(
          Map<String, dynamic> data) async =>
      _ok({
        'data': (data['appId'] == 1 && versionEnsured)
            ? [
                {'num': '1.0.0'},
                {'num': '0.9.0'},
              ]
            : <Map>[]
      });

  @override
  Future<Map<String, dynamic>> addVersion(Map<String, dynamic> data) async {
    if (data['appId'] == 1) versionEnsured = true;
    return _ok({'data': <String, dynamic>{}});
  }

  @override
  Future<Map<String, dynamic>> getVariableList(
          Map<String, dynamic> data) async =>
      _ok({'data': List<Map<String, dynamic>>.from(_vars)});

  @override
  Future<Map<String, dynamic>> addVariable(Map<String, dynamic> data) async {
    final v = {
      'id': _varSeq++,
      'appId': data['appId'],
      'name': data['name'],
      'content': data['content'],
    };
    _vars.add(v);
    return _ok({'data': v});
  }

  @override
  Future<Map<String, dynamic>> getEncryptionConfig(String appId) async =>
      _ok(_secConfig); // 与真实后端一致：data 即为配置对象本身

  @override
  Future<Map<String, dynamic>> saveEncryptionConfig(
      Map<String, dynamic> data) async {
    configSaveCount++;
    savedConfigs.add(Map<String, dynamic>.from(data));
    if (saveReject) return _fail('保存配置被拒绝');
    _secConfig = Map<String, dynamic>.from(data);
    final ek = _secConfig['encryptKey'];
    // 模拟后端 JSON 化存储
    if (ek is Map) _secConfig['encryptKey'] = ek;
    return _ok({'data': <String, dynamic>{}});
  }

  @override
  Future<Map<String, dynamic>> generateRsaKeys() async => _ok({
        'data': {
          'public': 'FAKE_RSA_PUBLIC',
          'private': 'FAKE_RSA_PRIVATE',
        }
      });

  @override
  Future<Map<String, dynamic>> genDhKey() async => _ok({
        'public': 'FAKE_DH_PUBLIC',
        'private': 'FAKE_DH_PRIVATE',
      });

  @override
  Future<Map<String, dynamic>> genSm2Key() async => _ok({
        'data': {
          'public': 'FAKE_SM2_PUBLIC',
          'private': 'FAKE_SM2_PRIVATE',
        }
      });

  @override
  Future<Map<String, dynamic>> getSecurityConfig(
      String appId, int appType) async {
    if (readSecReject) return _fail('读取失败');
    // 与真实后端一致：形如 { "code":1, "data": { ... , "heartTime":30 } }
    // heartTime 用字符串数字返回，验证 fetchAll 能正确解析。
    return _ok({
      ..._secConfig,
      'heartTime': (heartTimeSec).toString(),
      'heartCount': (heartCountSec).toString(),
      'heartExtentTime': (heartExtentTimeSec).toString(),
    });
  }

  // 后台安全配置心跳（秒），默认 30
  int heartTimeSec = 30;

  // 后台安全配置「最大心跳失败次数」，默认 5（与 realtime /unbind 一致，字符串返回）
  int heartCountSec = 5;

  // 后台安全配置「心跳延时恢复」，默认 5
  int heartExtentTimeSec = 5;

  // 记录通过 saveSecurityConfig 保存到后台的安全配置
  final List<Map<String, dynamic>> savedSecConfigs = [];
  bool saveSecReject = false;
  bool readSecReject = false;
  bool saveSecNoop = false;

  @override
  Future<Map<String, dynamic>> saveSecurityConfig(
      Map<String, dynamic> data, int appType) async {
    if (saveSecReject) return _fail('保存被拒');
    savedSecConfigs.add(Map<String, dynamic>.from(data));
    if (!saveSecNoop) {
      heartTimeSec = int.parse('${data['heartTime']}');
      heartCountSec = int.parse('${data['heartCount']}');
      heartExtentTimeSec = int.parse('${data['heartExtentTime']}');
    }
    return _ok({'ok': true});
  }

  Map<String, dynamic> _ok(Object data) =>
      {'code': 1, 'msg': '成功', 'data': data};

  Map<String, dynamic> _fail(String msg) => {'code': -1, 'msg': msg};

  /// 断言：安全配置已按要求补齐并保存
  Map<String, dynamic> get latestSavedConfig =>
      savedConfigs.isEmpty ? {} : savedConfigs.last;
}

void main() {
  test('heartbeat read failure stops generation', () async {
    final api = FakeDockingApi()..readSecReject = true;
    await expectLater(
        DockingService.test(api).ensureHeartbeatStep(
            DockingResult(injectionType: 'java', appId: 1), _Log((_) {})),
        throwsException);
    expect(api.savedSecConfigs, isEmpty);
  });
  test('heartbeat rejected save stops generation', () async {
    final api = FakeDockingApi()
      ..heartTimeSec = 15
      ..saveSecReject = true;
    await expectLater(
        DockingService.test(api).ensureHeartbeatStep(
            DockingResult(injectionType: 'java', appId: 1), _Log((_) {}),
            confirmChanges: (_) async => true),
        throwsException);
  });
  test('heartbeat successful response but stale data stops generation',
      () async {
    final api = FakeDockingApi()
      ..heartTimeSec = 15
      ..saveSecNoop = true;
    await expectLater(
        DockingService.test(api).ensureHeartbeatStep(
            DockingResult(injectionType: 'java', appId: 1), _Log((_) {}),
            confirmChanges: (_) async => true),
        throwsException);
  });
  test('DH mode is AES and config is saved once with complete keypair',
      () async {
    final api = FakeDockingApi();
    api._secConfig['encryptKey'] = {
      'dh': {'mode': 'DES', 'publicKey': 'public', 'privateKey': 'private'}
    };
    final result = await DockingService.test(api).fetchAll('java', 1,
        logger: _Log((_) {}), confirmChanges: (_) async => true);
    expect(result.securityConfig!.encryptKey['dh']['mode'], 'AES');
    expect(api.configSaveCount, 1);
    expect(
        api.savedConfigs.single['encryptKey'].toString(), contains('private'));
  });

  test('fetchAll 全新应用：自动补版本号/创建变量/补齐 DH 安全配置', () async {
    final api = FakeDockingApi();
    final service = DockingService.test(api);
    final logs = <String>[];

    final result = await service.fetchAll(
      'java_aide',
      0,
      needShopLink: true,
      logger: _Log((m) => logs.add(m)),
      confirmChanges: (_) async => true,
    );

    // 1. 应用：应自动选中第一个启用单码应用（id=1）
    expect(result.appId, 1);
    expect(result.appName, '测试单码应用');
    expect(result.appKey, 'TESTAPPKEY1234567890');

    // 2. 版本号：无版本号时用应用名创建新版本
    expect(api.versionEnsured, isTrue);
    expect(result.version, '测试单码应用');

    // 3. 变量：公告+店铺链接 应自动创建（未提供 confirmCreateVariable → 默认创建）
    expect(result.noticeId, greaterThan(0));
    expect(result.shopId, greaterThan(0));
    final names = api._vars.map((e) => e['name']).toList();
    expect(names, contains('公告'));
    expect(names, contains('店铺'));

    // 4. 安全配置：应保存过（配置不一致触发确认后改写）
    expect(api.configSaveCount, greaterThan(0));
    final sec = result.securityConfig!;
    expect(sec.encryptType, 7); // DH
    expect(sec.encodeType, 2); // Base64
    expect(sec.signType, 3); // SM3
    expect(sec.reqType, 2); // 全部加密
    expect(sec.resType, 1);
    expect(sec.safeCode, 1); // 随机数防劫持开
    expect(sec.signRule, 1); // 方式二

    // 5. DH 密钥应已生成
    expect(result.encryptKey, isNotEmpty);
    expect(sec.encryptKey['dh'], isNotNull);

    expect(logs, isNotEmpty);
    expect(logs.any((l) => l.contains('接口安全配置') || l.contains('变量')), isTrue);
  });

  test('取消修改配置：不改写后台', () async {
    final api = FakeDockingApi();
    final service = DockingService.test(api);

    await expectLater(
      service.fetchAll(
        'java',
        1,
        needShopLink: false,
        logger: _Log((_) {}),
        confirmChanges: (_) async => false, // 取消
      ),
      throwsA(predicate((e) => e.toString().contains('取消'))),
    );

    expect(api.configSaveCount, 0); // 从未保存
  });

  test('配置已符合要求：无需改写、直接产出', () async {
    final api = FakeDockingApi();
    // 预置一个与 java_aide（DH）完全一致的后台配置
    api.saveEncryptionConfig({
      'appId': 1,
      'encryptType': 7,
      'encodeType': 2,
      'reqType': 2,
      'resType': 1,
      'safeCode': 1,
      'signType': 3,
      'signRule': 1,
      'signTimeSub': 60000,
      'signAlgorithm': '{"all":[]}',
      'encryptKey': {
        'dh': {
          'publicKey': 'PRE_SET_DH_PUBLIC_0123456789abcdef',
          'privateKey': 'PRE_SET_PRIVATE',
          'mode': 'AES'
        }
      },
    });
    api.configSaveCount = 0; // 重置，仅记录本次流程

    final service = DockingService.test(api);
    final result = await service.fetchAll(
      'java_aide',
      1,
      needShopLink: true,
      logger: _Log((_) {}),
      confirmChanges: (_) async => true,
    );

    // 配置已一致 → 流程内不会再次保存 → 没有额外保存
    expect(api.configSaveCount, 0);
    // 直接复用预置 DH 公钥
    expect(result.encryptKey, 'PRE_SET_DH_PUBLIC_0123456789abcdef');
    expect(result.securityConfig!.encryptType, 7);
  });

  test('心跳检测+弹窗确认：默认30不动；后台≠30则弹窗，确认后保存后台为30', () async {
    final api = FakeDockingApi();
    // 先预置一份与 java_aide（DH）完全匹配的安全配置，避免安全配置补齐也触发确认弹窗，
    // 让 dialogCalls 只统计心跳相关的确认，保证断言干净。
    api.saveEncryptionConfig({
      'appId': 1,
      'encryptType': 7,
      'encodeType': 2,
      'reqType': 2,
      'resType': 1,
      'safeCode': 1,
      'signType': 3,
      'signRule': 1,
      'signTimeSub': 60000,
      'signAlgorithm': '{"all":[]}',
      'encryptKey': {
        'dh': {
          'publicKey': 'PRE_SET_DH_PUBLIC_0123456789abcdef',
          'privateKey': 'PRE_SET_PRIVATE',
          'mode': 'AES'
        }
      },
    });
    api.configSaveCount = 0;
    api.savedSecConfigs.clear();

    // 默认（后台未改）：默认 30 秒，不弹窗、不保存
    var service = DockingService.test(api);
    var dialogCalls = 0;
    var result = await service.fetchAll(
      'java_aide',
      1,
      needShopLink: true,
      logger: _Log((_) {}),
      confirmChanges: (_) async {
        dialogCalls++;
        return true;
      },
    );
    expect(result.heartTime, 30);
    expect(dialogCalls, 0, reason: '心跳已是默认30不弹窗');
    expect(api.savedSecConfigs, isEmpty, reason: '心跳默认30无需保存');

    // 后台安全配置心跳改成 12 秒（字符串数字返回）→ 弹窗确认 → 保存后台为30
    api.heartTimeSec = 12;
    service = DockingService.test(api);
    result = await service.fetchAll(
      'java_aide',
      1,
      needShopLink: true,
      logger: _Log((_) {}),
      confirmChanges: (_) async {
        dialogCalls++;
        return true;
      },
    );
    expect(dialogCalls, 1, reason: '心跳≠默认30应弹窗一次');
    expect(result.heartTime, 30, reason: '确认后按默认30用');
    expect(api.savedSecConfigs, isNotEmpty, reason: '确认后应保存心跳到后台');
    final saved = api.savedSecConfigs.isEmpty ? {} : api.savedSecConfigs.last;
    expect(saved['heartTime'], 30, reason: '后台应保存为30秒');
    expect(saved['heartCount'], 5, reason: '最大失败次数应按默认5保存');
    expect(saved['heartExtentTime'], 5, reason: '延时恢复应按默认5保存');
    expect(saved['appId'], 1);

    // 后台心跳失败次数也改成非默认 → 一并弹窗改写为默认5
    api.heartTimeSec = 30;
    api.heartCountSec = 9; // 失败次数改 9 → 应弹窗一并改回 5
    api.heartExtentTimeSec = 3; // 延时恢复改 3 → 应一并改回 5
    api.savedSecConfigs.clear();
    service = DockingService.test(api);
    var confirmCount = 0;
    result = await service.fetchAll(
      'java_aide',
      1,
      needShopLink: true,
      logger: _Log((_) {}),
      confirmChanges: (changes) async {
        confirmCount++;
        expect(changes.any((c) => c.contains('最大心跳失败次数')), isTrue,
            reason: '弹窗应包含失败次数改写项');
        expect(changes.any((c) => c.contains('心跳延时恢复')), isTrue,
            reason: '弹窗应包含延时恢复改写项');
        return true;
      },
    );
    expect(confirmCount, 1, reason: '失败次数/延时恢复非默认应弹窗一次');
    final saved2 = api.savedSecConfigs.isEmpty ? {} : api.savedSecConfigs.last;
    expect(saved2['heartTime'], 30, reason: '心跳间隔保持默认30');
    expect(saved2['heartCount'], 5, reason: '失败次数应改回默认5');
    expect(saved2['heartExtentTime'], 5, reason: '延时恢复应改回默认5');

    // 用户取消 → 保留后台原值12，不保存
    api.heartTimeSec = 12;
    api.savedSecConfigs.clear();
    service = DockingService.test(api);
    result = await service.fetchAll(
      'java_aide',
      1,
      needShopLink: true,
      logger: _Log((_) {}),
      confirmChanges: (_) async => false,
    );
    expect(result.heartTime, 12, reason: '取消则保留后台心跳值');
    expect(api.savedSecConfigs, isEmpty, reason: '取消不保存');
  });
}

class _Log implements DockingLogger {
  final void Function(String) onLog;
  _Log(this.onLog);
  @override
  void log(String message) => onLog(message);
}
