import 'package:dio/dio.dart';
import 'dart:io';
import 'dart:ui' as ui;

import '../constants.dart';
import 'api_client.dart';

/// API 接口层（对应 uni-app 的 api/api.js）
class Api {
  static final ApiClient _client = ApiClient.instance;

  // ========== 用户相关 ==========

  /// 用户登录（原始项目为 GET 请求，data 作为查询参数）
  static Future<Map<String, dynamic>> login(Map<String, dynamic> data) =>
      _client.request(url: '/center/login', data: data, method: 'POST');

  static Future<Map<String, dynamic>> loginVerify(Map<String, dynamic> data) =>
      _client.request(url: '/center/login-verify', data: data, method: 'POST');

  // ========== 代理登录 / 注册（走 /api/agent 前缀，不经过 /developer） ==========

  /// 代理端基地址
  static String get _agentBase => _client.baseUrl.replaceAll('/developer', '');

  /// 代理登录（POST /agent/common/login，参数 username / password 等）
  static Future<Map<String, dynamic>> agentLogin(Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/login',
        data: data,
        method: 'POST',
      );

  /// 代理注册（POST /agent/common/register）
  /// 前端字段：nickname / username / email / emailCode / password /
  ///          confirmPassword / imgInput / imgAuth / friendCode 等
  static Future<Map<String, dynamic>> agentRegister(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/register',
        data: data,
        method: 'POST',
      );

  /// 代理发送邮箱验证码（GET /agent/common/email）
  /// 前端字段：imgInput 图形验证码 / imgAuth 图形验证码凭证 /
  ///          email 邮箱 / username 账户名 / mode=register
  static Future<Map<String, dynamic>> agentSendEmailCode(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/email',
        data: data,
        method: 'GET',
      );

  /// 代理用户信息（GET /agent/common/details）
  /// 返回 data 含：id / username / nickname / email / phone / money(余额) /
  ///              qqUid / wxUid / isDisable / isDelete。
  static Future<Map<String, dynamic>> agentGetUserInfo() => _client.request(
        url: '$_agentBase/agent/common/details',
        method: 'GET',
        quiet: true,
      );

  /// 代理仪表盘统计（GET /agent/common）
  /// 返回 data 含：money(余额) / apps(代理的应用数) / nickname(昵称)。
  static Future<Map<String, dynamic>> getAgentDashboard() => _client.request(
        url: '$_agentBase/agent/common',
        method: 'GET',
        quiet: true,
      );

  /// 获取验证码
  static Future<Map<String, dynamic>> getCaptcha() =>
      _client.request(url: '/common/captcha', common: true);

  static Future<Map<String, dynamic>> createWebLogin(
      String role, String provider) async {
    final res = await _client.request(
        url: '/common/app-login',
        common: true,
        method: 'POST',
        quiet: true,
        data: {'role': role, 'provider': provider});
    return Map<String, dynamic>.from(res['data'] as Map);
  }

  static Future<Map<String, dynamic>> webLoginAction(
      Map<String, dynamic> task, String role, String action) async {
    final res = await _client.request(
        url: '/common/app-login/$action',
        common: true,
        method: 'POST',
        quiet: true,
        data: {
          'taskId': task['taskId'],
          'claimSecret': task['claimSecret'],
          'role': role
        });
    return Map<String, dynamic>.from((res['data'] as Map?) ?? {});
  }

  // ========== QQ / 微信扫码一键登录 ==========

  /// 获取第三方登录（QQ/微信）的授权跳转地址（GET /common/login/{type}）
  /// [type]：1=QQ，2=微信；[isAgent]：代理端还是开发者端
  /// 返回授权 URL（QQ 为 graph.qq.com/oauth2.0/authorize?...，
  /// 微信为 jhdl.blyfw.cn/jump.php?...），用桌面 UA 打开会显示电脑端二维码。
  static Future<String> getOauthLoginUrl(int type,
      {bool isAgent = false}) async {
    final res = await _client.request(
      url: '/common/login/$type',
      queryParameters: {'type': isAgent ? 'agent' : 'dev'},
      common: true,
    );
    return res['data']?.toString() ?? '';
  }

  /// 第三方登录回调换 token（GET /common/qq-callback）
  /// [code]：授权回调带回的授权码；[type]：1=QQ，2=微信
  /// 成功返回 {tokenType, accessToken}；失败返回 null。
  static Future<Map<String, dynamic>?> qqCallback(
    String code,
    String type, {
    bool isAgent = false,
  }) async {
    final res = await _client.request(
      url: '/common/qq-callback',
      queryParameters: {
        'code': code,
        'type': type,
        'role': isAgent ? 'agent' : 'dev',
      },
      common: true,
    );
    if (res['code'] == 1 && res['data'] is Map) {
      return (res['data'] as Map).cast<String, dynamic>();
    }
    return null;
  }

  /// 获取用户信息（真实数据源 GET /center/details，返回用户完整详情）
  /// data 含：id / username / nickname / money(余额) / card(卡密额度) /
  ///         app(APP额度) / member(会员到期) / email / phone / createTime / isMember。
  /// quiet=true：登录/启动恢复时页面已在上拉，失败不打英文错误弹窗。
  static Future<Map<String, dynamic>> getUserInfo() =>
      _client.request(url: '/center/details', method: 'GET', quiet: true);

  /// 获取 QQ/微信绑定授权跳转地址 / 完成绑定
  /// [mode]：qq=绑定QQ，wx=绑定微信；[isAgent]：代理端还是开发者端
  /// 开发者端：GET /center/qq-bind（baseUrl 已含 /api/developer）
  /// 代理端：GET /agent/common/qq-bind（走 /api/agent 前缀）
  /// 返回 data 为授权页跳转地址（QQ 为 graph.qq.com/oauth2.0/authorize，
  /// 用桌面 UA 打开显示二维码，与扫码登录一致）。
  ///
  /// 绑定分两步（已抓包核实网页端流程）：
  ///   第一步：code 传空 → 返回授权页地址（jump.php?state=xxx），用户扫码授权；
  ///   第二步：授权完成后平台回调带回 code，再次调用本接口并传 code →
  ///           后端完成绑定（code 无效返回「请重试」）。若缺少第二步，
  ///           后端不会写入 qqUid/wxUid，刷新后仍显示「未绑定」。
  static Future<Map<String, dynamic>> getOauthBindUrl(
    String mode, {
    bool isAgent = false,
    String code = '',
  }) =>
      _client.request(
        url: isAgent ? '$_agentBase/agent/common/qq-bind' : '/center/qq-bind',
        method: 'GET',
        queryParameters: {'code': code, 'mode': mode},
      );

  /// 更换头像（POST /center/avatar，multipart 表单上传，字段 file）
  /// 返回 data 常为新的头像 URL，成功后可刷新用户信息。
  static Future<Map<String, dynamic>> updateAvatar(String filePath) async {
    final file = File(filePath);
    if (await file.length() > 20 * 1024 * 1024) {
      throw ApiException('所选图片超过 20MB，请选择较小的图片');
    }
    // Android 相册可能返回 WebP 等格式，统一为后端支持的 PNG。
    final ui.Codec codec;
    try {
      codec = await ui.instantiateImageCodec(await file.readAsBytes(),
          targetWidth: 400, allowUpscaling: false);
    } catch (_) {
      throw ApiException('无法读取图片，请选择 JPG、PNG 或 WebP 图片');
    }
    final frame = await codec.getNextFrame();
    codec.dispose();
    final bytes = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    if (bytes == null || bytes.lengthInBytes > 5 * 1024 * 1024) {
      throw ApiException('图片处理后仍超过 5MB，请选择较小的图片');
    }
    return _client.request(
      url: '/center/avatar',
      method: 'POST',
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
            filename: 'avatar.png'),
      }),
      isForm: true,
    );
  }

  /// 用户注册
  static Future<Map<String, dynamic>> register(Map<String, dynamic> data) =>
      _client.request(url: '/center/register', data: data, method: 'POST');

  /// 找回密码-发送验证码（GET /center/find-user）
  /// 入参：imgInput 图形验证码 / imgAuth 图形验证码凭证 /
  ///       mark 绑定的邮箱或手机号 / username 账户名
  static Future<Map<String, dynamic>> findUserSend({
    required String imgInput,
    required String imgAuth,
    required String mark,
    required String username,
  }) =>
      _client.request(
        url: '/center/find-user',
        method: 'GET',
        data: {
          'imgInput': imgInput,
          'imgAuth': imgAuth,
          'mark': mark,
          'username': username,
        },
      );

  /// 找回密码-确定重置（POST /center/find-user）
  /// 入参：username 账户名 / mark 绑定的邮箱或手机号 / code 邮箱验证码
  static Future<Map<String, dynamic>> findUserReset({
    required String username,
    required String mark,
    required String code,
  }) =>
      _client.request(
        url: '/center/find-user',
        method: 'POST',
        data: {
          'username': username,
          'mark': mark,
          'code': code,
        },
      );

  /// 发送邮箱验证码
  static Future<Map<String, dynamic>> sendEmailCode(String code, String mark,
          {String auth = ''}) =>
      _client.request(
        url: '/common/send',
        data: {'code': code, 'mark': mark, 'auth': auth},
        method: 'GET',
        common: true,
      );

  static Future<Map<String, dynamic>> getRegistrationConfig(bool isAgent) =>
      _client.request(
          url: '/common/login-mode',
          method: 'GET',
          common: true,
          data: {'role': isAgent ? 'agent' : 'dev'});

  static Future<Map<String, dynamic>> saveSingleCardConfig(
          Map<String, dynamic> data) =>
      _client.request(url: '/single/info/save', method: 'POST', data: data);

  static Future<Map<String, dynamic>> resetSingleCardConfig(String id) =>
      _client.request(url: '/single/info/$id/config', method: 'DELETE');

  /// 图形验证码（换绑手机/邮箱时用于发送验证码）
  static Future<Map<String, dynamic>> getCaptchaAuth() =>
      _client.request(url: '/common/captcha', method: 'GET', common: true);

  /// 修改昵称（真实接口，GET /center/re-nickname）
  static Future<Map<String, dynamic>> updateNickname(String nickname) =>
      _client.request(
        url: '/center/re-nickname',
        method: 'GET',
        data: {'newNickname': nickname},
      );

  /// 修改密码（真实接口，POST /center/re-pwd）
  /// 后端入参 originalPwd / newPwd / newPwd2，且 newPwd 与 newPwd2 必须一致
  static Future<Map<String, dynamic>> updatePassword({
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  }) =>
      _client.request(
        url: '/center/re-pwd',
        method: 'POST',
        data: {
          'originalPwd': oldPassword,
          'newPwd': newPassword,
          'newPwd2': confirmPassword,
        },
      );

  /// 绑定/换绑手机（真实接口，POST /center/update-user-info，mode=phone）
  /// 未绑定手机上由后端直接绑定；已绑定手机时需先通过 sendUpdateUserInfoCode 验证原号
  static Future<Map<String, dynamic>> bindPhone(
    String phone, {
    String inputCode = '',
  }) =>
      _client.request(
        url: '/center/update-user-info',
        method: 'POST',
        data: {'newMark': phone, 'inputCode': inputCode, 'mode': 'phone'},
      );

  /// 绑定/换绑邮箱（真实接口，POST /center/update-user-info，mode=email）
  /// 未绑定邮箱时直接绑定；已绑定邮箱时需先验证原邮箱
  static Future<Map<String, dynamic>> bindEmail(
    String email, {
    String inputCode = '',
  }) =>
      _client.request(
        url: '/center/update-user-info',
        method: 'POST',
        data: {'newMark': email, 'inputCode': inputCode, 'mode': 'email'},
      );

  /// 发送换绑原手机/邮箱验证码（GET /center/update-user-info）
  /// 需先通过图形验证码（auth + inputCode），mode=phone|email
  static Future<Map<String, dynamic>> sendUpdateUserInfoCode({
    required String captchaAuth,
    required String captchaInput,
    required String mode,
  }) =>
      _client.request(
        url: '/center/update-user-info',
        method: 'GET',
        data: {
          'auth': captchaAuth,
          'inputCode': captchaInput,
          'mode': mode,
        },
      );

  /// 查询邮箱绑定状态（GET /center/verify-email）
  static Future<Map<String, dynamic>> getEmailVerifyStatus() =>
      _client.request(url: '/center/verify-email', method: 'GET');

  /// 发送邮箱验证码（GET /center/verify-email/send-code，用于开启登录邮箱验证）
  static Future<Map<String, dynamic>> sendEmailVerifyCode() =>
      _client.request(url: '/center/verify-email/send-code', method: 'GET');

  /// 开启/绑定邮箱验证（PUT /center/verify-email）
  static Future<Map<String, dynamic>> enableEmailVerify(
    String verifyEmail,
    String emailCode,
  ) =>
      _client.request(
        url: '/center/verify-email',
        method: 'PUT',
        data: {'verifyEmail': verifyEmail, 'emailCode': emailCode},
      );

  /// 申请实名认证（POST /center/real-name）
  /// 注：后端真实路径/字段以联调为准，若不同仅需改此一处。
  static Future<Map<String, dynamic>> applyRealName({
    required String realName,
    required String idCard,
    required String auth,
    required String input,
  }) =>
      _client.request(
        url: '/center/bind-id',
        method: 'POST',
        data: {
          'realName': realName,
          'realId': idCard,
          'auth': auth,
          'input': input,
          'name': realName,
          'idCardNo': idCard,
        },
      );

  // ========== 应用相关 ==========

  /// 获取应用列表
  static Future<Map<String, dynamic>> getAppList(Map<String, dynamic> data) =>
      _client.request(url: '/app/all', data: data);

  /// 添加应用
  static Future<Map<String, dynamic>> addApp(Map<String, dynamic> data) =>
      _client.request(url: '/app/add', data: data, method: 'POST');

  /// 删除应用
  static Future<Map<String, dynamic>> deleteApp(String appId) =>
      _client.request(url: '/app/del?appId=$appId', method: 'DELETE');

  /// 重命名应用
  static Future<Map<String, dynamic>> renameApp(
          String appId, Map<String, dynamic> data) =>
      _client.request(url: '/app/rename/$appId', data: data);

  /// 修改应用状态（启用/禁用）
  static Future<Map<String, dynamic>> updateAppStatus(
          String mark, int status) =>
      _client
          .request(url: '/app/disable', data: {'mark': mark, 'status': status});

  /// 修改应用模式（免费/收费）
  static Future<Map<String, dynamic>> updateAppMode(
          String appId, int appType) =>
      _client.request(
        url: '/app/mode',
        method: 'PUT',
        data: {'appId': appId, 'appType': appType},
      );

  /// 重置 APP 密钥
  static Future<Map<String, dynamic>> resetAppKey(
          String appId, int keyType, int keyLength) =>
      _client.request(
        url: '/app/re-key',
        method: 'GET',
        data: {'appId': appId, 'keyType': keyType, 'keyLength': keyLength},
      );

  // ========== 安全 / 加密配置 ==========

  /// 获取安全配置
  static Future<Map<String, dynamic>> getSecurityConfig(
          String appId, int appType) =>
      _client
          .request(url: '/unbind', data: {'appId': appId, 'appType': appType});

  /// 保存单码应用安全配置
  static Future<Map<String, dynamic>> saveSingleSecurityConfig(
          Map<String, dynamic> data) =>
      _client.request(url: '/unbind/single', data: data, method: 'POST');

  /// 保存会员应用安全配置
  static Future<Map<String, dynamic>> saveVipSecurityConfig(
          Map<String, dynamic> data) =>
      _client.request(url: '/unbind/member', data: data, method: 'POST');

  /// 获取加密配置
  static Future<Map<String, dynamic>> getEncryptionConfig(String appId) =>
      _client.request(url: '/interface/config', data: {'appId': appId});

  /// 保存加密配置
  static Future<Map<String, dynamic>> saveEncryptionConfig(
          Map<String, dynamic> data) =>
      _client.request(url: '/interface/config', data: data, method: 'POST');

  /// 生成 RSA 密钥对
  static Future<Map<String, dynamic>> generateRsaKeys() =>
      _client.request(url: '/interface/rsa-key', method: 'GET');

  // ========== 版本管理 ==========

  /// 获取版本列表
  static Future<Map<String, dynamic>> getVersionList(
          Map<String, dynamic> data) =>
      _client.request(url: '/version', data: data);

  /// 新增版本
  static Future<Map<String, dynamic>> addVersion(Map<String, dynamic> data) =>
      _client.request(url: '/version', data: data, method: 'POST');

  /// 更新版本
  static Future<Map<String, dynamic>> updateVersion(
          Map<String, dynamic> data) =>
      _client.request(url: '/version/update', data: data, method: 'POST');

  /// 删除版本
  static Future<Map<String, dynamic>> deleteVersion(String id) =>
      _client.request(url: '/version/$id', method: 'DELETE');

  // ========== 变量管理 ==========

  /// 获取变量列表
  static Future<Map<String, dynamic>> getVariableList(
          Map<String, dynamic> data) =>
      _client.request(url: '/variable', method: 'GET', data: data);

  /// 新增变量
  static Future<Map<String, dynamic>> addVariable(Map<String, dynamic> data) =>
      _client.request(url: '/variable', method: 'POST', data: data);

  /// 修改变量（后端编辑必须用 PUT，POST 带 id 会报 -4030 添加变量失败）
  static Future<Map<String, dynamic>> updateVariable(
          Map<String, dynamic> data) =>
      _client.request(url: '/variable', method: 'PUT', data: data);

  /// 删除变量
  static Future<Map<String, dynamic>> deleteVariable(String id) =>
      _client.request(url: '/variable/$id', method: 'DELETE');

  // ========== 云函数 ==========

  /// 获取云函数列表
  static Future<Map<String, dynamic>> getFuncList(String appId) =>
      _client.request(url: '/func/$appId', method: 'GET');

  /// 保存云函数（后端创建 POST 用此接口；编辑须走 PUT，见 updateFunc）
  static Future<Map<String, dynamic>> saveFunc(Map<String, dynamic> data) =>
      _client.request(url: '/func', method: 'POST', data: data);

  /// 更新云函数（后端 PUT 返回「提交成功，请等待审核」）
  static Future<Map<String, dynamic>> updateFunc(Map<String, dynamic> data) =>
      _client.request(url: '/func', method: 'PUT', data: data);

  /// 删除云函数（后端专用 DELETE /func?ids=，直接传 /func/{id} 会 405）
  static Future<Map<String, dynamic>> deleteFunc(String id) =>
      _client.request(url: '/func?ids=$id', method: 'DELETE');

  // ========== 字段配置 ==========

  /// 获取字段配置
  static Future<Map<String, dynamic>> getAppExpandConfig(String appId) =>
      _client.request(url: '/app/app-expand/$appId', method: 'GET');

  /// 保存字段配置（body 为数组；带 id 更新，无 id 新增）
  static Future<Map<String, dynamic>> saveAppExpandConfig(
          String appId, List<Map<String, dynamic>> data) =>
      _client.request(
          url: '/app/app-expand/$appId', method: 'POST', data: data);

  /// 获取单张卡密的私有数据（GET /app/app-expand/dev/{appId}?markId={cardId}）
  /// 返回 data 为数组，元素为 {field, value} 或 {field, remark, value}。
  static Future<Map<String, dynamic>> getCardPrivateData(
          String appId, String cardId) =>
      _client.request(
        url: '/app/app-expand/dev/$appId',
        method: 'GET',
        data: {'markId': cardId},
      );

  /// 保存单个私有数据字段（POST /app/app-expand/dev/{appId}）
  static Future<Map<String, dynamic>> saveCardPrivateData(
          String appId,
          String markId,
          String fieldId,
          String values) =>
      _client.request(
        url: '/app/app-expand/dev/$appId',
        method: 'POST',
        data: {'markId': markId, 'fieldId': fieldId, 'values': values},
      );

  // ========== 应用主页（app-config-home） ==========

  /// 获取应用主页配置（对应后端 /api/developer/app/home-config/{appId} GET）
  static Future<Map<String, dynamic>> getAppHomeConfig(String appId) =>
      _client.request(url: '/app/home-config/$appId', method: 'GET');

  /// 保存应用主页配置（body 为配置对象，覆盖式保存）
  static Future<Map<String, dynamic>> saveAppHomeConfig(
          String appId, Map<String, dynamic> data) =>
      _client.request(
          url: '/app/home-config/$appId', method: 'POST', data: data);

  // ========== 广告 ==========

  /// 获取平台广告（首页进入时后台拉取，失败静默不弹英文提示）
  static Future<Map<String, dynamic>> getPlatformAdv() =>
      _client.request(url: '/center/adv', method: 'GET', quiet: true);

  /// 获取代理端广告/轮播图（代理首页顶部轮播）。
  /// 代理端后端目前未开放独立广告接口，此方法作为预留入口：
  /// 后端开放后返回 {code:1, data:[{id,url,title,clickUrl...}]}，
  /// 代理首页即可显示远程轮播图；未开放时返回 404，由调用方回退内置图。
  static Future<Map<String, dynamic>> getAgentAdv() => _client.request(
        url: '$_agentBase/agent/common/adv',
        method: 'GET',
        quiet: true,
      );

  // ========== 代理中心 ==========

  /// 应用列表（代理中心选择应用；appType:0单码 1会员 2全部）
  static Future<Map<String, dynamic>> getAgentApps(String appType) =>
      _client.request(url: '/app/$appType', method: 'GET');

  /// 代理列表（GET /agent/{appId}）
  /// 返回 data.key=对接密钥，data.data=代理数组
  static Future<Map<String, dynamic>> getAgentList(Map<String, dynamic> data) =>
      _client.request(
          url: '/agent/${data['appId']}', method: 'GET', data: data);

  /// 删除代理（DELETE /agent/{id}）
  static Future<Map<String, dynamic>> deleteAgent(String id) =>
      _client.request(url: '/agent/$id', method: 'DELETE');

  /// 代理充值（PUT /agent/recharge）
  static Future<Map<String, dynamic>> rechargeAgent(
    String agentId,
    String appId,
    num money,
  ) =>
      _client.request(
        url: '/agent/recharge',
        method: 'PUT',
        data: {'agentId': agentId, 'appId': appId, 'money': money},
      );

  /// 修改代理权限（PUT /agent/auth）
  static Future<Map<String, dynamic>> updateAgentAuth(
          Map<String, dynamic> data) =>
      _client.request(url: '/agent/auth', method: 'PUT', data: data);

  /// 代理分组列表（GET /agent/group）
  static Future<Map<String, dynamic>> getAgentGroupList(
          Map<String, dynamic> data) =>
      _client.request(url: '/agent/group', method: 'GET', data: data);

  /// 新增/编辑代理分组（POST /agent/group）
  static Future<Map<String, dynamic>> saveAgentGroup(
          Map<String, dynamic> data) =>
      _client.request(url: '/agent/group', method: 'POST', data: data);

  /// 删除代理分组（DELETE /agent/group?ids=）
  static Future<Map<String, dynamic>> deleteAgentGroup(String ids) =>
      _client.request(url: '/agent/group?ids=$ids', method: 'DELETE');

  /// 绑定代理到专属价格分组（GET /agent/group/bind）
  static Future<Map<String, dynamic>> bindAgentGroup({
    required String appId,
    required String agentId,
    required String groupId,
  }) =>
      _client.request(
        url: '/agent/group/bind',
        method: 'GET',
        data: {'appId': appId, 'agentId': agentId, 'groupId': groupId},
      );

  /// 查询代理当前绑定分组（GET /agent/group/{agentId}）
  static Future<Map<String, dynamic>> getAgentBoundGroup({
    required String appId,
    required String agentId,
  }) =>
      _client.request(
        url: '/agent/group/$agentId',
        method: 'GET',
        data: {'appId': appId},
      );

  /// 代理申请列表（GET /agent/apply）
  static Future<Map<String, dynamic>> getAgentApplyList(
          Map<String, dynamic> data) =>
      _client.request(url: '/agent/apply', method: 'GET', data: data);

  /// 审核代理申请（PUT /agent/apply）status:1通过 2拒绝
  static Future<Map<String, dynamic>> reviewAgentApply(
          Map<String, dynamic> data) =>
      _client.request(url: '/agent/apply', method: 'PUT', data: data);

  /// 会员代理默认购卡规则（GET /user/agent-rule/{level}）
  static Future<Map<String, dynamic>> getAgentRule(
    String level,
    String appId, {
    bool quiet = false,
  }) =>
      _client.request(
        url: '/user/agent-rule/$level',
        method: 'GET',
        data: {'appId': appId},
        quiet: quiet,
      );

  /// 保存会员代理默认购卡规则（POST /user/agent-rule）
  static Future<Map<String, dynamic>> saveAgentRule(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/agent-rule', method: 'POST', data: data);

  /// 单码代理默认制卡规则（GET /single/agent-rule/{level}）
  static Future<Map<String, dynamic>> getSingleAgentRule(
    String level,
    String appId, {
    bool quiet = false,
  }) =>
      _client.request(
        url: '/single/agent-rule/$level',
        method: 'GET',
        data: {'appId': appId},
        quiet: quiet,
      );

  /// 保存单码代理默认制卡规则（POST /single/agent-rule）
  static Future<Map<String, dynamic>> saveSingleAgentRule(
          Map<String, dynamic> data) =>
      _client.request(url: '/single/agent-rule', method: 'POST', data: data);

  // ========== 卡密相关 ==========

  /// 获取单码应用卡密列表
  static Future<Map<String, dynamic>> getCardList(Map<String, dynamic> data) =>
      _client.request(url: '/single', method: 'GET', data: data);

  /// 开发者数据大屏（GET /app/card-big-screen）
  static Future<Map<String, dynamic>> getCardBigScreen(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/app/card-big-screen', method: 'GET', data: data);

  /// 导出单码卡密（role=other 仅代理生成的卡，服务端按 create_role=1 精确筛选）
  static Future<Map<String, dynamic>> getSingleExport(
          Map<String, dynamic> data) =>
      _client.request(url: '/single/export', method: 'GET', data: data);

  /// 单码卡密详情（含 fromTime/endTime/lastLoginTime 完整字段）
  static Future<Map<String, dynamic>> getCardInfo(String cardId) =>
      _client.request(url: '/single/info/$cardId', method: 'GET');

  /// 获取会员应用卡密列表
  static Future<Map<String, dynamic>> getVipCardList(
          Map<String, dynamic> data) =>
      _client.request(url: '/recharge', method: 'GET', data: data);

  /// 获取会员应用注册码列表（GET /register）
  static Future<Map<String, dynamic>> getVipRegisterList(
          Map<String, dynamic> data) =>
      _client.request(url: '/register', method: 'GET', data: data);

  /// 生成会员注册码（POST /register）
  static Future<Map<String, dynamic>> generateVipRegisters(
          Map<String, dynamic> data) =>
      _client.request(url: '/register', method: 'POST', data: data);

  /// 批量删除会员注册码（DELETE /register）
  static Future<Map<String, dynamic>> deleteVipRegisters(
          String appId, List<dynamic> ids) =>
      _client.request(
        url: '/register?appId=$appId&ids=${ids.join(',')}',
        method: 'DELETE',
      );

  /// 批量切换会员注册码状态（PUT /register）
  static Future<Map<String, dynamic>> toggleVipRegistersStatus(
          Map<String, dynamic> data) =>
      _client.request(url: '/register', method: 'PUT', data: data);

  /// 下线卡密
  static Future<Map<String, dynamic>> logoutCard(String appId, String cardId) =>
      _client.request(url: '/center/logout/$appId/$cardId', method: 'DELETE');

  /// 批量删除单码卡密
  static Future<Map<String, dynamic>> deleteCards(
          String appId, List<dynamic> ids) =>
      _client.request(
        url: '/single?appId=$appId&ids=${ids.join(',')}',
        method: 'DELETE',
      );

  /// 批量删除会员卡密
  static Future<Map<String, dynamic>> deleteVipCards(
          String appId, List<dynamic> ids) =>
      _client.request(
        url: '/recharge?appId=$appId&ids=${ids.join(',')}',
        method: 'DELETE',
      );

  /// 批量解绑卡密
  static Future<Map<String, dynamic>> unbindCards(Map<String, dynamic> data) =>
      _client.request(url: '/single/unbind', data: data, method: 'POST');

  /// 批量切换单码卡密状态
  static Future<Map<String, dynamic>> toggleCardsStatus(
          Map<String, dynamic> data) =>
      _client.request(
        url: '/single/put',
        method: 'POST',
        data: {
          'appId': data['appId'],
          'ids': data['ids'],
          'status': data['status'],
        },
      );

  /// 批量切换会员卡密状态
  static Future<Map<String, dynamic>> toggleVipCardsStatus(
          Map<String, dynamic> data) =>
      _client.request(url: '/recharge', method: 'PUT', data: data);

  /// 批量加时减时
  static Future<Map<String, dynamic>> addCardTime(Map<String, dynamic> data) =>
      _client.request(
        url: '/single/add-card-time',
        method: 'POST',
        data: {
          'appId': data['appId'],
          'ids': data['ids'],
          'doTime': data['doTime'],
          'doType': data['doType'],
          'doCondition': data['doCondition'],
          'doDisable': data['doDisable'],
        },
      );

  /// 生成单码卡密
  static Future<Map<String, dynamic>> generateCards(
          Map<String, dynamic> data) =>
      _client.request(url: '/single', data: data, method: 'POST');

  /// 生成会员卡密
  static Future<Map<String, dynamic>> generateVipCards(
          Map<String, dynamic> data) =>
      _client.request(url: '/recharge', data: data, method: 'POST');

  /// 导入自定义卡密（POST /developer/single/import/custom）
  /// 对应网页端「密钥导入/手动导入」页，参数：
  /// appId 应用ID / cardType 卡密类型(0-8时长卡,9次数卡) /
  /// unit 面额(时长单位,次数卡时为可使用次数) / cards 卡密文本 /
  /// cardSplit 分隔符 / doTimeOpen 是否自定义使用时间 /
  /// cardFromTime,cardEndTime 自定义起止时间。
  static Future<Map<String, dynamic>> importCards(Map<String, dynamic> data) =>
      _client.request(
        url: '/single/import/custom',
        quiet: true,
        data: data,
        method: 'POST',
      );

  // ========== 活动 ==========

  /// 获取活动列表
  static Future<Map<String, dynamic>> getActivities(
          Map<String, dynamic> data) =>
      _client.request(url: '/activity', method: 'GET', data: data);

  /// 参与活动
  static Future<Map<String, dynamic>> participateInActivity(String id) =>
      _client.request(url: '/activity/$id', method: 'GET');

  // ========== 签到 ==========

  /// 每日签到
  static Future<Map<String, dynamic>> dailySign() =>
      _client.request(url: '/sign', method: 'GET');

  /// 获取签到记录（进入「我的」/首页时后台拉取状态，失败静默不弹英文提示）
  static Future<Map<String, dynamic>> getSignRecords() =>
      _client.request(url: '/sign/sign-data', method: 'GET', quiet: true);

  /// 查询今日是否已签到（不触发签到、不弹错误）。
  /// 注意：不能用 GET /sign 来查状态——GET /sign 本身就是签到接口，
  /// 调用它等于自动签到。必须用纯查询接口 GET /sign/sign-data
  /// （返回当月已签「日号」数组），据此判断今天是否已签到。
  static Future<bool> isSignedToday() async {
    try {
      final res = await _client.request(
        url: '/sign/sign-data',
        method: 'GET',
        quiet: true,
      );
      final data = res['data'];
      if (data is List) {
        final today = DateTime.now();
        final todayStr = today.day.toString();
        final todayPadded = today.day.toString().padLeft(2, '0');
        for (final item in data) {
          final s = item?.toString() ?? '';
          // 兼容 "19" / "09" / "2026-08-19" 等格式
          if (s == todayStr || s == todayPadded || s.endsWith(todayPadded)) {
            return true;
          }
        }
        return false;
      }
      return false;
    } on ApiException catch (e) {
      // 会话失效：交给外层跳登录；其余失败（网络等）视为未知
      if (e.code == -3999) rethrow;
      return false;
    }
  }

  // ========== 会员应用-用户管理 ==========

  /// 会员用户列表（GET /user?appId=…）
  static Future<Map<String, dynamic>> getVipUserList(
          Map<String, dynamic> data) =>
      _client.request(url: '/user', method: 'GET', data: data);

  /// 会员用户加时/减时（POST /user/add-time）
  static Future<Map<String, dynamic>> vipUserAddTime(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/add-time', method: 'POST', data: data);

  /// 会员用户下线（POST /user/logout）
  static Future<Map<String, dynamic>> vipUserLogout(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/user/logout/${data['appId']}/${data['userId']}',
          method: 'DELETE');

  /// 全部会员下线（GET /user/logout?appId=…）
  static Future<Map<String, dynamic>> vipUserLogoutAll(int appId) =>
      _client.request(url: '/user/logout', method: 'GET', data: {
        'appId': appId,
      });

  /// 会员用户解绑（POST /user/unbind）
  static Future<Map<String, dynamic>> vipUserUnbind(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/unbind', method: 'PUT', data: data);

  /// 新增会员用户（POST /user）
  static Future<Map<String, dynamic>> addVipUser(Map<String, dynamic> data) =>
      _client.request(url: '/user', method: 'POST', data: data);

  /// 会员用户详情（GET /user/{userId}）
  static Future<Map<String, dynamic>> getVipUserDetail(int userId) =>
      _client.request(url: '/user/$userId', method: 'GET');

  /// 编辑会员用户（PUT /user/update）
  static Future<Map<String, dynamic>> updateVipUser(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/update', method: 'PUT', data: data);

  /// 批量启用/禁用会员（PUT /user）
  static Future<Map<String, dynamic>> vipUserDisable(
          Map<String, dynamic> data) =>
      _client.request(url: '/user', method: 'PUT', data: data);

  /// 批量删除会员（DELETE /user?appId=&ids=）
  static Future<Map<String, dynamic>> deleteVipUsers(
          int appId, List<int> ids) =>
      _client.request(
        url: '/user?appId=$appId&ids=${ids.join(',')}',
        method: 'DELETE',
      );

  /// 会员私有数据配置（GET /user/info/{userId}）
  static Future<Map<String, dynamic>> getVipUserPrivate(int userId) =>
      _client.request(url: '/user/info/$userId', method: 'GET');

  /// 会员详情 + 用户配置（GET /user/info/{userId}）
  static Future<Map<String, dynamic>> getVipUserInfo(int userId) =>
      _client.request(url: '/user/info/$userId', method: 'GET');

  /// 修改会员机器码（PUT /user/update-mac）
  static Future<Map<String, dynamic>> updateVipUserMac(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/update-mac', method: 'PUT', data: data);

  /// 修改会员绑定 IP（PUT /user/update-ip）
  static Future<Map<String, dynamic>> updateVipUserIp(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/update-ip', method: 'PUT', data: data);

  /// 修改会员到期时间（PUT /user/update-end-time）
  static Future<Map<String, dynamic>> updateVipUserEndTime(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/update-end-time', method: 'PUT', data: data);

  /// 保存会员私有数据配置（POST /user/info/save）
  static Future<Map<String, dynamic>> saveVipUserPrivate(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/info/save', method: 'POST', data: data);

  /// 删除会员私有数据配置（DELETE /user/info/{userId}/config）
  static Future<Map<String, dynamic>> deleteVipUserPrivate(int userId) =>
      _client.request(url: '/user/info/$userId/config', method: 'DELETE');

  /// 校验会员用户名是否可用（GET /user/check/...）

  // ========== 会员应用-等级 / 成长值 ==========

  /// 会员等级列表（GET /user/level）
  static Future<Map<String, dynamic>> getVipUserLevel(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/level/${data['appId']}', method: 'GET');

  /// 新增/编辑会员等级（POST /user/level）
  static Future<Map<String, dynamic>> saveVipUserLevel(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/level', method: 'POST', data: data);

  /// 删除会员等级（GET /user/level/{id}）
  static Future<Map<String, dynamic>> deleteVipUserLevel(
          String id, String appId) =>
      _client.request(
          url: '/user/level/$id', method: 'DELETE', data: {'appId': appId});

  /// 成长值配置（GET /user/level/growth）
  static Future<Map<String, dynamic>> getGrowthConfig(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/level/growth', method: 'GET', data: data);

  /// 保存成长值配置（POST /user/level/growth）
  static Future<Map<String, dynamic>> saveGrowthConfig(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/level/growth', method: 'POST', data: data);

  // ========== 会员应用-签到日志 ==========

  /// 会员签到记录（GET /user/signs）
  static Future<Map<String, dynamic>> getVipUserSigns(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/signs', method: 'GET', data: data);

  /// 按勾选删除会员签到记录（DELETE /user/signs，body: {appId, ids}）
  /// 注意：只有后端提供该路由时才会真正删除勾选记录，避免误清空全部。
  static Future<Map<String, dynamic>> deleteVipUserSigns(
      String appId, {List<int>? ids}) {
    return _client.request(
      url: '/user/signs',
      method: 'DELETE',
      data: {
        'appId': int.tryParse(appId) ?? appId,
        if (ids != null) 'ids': ids,
      },
    );
  }

  /// 会员签到详情（GET /user/signs/{id}）

  // ========== 会员应用-用户作业 ==========

  /// 作业类型列表（GET /user/work/type/list）
  static Future<Map<String, dynamic>> getWorkTypeList(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/work/type/list', method: 'GET', data: data);

  /// 新增作业类型（POST /user/work/type/add）
  static Future<Map<String, dynamic>> addWorkType(Map<String, dynamic> data) =>
      _client.request(url: '/user/work/type/add', method: 'POST', data: data);

  /// 作业类型详情/列表（GET /user/work/type/{id}）

  /// 作业主题列表（GET /user/work/topic/list）
  static Future<Map<String, dynamic>> getWorkTopicList(
          Map<String, dynamic> data) =>
      _client.request(url: '/user/work/topic/list', method: 'GET', data: data);

  // ========== 单码应用-详情管理 ==========

  /// 单码卡密详情（GET /single/info/{id}）
  static Future<Map<String, dynamic>> getSingleCardInfo(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/single/info/${data['id']}', method: 'GET', data: data);

  /// 保存单码卡密详情（POST /single/info/save）
  static Future<Map<String, dynamic>> saveSingleCardInfo(
          Map<String, dynamic> data) =>
      _client.request(url: '/single/info/save', method: 'POST', data: data);

  /// 修改卡密备注（PUT /single/update_cards_mark，参数用 cardIds 列表）
  static Future<Map<String, dynamic>> updateCardsMark(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/single/update_cards_mark', method: 'PUT', data: data);

  /// 修改到期时间（PUT /single/update-end-time，参数用 cardId）
  static Future<Map<String, dynamic>> updateCardEndTime(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/single/update-end-time', method: 'PUT', data: data);

  /// 修改MAC（PUT /single/update-mac，参数用 cardId）
  static Future<Map<String, dynamic>> updateCardMac(
          Map<String, dynamic> data) =>
      _client.request(url: '/single/update-mac', method: 'PUT', data: data);

  /// 修改IP（PUT /single/update-ip，参数用 cardId）
  static Future<Map<String, dynamic>> updateCardIp(Map<String, dynamic> data) =>
      _client.request(url: '/single/update-ip', method: 'PUT', data: data);

  /// 单码解绑（POST /single/unbind）
  static Future<Map<String, dynamic>> singleUnbind(Map<String, dynamic> data) =>
      _client.request(url: '/single/unbind', method: 'POST', data: data);

  // ========== 商城 ==========

  /// 商城商品列表（GET /shop/goods）
  static Future<Map<String, dynamic>> getShopGoods(Map<String, dynamic> data) =>
      _client.request(url: '/shop/goods/${data['appId']}', method: 'GET');

  /// 新增/编辑商品（POST /shop/goods）
  static Future<Map<String, dynamic>> saveShopGoods(
          Map<String, dynamic> data) =>
      _client.request(url: '/shop/goods', method: 'POST', data: data);

  /// 删除商品（POST /shop/goods/{id}）

  /// 商城商品价格（GET /shop/goods-price）
  static Future<Map<String, dynamic>> getShopGoodsPrice(
          Map<String, dynamic> data) =>
      _client.request(url: '/shop/goods-price/${data['appId']}', method: 'GET');

  /// 商品价格详情（GET /shop/goods-price/{id}）
  static Future<Map<String, dynamic>> getShopGoodsPriceDetail(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/shop/goods-price/${data['id']}', method: 'GET', data: data);

  /// 保存商品价格（POST /shop/goods-price/{id}）
  static Future<Map<String, dynamic>> saveShopGoodsPrice(
          Map<String, dynamic> data) =>
      _client.request(url: '/shop/goods-price', method: 'POST', data: data);

  /// 商城订单列表（GET /shop/order-list）
  static Future<Map<String, dynamic>> getShopOrders(
          Map<String, dynamic> data) =>
      _client.request(url: '/shop/order-list', method: 'GET', data: data);

  /// 商城订单详情（GET /shop/order/{id}）
  static Future<Map<String, dynamic>> getShopOrderDetail(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/shop/order/${data['id']}', method: 'GET', data: data);

  /// 提现列表（GET /shop/withdrawal）
  static Future<Map<String, dynamic>> getWithdrawalList(
          Map<String, dynamic> data) =>
      _client.request(url: '/shop/withdrawal', method: 'GET', data: data);

  /// 申请提现（POST /shop/apply-withdrawal）
  static Future<Map<String, dynamic>> applyWithdrawal(
          Map<String, dynamic> data) =>
      _client.request(url: '/shop/apply-withdrawal', method: 'GET', data: data);

  // ========== API 接口管理 ==========

  /// API接口列表（GET /interface）
  static Future<Map<String, dynamic>> getApiInterface(
          Map<String, dynamic> data) =>
      _client.request(url: '/interface', method: 'GET', data: data);

  /// 新增/编辑API接口（POST /interface）

  /// API调用记录（GET /api-invoke-record）
  static Future<Map<String, dynamic>> getApiInvokeRecords(
          Map<String, dynamic> data) =>
      _client.request(url: '/api-invoke-record', method: 'GET', data: data);

  /// API调用记录筛选项（GET /api-invoke-record/options）
  /// 返回 data.apps[{id,name}] 与 data.apis[{bizKey,label}]
  static Future<Map<String, dynamic>> getApiInvokeRecordOptions() =>
      _client.request(url: '/api-invoke-record/options', method: 'GET');

  /// 接口返回码列表（GET /interface/response-code）
  static Future<Map<String, dynamic>> getResponseCode(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/interface/response-code', method: 'GET', data: data);

  /// 业务逻辑成功码详情（GET /interface/response-ok/{appId}，已抓包核实）
  /// 返回 data 为当前业务成功码（int）。
  static Future<Map<String, dynamic>> getResponseOk(String appId) =>
      _client.request(url: '/interface/response-ok/$appId', method: 'GET');

  /// 更新业务逻辑成功码（GET /interface/response-ok?appId=&code=，已抓包核实）
  /// 入参：appId、code（int）。返回 {code:1,msg:"更新成功"}。
  static Future<Map<String, dynamic>> saveResponseOk({
    required String appId,
    required int code,
  }) =>
      _client.request(
          url: '/interface/response-ok?appId=$appId&code=$code', method: 'GET');

  /// 生成DH密钥对（GET /interface/gen_dh_key）
  static Future<Map<String, dynamic>> genDhKey() =>
      _client.request(url: '/interface/gen_dh_key', method: 'GET');

  /// 生成SM2密钥对（GET /interface/sm2-key）
  static Future<Map<String, dynamic>> genSm2Key() =>
      _client.request(url: '/interface/sm2-key', method: 'GET');

  // ========== 应用分组 ==========

  /// 应用分组列表（GET /app/group）
  static Future<Map<String, dynamic>> getAppGroupList(
          Map<String, dynamic> data) =>
      _client.request(url: '/app/group', method: 'GET', data: data);

  /// 新增/编辑应用分组（POST /app/group）
  static Future<Map<String, dynamic>> saveAppGroup(Map<String, dynamic> data) =>
      _client.request(url: '/app/group', method: 'POST', data: data);

  /// 删除应用分组（GET /app/group/{id}）
  static Future<Map<String, dynamic>> deleteAppGroup(String id) =>
      _client.request(url: '/app/group/$id', method: 'GET');

  // ========== 推广 ==========

  /// 推广中心（GET /center/generalization）
  static Future<Map<String, dynamic>> getGeneralization() =>
      _client.request(url: '/center/generalization', method: 'GET');

  // ========== 自助中心 / VIP ==========

  /// VIP权益/额度（GET /vip?type=1）
  /// 注意：裸 GET /vip 返回「请重试」，必须带 type 参数才能取到真实数据。
  /// 返回 data 含 app / card / vip / free / reduction / registerValid 等会员额度权益。
  static Future<Map<String, dynamic>> getVipRights() =>
      _client.request(url: '/vip?type=1', method: 'GET', quiet: true);

  /// VIP套餐（GET /vip?type=0）
  /// 返回 data 含 month / quarter / halfYear / year / always，每个含 app/price/card。
  static Future<Map<String, dynamic>> getVipPackages() =>
      _client.request(url: '/vip?type=0', method: 'GET', quiet: true);

  /// 购买会员（POST /vip/buy_member，已抓包核实）
  /// 入参：{ goodsName: "会员", count: 天数 }
  ///   天数映射：month=30 / quarter=90 / halfYear=180 / year=360 / always=999
  /// 返回：{ code:1, msg:"购买成功" } 即同步到账，无需易支付扫码、无 payId。
  static Future<Map<String, dynamic>> buyVipMember(Map<String, dynamic> data) =>
      _client.request(url: '/vip/buy_member', method: 'POST', data: data);

  /// VIP订单列表（GET /vip/order）
  /// 返回 data.data 为数组，含 orderNum / money / status / createTime
  static Future<Map<String, dynamic>> getVipOrders(Map<String, dynamic> data) =>
      _client.request(
          url: '/vip/order', method: 'GET', data: data, quiet: true);

  /// 会员权益/额度（GET /vip?type=1）
  static Future<Map<String, dynamic>> getVipType1() =>
      _client.request(url: '/vip?type=1', method: 'GET', quiet: true);

  // ========== 应用大厅 ==========

  /// 应用仓库列表（GET /repository/list）data.list + data.count
  static Future<Map<String, dynamic>> getRepositoryList(
          Map<String, dynamic> data) =>
      _client.request(url: '/repository/list', method: 'GET', data: data);

  /// 创建仓库（POST /repository/create）data 含 name/logo/remark/sort/status 等
  static Future<Map<String, dynamic>> createRepository(
          Map<String, dynamic> data) =>
      _client.request(url: '/repository/create', method: 'POST', data: data);

  /// 更新仓库（PUT /repository/update）data 必须带 id 及可改字段
  static Future<Map<String, dynamic>> updateRepository(
          Map<String, dynamic> data) =>
      _client.request(url: '/repository/update', method: 'PUT', data: data);

  /// 删除仓库（DELETE /repository/{id}）
  static Future<Map<String, dynamic>> deleteRepository(dynamic id) =>
      _client.request(url: '/repository/$id', method: 'DELETE');

  /// 仓库审核记录列表（GET /repository/audit-logs，已在 web 端抓包确认）
  /// 入参：current / pagesSize / repositoryId / appId / status
  /// status 枚举：0 等待审核 / 1 未通过 / 2 已通过（对应 web 下拉：全部状态/等待审核/未通过/已通过）
  static Future<Map<String, dynamic>> getRepositoryAuditLogs(
          Map<String, dynamic> data) =>
      _client.request(
        url: '/repository/audit-logs',
        method: 'GET',
        data: data,
        quiet: true,
      );

  /// 仓库审核-通过（PUT /repository/audit/{id}/approve），已与 web 端「审核列表」同语义实现
  static Future<Map<String, dynamic>> approveRepositoryAudit(dynamic id) =>
      _client.request(
          url: '/repository/audit-logs/$id/approve', method: 'POST');

  /// 仓库审核-拒绝（PUT /repository/audit/{id}/reject），已与 web 端「审核列表」同语义实现
  static Future<Map<String, dynamic>> rejectRepositoryAudit(dynamic id) =>
      _client.request(url: '/repository/audit-logs/$id/reject', method: 'POST');

  /// 仓库 Logo 上传（POST /config/upload，multipart 表单，字段 file）
  /// 对应 web 端 AncFileUpload 组件：选择图片后上传，返回 data.downloadUrl 存入 logo 字段。
  /// 支持 jpg、png、gif，建议尺寸 200x200。
  static Future<Map<String, dynamic>> uploadRepositoryLogo(String filePath) =>
      _client.request(
        url: '/config/upload',
        method: 'POST',
        data: FormData.fromMap({
          'file': MultipartFile.fromFileSync(filePath),
        }),
        isForm: true,
      );

  /// 仓库详情（GET /repository/{id}），对应 web 端 /dev/hall/repository_details?id=
  static Future<Map<String, dynamic>> getRepositoryDetail(dynamic id) =>
      _client.request(url: '/repository/$id', method: 'GET');

  /// 仓库应用列表（GET /repository/{id}/goods），已抓包确认
  /// 入参 current / pagesSize，返回顶层 {code,msg,count,list}，list 为商品数组
  static Future<Map<String, dynamic>> getRepositoryGoods(
          dynamic id, Map<String, dynamic> data) =>
      _client.request(url: '/repository/$id/goods', method: 'GET', data: data);

  /// 添加仓库应用（POST /repository/goods/add），web 端已抓包确认
  /// 入参：repositoryId / appId / agentBuyMoney(代理价格) / remark(商品描述) /
  ///       status(显示状态 1隐藏 2显示) / autoReview(自动审核 1手动 2自动) /
  ///       parentId(上级代理) / sort(排序)
  static Future<Map<String, dynamic>> addRepositoryGoods(
          Map<String, dynamic> data) =>
      _client.request(url: '/repository/goods/add', method: 'POST', data: data);

  /// 更新仓库应用（PUT /repository/goods/update），web 端已抓包确认
  static Future<Map<String, dynamic>> updateRepositoryGoods(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/repository/goods/update', method: 'PUT', data: data);

  /// 删除仓库应用（DELETE /repository/goods/{id}），web 端已抓包确认
  static Future<Map<String, dynamic>> deleteRepositoryGoods(dynamic id) =>
      _client.request(url: '/repository/goods/$id', method: 'DELETE');

  /// 已代理本应用的代理列表（GET /repository/goods/proxied-agents），
  /// 用于「添加应用」时选择上级代理。入参 appId，返回 data 为代理数组。
  static Future<Map<String, dynamic>> getProxiedAgents(String appId) =>
      _client.request(
        url: '/repository/goods/proxied-agents',
        method: 'GET',
        data: {'appId': appId},
      );

  // ========== 卡密激活可视化（首页图表，真实后端统计） ==========

  /// 激活统计（GET /app/activation-stats）
  /// 入参 appId=0 表示全部应用；cardType 固定 9；range=today|week|month|total
  /// 返回 data 为对象，键为卡密类型编号 0..8，值为对应激活数量
  static Future<Map<String, dynamic>> getActivationStats({
    int appId = 0,
    String range = 'today',
  }) =>
      _client.request(
        url: '/app/activation-stats',
        method: 'GET',
        data: {'appId': appId, 'cardType': 9, 'range': range},
      );

  /// 接口扩展-可映射的接口列表（GET /interface/api_extend/can_use）
  static Future<Map<String, dynamic>> getApiExtendCanUse(String appId) =>
      _client.request(
        url: '/interface/api_extend/can_use',
        method: 'GET',
        data: {'appId': appId},
      );

  /// 接口扩展-接口配置列表（GET /interface/api_extend/list/{appId}）
  static Future<Map<String, dynamic>> getApiExtendList(String appId) =>
      _client.request(
        url: '/interface/api_extend/list/$appId',
        method: 'GET',
      );

  /// 接口扩展-参数映射 schema（GET /interface/api_extend/param-schema/{apiId}）
  static Future<Map<String, dynamic>> getApiExtendParamSchema(String apiId) =>
      _client.request(
        url: '/interface/api_extend/param-schema/$apiId',
        method: 'GET',
      );

  /// 接口扩展-新增/编辑（POST /interface/api_extend/iou）
  static Future<Map<String, dynamic>> saveApiExtend(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/interface/api_extend/iou', method: 'POST', data: data);

  /// 接口扩展-删除（DELETE /interface/api_extend）
  static Future<Map<String, dynamic>> deleteApiExtend(
          Map<String, dynamic> data) =>
      _client.request(
        url: '/interface/api_extend',
        method: 'DELETE',
        data: data,
      );

  // ========== 自定义响应码 ==========

  /// 自定义响应码列表（GET /interface/response-code）
  /// 返回 data.data 为数组，元素含 originalCode / customCode / originalMsg / customMsg
  static Future<Map<String, dynamic>> getCustomResponseCode(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/interface/response-code', method: 'GET', data: data);

  /// 保存自定义响应码（POST /interface/response-code）
  /// 入参 appId / originalCode / customCode(负数) / customMsg
  static Future<Map<String, dynamic>> saveCustomResponseCode(
          Map<String, dynamic> data) =>
      _client.request(
          url: '/interface/response-code', method: 'POST', data: data);

  // ========== 在线充值 / 盈利 ==========

  /// 支付方式列表（GET /vip?type=2）
  /// 返回 data 为数组，元素 { id, name, payType: wxpay|alipay|qqpay }
  static Future<Map<String, dynamic>> getPayMethods() =>
      _client.request(url: '/vip?type=2', method: 'GET', quiet: true);

  /// 充值赠送活动规则（GET /vip/recharge-gift-rules）
  /// 返回 data 为数组，含 rechargeAmount / giftAmount
  static Future<Map<String, dynamic>> getRechargeGiftRules() => _client.request(
      url: '/vip/recharge-gift-rules', method: 'GET', quiet: true);

  /// 余额在线充值（POST /vip/recharge-money）
  /// 入参 payId：支付方式 id（来自 /vip?type=2）；money：充值金额（元）。
  /// 返回 data 为易支付跳转链接（pay.blyfw.cn/submit.php?...），打开后即进入扫码支付页。
  /// [desktop] 为 true 时携带桌面 UA 下单（支付宝用）：让后端/易支付从一开始按电脑端
  /// 出单，而非手机 UA 下单后在网络里来回跳转才勉强显示电脑端。
  static Future<Map<String, dynamic>> rechargeMoney({
    required num payId,
    required num money,
    bool desktop = false,
  }) =>
      _client.request(
        url: '/vip/recharge-money',
        method: 'POST',
        data: {'payId': payId, 'money': money},
        quiet: true,
        headers: desktop ? {'User-Agent': AppConstants.desktopUA} : null,
      );

  /// 「应用额度/卡密额度」充值（POST /vip/buy，已抓包核实）
  /// 入参 goodsName：应用额度 或 卡密额度；count：数量。
  /// 返回 {code:1, msg:"xxx成功"}，走站内余额直接到账（无在线扫码）。
  static Future<Map<String, dynamic>> buyQuota({
    required String goodsName,
    required num count,
  }) =>
      _client.request(
        url: '/vip/buy',
        method: 'POST',
        data: {'goodsName': goodsName, 'count': count},
        quiet: true,
      );

  /// 充值/余额订单列表（GET /center/self_order）

  /// 订单列表兜底（GET /center/order）

  // ========== 应用主体变更（转移） ==========

  /// 转移历史列表（GET /transfer）
  static Future<Map<String, dynamic>> getTransferList(
          Map<String, dynamic> data) =>
      _client.request(url: '/transfer', method: 'GET', data: data);

  /// 发起转移（POST /transfer/req，转移方设置转移密码）
  static Future<Map<String, dynamic>> transferReq(Map<String, dynamic> data) =>
      _client.request(url: '/transfer/req', method: 'POST', data: data);

  /// 接收转移（POST /transfer/res，接收方填写转移密码）
  static Future<Map<String, dynamic>> transferRes(Map<String, dynamic> data) =>
      _client.request(url: '/transfer/res', method: 'POST', data: data);

  // ========== 对接模板（系统工具-对接模板，GET /developer/center/file） ==========

  /// 对接模板列表（GET /developer/center/file）
  /// 返回 data：{ total, data: [{ id, fileName, fileSize, fileMd5, fileType, fileTips }] }
  /// 下载单个模板：GET /developer/center/{id}（返回文件流，需带 DEV-Authorization 头）
  static Future<Map<String, dynamic>> getDockingTemplates({
    int current = 1,
    int pagesSize = 20,
    String fileName = '',
  }) =>
      _client.request(
        url: '/center/file',
        method: 'GET',
        queryParameters: {
          'current': current,
          'pagesSize': pagesSize,
          'fileName': fileName,
        },
        quiet: true,
      );

  /// 对接模板下载地址（GET /developer/center/{id}）
  /// 返回完整 URL，供 Dio 直接下载（需带 DEV-Authorization 头）
  static String dockingTemplateDownloadUrl(int id) => '/center/$id';

  // ==================================================================
  // 代理端门户（/api/agent 前缀，与开发者端完全独立的一套接口）
  // 对应《代理端功能接口文档.md》第四章全部接口，已用授权账号 10354827131 实测
  // ==================================================================

  /// 代理端应用列表（GET /agent/app/{appType}）
  /// appType：0=单码应用，1=会员应用，2=全部
  /// 返回 data 为数组，元素含 appId / appName / appType / agentKey / money /
  ///            hasDoTime / hasUnbind / hasDisable / hasChildren / isDisable / agentRole
  static Future<Map<String, dynamic>> agentApps(String appType) =>
      _client.request(
        url: '$_agentBase/agent/app/$appType',
        method: 'GET',
        quiet: true,
      );

  /// 代理端激活统计（GET /agent/app/activation-stats）
  /// 入参 appId（0=全部）/ cardType=9 / range=today|week|month|total
  /// 返回 data 为对象，键为卡密类型编号 0..8，值为激活数量
  static Future<Map<String, dynamic>> agentActivationStats({
    int appId = 0,
    String range = 'today',
  }) =>
      _client.request(
        url: '$_agentBase/agent/app/activation-stats',
        method: 'GET',
        data: {'appId': appId, 'cardType': 9, 'range': range},
        quiet: true,
      );

  // ---------- 单码应用 ----------

  /// 单码卡密列表（GET /agent/single/single）
  /// 入参 current / pagesSize / appId / card(模糊搜索) / cardType=9 / cardDisable=3
  /// 返回 data.data 为卡密数组，data.total 为总数
  static Future<Map<String, dynamic>> agentSingleList(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/single/single',
        method: 'GET',
        data: data,
        quiet: true,
      );

  /// 单码添加卡密（POST /agent/single/create）
  static Future<Map<String, dynamic>> agentSingleCreate(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/single/create',
        method: 'POST',
        data: data,
      );

  /// 单码导入自定义卡密（POST /agent/single/import/custom）
  /// 入参 appId / cardType / unit / cards / doTimeOpen / cardSplit /
  ///      cardEndTime / cardFromTime
  static Future<Map<String, dynamic>> agentSingleImport(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/single/import/custom',
        quiet: true,
        method: 'POST',
        data: data,
      );

  /// 单码批量启用/禁用（PUT /agent/single/disable）
  /// 入参 marks(卡密id逗号分隔) / appId / status(0启用|1禁用)
  static Future<Map<String, dynamic>> agentSingleDisable(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/single/disable',
        method: 'PUT',
        data: data,
      );

  /// 单码批量解绑（PUT /agent/single/unbindCard）
  /// 入参 marks(卡密id逗号分隔) / appId
  static Future<Map<String, dynamic>> agentSingleUnbind(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/single/unbindCard',
        method: 'PUT',
        data: data,
      );

  /// 单码批量删除（DELETE /agent/single）
  /// 入参 marks(卡密id逗号分隔) / appId
  static Future<Map<String, dynamic>> agentSingleDelete(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/single',
        method: 'DELETE',
        data: data,
      );

  /// 单码批量加时/减时（PUT /agent/single/set-card-time）
  /// 入参 appId / ids(数组) / 其余时间字段
  static Future<Map<String, dynamic>> agentSingleSetTime(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/single/set-card-time',
        method: 'PUT',
        data: data,
      );

  /// 单码价格查询（GET /agent/single/price/{appId}）
  /// 返回 data 含 moneyHour/moneyDay/.../moneyCount/myselfMoney/hasDoTime
  static Future<Map<String, dynamic>> agentSinglePrice(String appId) =>
      _client.request(
        url: '$_agentBase/agent/single/price/$appId',
        method: 'GET',
        quiet: true,
      );

  // ---------- 会员应用：注册码 ----------

  /// 注册码列表（GET /agent/register/single）
  static Future<Map<String, dynamic>> agentRegisterList(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/register/single',
        method: 'GET',
        data: data,
        quiet: true,
      );

  /// 注册码创建（POST /agent/register/create）
  static Future<Map<String, dynamic>> agentRegisterCreate(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/register/create',
        method: 'POST',
        data: data,
      );

  /// 注册码批量启用/禁用（PUT /agent/register/disable）
  static Future<Map<String, dynamic>> agentRegisterDisable(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/register/disable',
        method: 'PUT',
        data: data,
      );

  /// 注册码批量删除（DELETE /agent/register）
  static Future<Map<String, dynamic>> agentRegisterDelete(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/register',
        method: 'DELETE',
        data: data,
      );

  /// 注册码价格查询（GET /agent/register/price/{appId}）
  static Future<Map<String, dynamic>> agentRegisterPrice(String appId) =>
      _client.request(
        url: '$_agentBase/agent/register/price/$appId',
        method: 'GET',
        quiet: true,
      );

  // ---------- 会员应用：充值码 ----------

  /// 充值码列表（GET /agent/recharge/single）
  static Future<Map<String, dynamic>> agentRechargeList(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/recharge/single',
        method: 'GET',
        data: data,
        quiet: true,
      );

  /// 充值码创建（POST /agent/recharge/create）
  static Future<Map<String, dynamic>> agentRechargeCreate(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/recharge/create',
        method: 'POST',
        data: data,
      );

  /// 充值码批量启用/禁用（PUT /agent/recharge/disable）
  static Future<Map<String, dynamic>> agentRechargeDisable(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/recharge/disable',
        method: 'PUT',
        data: data,
      );

  /// 充值码批量删除（DELETE /agent/recharge）
  static Future<Map<String, dynamic>> agentRechargeDelete(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/recharge',
        method: 'DELETE',
        data: data,
      );

  /// 充值码价格查询（GET /agent/recharge/price/{appId}）
  static Future<Map<String, dynamic>> agentRechargePrice(String appId) =>
      _client.request(
        url: '$_agentBase/agent/recharge/price/$appId',
        method: 'GET',
        quiet: true,
      );

  // ---------- 下级代理 ----------

  /// 下级代理列表（GET /agent/common/list/{appId}）
  /// 返回 data.data 为下级代理数组，data.self 为当前代理自身信息
  static Future<Map<String, dynamic>> agentSubList(String appId) =>
      _client.request(
        url: '$_agentBase/agent/common/list/$appId',
        method: 'GET',
        quiet: true,
      );

  /// 删除代理（含子代理）（DELETE /agent/common/delete）
  /// 入参 agentId / appId
  static Future<Map<String, dynamic>> agentSubDelete(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/delete',
        method: 'DELETE',
        data: data,
      );

  /// 代理权限开关（GET /agent/common/auth）
  /// 入参 appId / authName(has_unbind|has_disable|has_children|is_disable) /
  ///      agentId / status(0有权限|1无权限)
  static Future<Map<String, dynamic>> agentSubAuth(Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/auth',
        method: 'GET',
        data: data,
        quiet: true,
      );

  /// 给下级代理充值（POST /agent/common/recharge）
  /// 入参 money / appId / agentId
  static Future<Map<String, dynamic>> agentSubRecharge(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/recharge',
        method: 'POST',
        data: data,
      );

  /// 代理申请列表（审批）（GET /agent/common/apply/list/{appId}）
  /// 返回 data 为数组，元素含 id / nickname / reason / agentKey / status / createTime
  static Future<Map<String, dynamic>> agentApplyList(String appId) =>
      _client.request(
        url: '$_agentBase/agent/common/apply/list/$appId',
        method: 'GET',
        quiet: true,
      );

  /// 审核代理申请（POST /agent/common/handle）
  /// 入参 key(代理密钥) / status(1通过|2驳回) / id(申请编号) / appId
  static Future<Map<String, dynamic>> agentApplyHandle(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/handle',
        method: 'POST',
        data: data,
      );

  // ---------- 对接大厅 ----------

  /// 仓库列表（GET /agent/repository/list）
  /// 入参 current / pagesSize / repositoryName / devNickname
  /// 返回 data.records 为仓库数组（含 repository 对象与 appCount/proxyCount）
  static Future<Map<String, dynamic>> agentRepositoryList(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/repository/list',
        method: 'GET',
        data: data,
        quiet: true,
      );

  /// 仓库详情（GET /agent/repository/{id}/detail）
  /// 返回 data.repository（仓库信息）+ data.goods（仓库内应用数组）
  static Future<Map<String, dynamic>> agentRepositoryDetail(String id) =>
      _client.request(
        url: '$_agentBase/agent/repository/$id/detail',
        method: 'GET',
        quiet: true,
      );

  /// 申请代理应用（POST /agent/repository/proxy/single/{goodId}）
  /// 付费应用需余额充足（agentBuyMoney），审核通过后扣款
  static Future<Map<String, dynamic>> agentRepositoryProxy(String goodId) =>
      _client.request(
        url: '$_agentBase/agent/repository/proxy/single/$goodId',
        method: 'POST',
      );

  // ---------- 应用申请 ----------

  /// 应用申请记录（GET /agent/app/apply）
  /// 返回 data 为数组，元素含 id / agentKey / createTime / reason / status
  static Future<Map<String, dynamic>> agentAppApplyList() => _client.request(
        url: '$_agentBase/agent/app/apply',
        method: 'GET',
        quiet: true,
      );

  /// 提交应用申请（POST /agent/app/apply）
  /// 入参 reason(申请理由) / agentKey(上级密钥)
  static Future<Map<String, dynamic>> agentAppApplySubmit(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/app/apply',
        method: 'POST',
        data: data,
      );

  // ---------- 个人中心 ----------

  /// 修改昵称（POST /agent/common/re_info）
  static Future<Map<String, dynamic>> agentUpdateNickname(String nickname) =>
      _client.request(
        url: '$_agentBase/agent/common/re_info',
        method: 'POST',
        data: {'nickname': nickname},
      );

  /// 修改密码（POST /agent/common/update-pwd）
  /// 入参 password(新密码) / confirmPwd(确认新密码) / originalPassword(原密码)
  static Future<Map<String, dynamic>> agentUpdatePassword({
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  }) =>
      _client.request(
        url: '$_agentBase/agent/common/update-pwd',
        method: 'POST',
        data: {
          'password': newPassword,
          'confirmPwd': confirmPassword,
          'originalPassword': oldPassword,
        },
      );

  // ---------- 手机 / 邮箱换绑（两步：解绑原 → 绑定新） ----------
  // 对应网页端 change-phone / change-email 组件（已抓包核实）：
  //   第一步：图形验证码 + 原绑定验证码 → original/unbind 发码 → original/valid 校验
  //   第二步：图形验证码 + 新绑定 → new_sms|new_email/bind 发码 → new_* /valid 校验
  // 图形验证码统一走 /common/captcha（getCaptchaAuth），返回 {auth, img}。

  /// 发送原手机验证码（GET /agent/common/sms/original/unbind）
  /// 入参 imgInput 图形验证码 / imgAuth 图形验证码凭证 / phone(可空) / input(原手机验证码)
  static Future<Map<String, dynamic>> agentSendOldPhoneCode(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/sms/original/unbind',
        method: 'GET',
        data: data,
      );

  /// 校验原手机验证码（GET /agent/common/sms/original/valid）
  static Future<Map<String, dynamic>> agentVerifyOldPhone(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/sms/original/valid',
        method: 'GET',
        data: data,
      );

  /// 发送新手机验证码（GET /agent/common/sms/new_sms/bind）
  /// 入参 imgInput / imgAuth / phone(新手机) / twoInput(新手机验证码)
  static Future<Map<String, dynamic>> agentSendNewPhoneCode(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/sms/new_sms/bind',
        method: 'GET',
        data: data,
      );

  /// 校验新手机验证码（GET /agent/common/sms/new_sms/valid）
  /// 入参 input(新手机验证码)
  static Future<Map<String, dynamic>> agentVerifyNewPhone(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/sms/new_sms/valid',
        method: 'GET',
        data: data,
      );

  /// 发送原邮箱验证码（GET /agent/common/email/original/unbind）
  static Future<Map<String, dynamic>> agentSendOldEmailCode(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/email/original/unbind',
        method: 'GET',
        data: data,
      );

  /// 校验原邮箱验证码（GET /agent/common/email/original/valid）
  static Future<Map<String, dynamic>> agentVerifyOldEmail(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/email/original/valid',
        method: 'GET',
        data: data,
      );

  /// 发送新邮箱验证码（GET /agent/common/email/new_email/bind）
  /// 入参 imgInput / imgAuth / email(新邮箱) / twoInput(新邮箱验证码)
  static Future<Map<String, dynamic>> agentSendNewEmailCode(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/email/new_email/bind',
        method: 'GET',
        data: data,
      );

  /// 校验新邮箱验证码（GET /agent/common/email/new_email/valid）
  /// 入参 input(新邮箱验证码)
  static Future<Map<String, dynamic>> agentVerifyNewEmail(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/common/email/new_email/valid',
        method: 'GET',
        data: data,
      );

  /// 代理支付方式（GET /agent/vip?type=2）
  /// 返回 data 为数组，元素含 id / name / payType(wxpay|alipay)
  static Future<Map<String, dynamic>> agentPayMethods() => _client.request(
        url: '$_agentBase/agent/vip',
        method: 'GET',
        queryParameters: {'type': '2'},
        quiet: true,
      );

  /// 代理余额充值（POST /agent/vip/recharge-money）
  /// 入参 payId(支付方式ID) / money(金额)
  /// 返回 data 为易支付跳转链接（pay.blyfw.cn/submit.php?...）
  static Future<Map<String, dynamic>> agentRechargeMoney({
    required num payId,
    required num money,
    bool desktop = false,
  }) =>
      _client.request(
        url: '$_agentBase/agent/vip/recharge-money',
        method: 'POST',
        data: {'payId': payId, 'money': money},
        quiet: true,
        headers: desktop ? {'User-Agent': AppConstants.desktopUA} : null,
      );

  /// 代理订单历史（GET /agent/recharge/order-history）
  /// 入参 current / pagesSize / orderNum / status(0待支付|1已支付|3全部)
  /// 注意：响应结构为顶层 {code,msg,count,list}，list 为订单数组
  static Future<Map<String, dynamic>> agentOrderHistory(
          Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/recharge/order-history',
        method: 'GET',
        data: data,
        quiet: true,
      );

  // ---------- 站内信 ----------

  /// 消息面板（GET /agent/message/panel）
  /// 返回 data.unreadCount(未读数) + data.latestList(最新消息)
  static Future<Map<String, dynamic>> agentMessagePanel() => _client.request(
        url: '$_agentBase/agent/message/panel',
        method: 'GET',
        quiet: true,
      );

  /// 消息列表（GET /agent/message/list/{type}）
  /// 入参 current / pagesSize / title / type(0未读|1全部)
  /// 返回 data.total + data.data
  static Future<Map<String, dynamic>> agentMessageList(
          String type, Map<String, dynamic> data) =>
      _client.request(
        url: '$_agentBase/agent/message/list/$type',
        method: 'GET',
        data: data,
        quiet: true,
      );

  /// 消息详情（GET /agent/message/details?messageUserId=）
  static Future<Map<String, dynamic>> agentMessageDetail(String id) =>
      _client.request(
        url: '$_agentBase/agent/message/details',
        method: 'GET',
        data: {'messageUserId': id},
        quiet: true,
      );

  /// 标记已读（GET /agent/message/read/{id}）
  static Future<Map<String, dynamic>> agentMessageRead(String id) =>
      _client.request(
        url: '$_agentBase/agent/message/read/$id',
        method: 'GET',
        quiet: true,
      );

  /// 全部标记已读（GET /agent/message/read-all）
  static Future<Map<String, dynamic>> agentMessageReadAll() => _client.request(
        url: '$_agentBase/agent/message/read-all',
        method: 'GET',
        quiet: true,
      );

  // ---------- 开发者端站内信（对应网页 /dev/message） ----------

  /// 消息面板（GET /message/panel）
  /// 返回 data.unreadCount(未读数) + data.latestList(最新消息)
  static Future<Map<String, dynamic>> developerMessagePanel() =>
      _client.request(
        url: '/message/panel',
        method: 'GET',
        quiet: true,
      );

  /// 消息列表（GET /message/list/{type}）
  /// 入参 current / pagesSize / title / type(0未读|1全部)
  /// 返回 data.total + data.data
  static Future<Map<String, dynamic>> developerMessageList(
          String type, Map<String, dynamic> data) =>
      _client.request(
        url: '/message/list/$type',
        method: 'GET',
        data: data,
        quiet: true,
      );

  /// 消息详情（GET /message/details?messageUserId=）
  static Future<Map<String, dynamic>> developerMessageDetail(String id) =>
      _client.request(
        url: '/message/details',
        method: 'GET',
        data: {'messageUserId': id},
        quiet: true,
      );

  /// 标记已读（GET /message/read/{id}）
  static Future<Map<String, dynamic>> developerMessageRead(String id) =>
      _client.request(
        url: '/message/read/$id',
        method: 'GET',
        quiet: true,
      );

  /// 全部标记已读（GET /message/read-all）
  static Future<Map<String, dynamic>> developerMessageReadAll() =>
      _client.request(
        url: '/message/read-all',
        method: 'GET',
        quiet: true,
      );
}
