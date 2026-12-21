import '../../core/network/api.dart';

/// 一键对接所需的后端接口抽象。
/// 生产用 [DockingRemoteApi]（走真实 `Api`），测试用 mock 实现，
/// 从而无需真实账号 token 也能完整验证 [DockingService.fetchAll] 的编排逻辑。
abstract class DockingApi {
  Future<Map<String, dynamic>> getAppList(Map<String, dynamic> data);
  Future<Map<String, dynamic>> getVersionList(Map<String, dynamic> data);
  Future<Map<String, dynamic>> addVersion(Map<String, dynamic> data);
  Future<Map<String, dynamic>> getVariableList(Map<String, dynamic> data);
  Future<Map<String, dynamic>> addVariable(Map<String, dynamic> data);
  Future<Map<String, dynamic>> getEncryptionConfig(String appId);
  Future<Map<String, dynamic>> saveEncryptionConfig(Map<String, dynamic> data);
  Future<Map<String, dynamic>> getSecurityConfig(String appId, int appType);
  Future<Map<String, dynamic>> saveSecurityConfig(
      Map<String, dynamic> data, int appType);
  Future<Map<String, dynamic>> generateRsaKeys();
  Future<Map<String, dynamic>> genDhKey();
  Future<Map<String, dynamic>> genSm2Key();
}

/// 生产实现：透传 `Api` 静态方法（真实后端）。
class DockingRemoteApi implements DockingApi {
  const DockingRemoteApi();

  @override
  Future<Map<String, dynamic>> getAppList(Map<String, dynamic> data) =>
      Api.getAppList(data);

  @override
  Future<Map<String, dynamic>> getVersionList(Map<String, dynamic> data) =>
      Api.getVersionList(data);

  @override
  Future<Map<String, dynamic>> addVersion(Map<String, dynamic> data) =>
      Api.addVersion(data);

  @override
  Future<Map<String, dynamic>> getVariableList(Map<String, dynamic> data) =>
      Api.getVariableList(data);

  @override
  Future<Map<String, dynamic>> addVariable(Map<String, dynamic> data) =>
      Api.addVariable(data);

  @override
  Future<Map<String, dynamic>> getEncryptionConfig(String appId) =>
      Api.getEncryptionConfig(appId);

  @override
  Future<Map<String, dynamic>> saveEncryptionConfig(
          Map<String, dynamic> data) =>
      Api.saveEncryptionConfig(data);

  @override
  Future<Map<String, dynamic>> getSecurityConfig(String appId, int appType) =>
      Api.getSecurityConfig(appId, appType);

  @override
  Future<Map<String, dynamic>> saveSecurityConfig(
          Map<String, dynamic> data, int appType) =>
      appType == 1
          ? Api.saveVipSecurityConfig(data)
          : Api.saveSingleSecurityConfig(data);

  @override
  Future<Map<String, dynamic>> generateRsaKeys() => Api.generateRsaKeys();

  @override
  Future<Map<String, dynamic>> genDhKey() => Api.genDhKey();

  @override
  Future<Map<String, dynamic>> genSm2Key() => Api.genSm2Key();
}