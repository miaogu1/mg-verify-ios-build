/// 用户信息模型
class UserInfo {
  /// 用户表主键 ID（即“ID”，登录账号唯一编号）
  final String? id;

  /// 登录账号名
  final String? username;

  /// 昵称
  final String? nickname;

  /// 邮箱
  final String? email;

  /// 手机号
  final String? phone;

  /// 已绑定的 QQ（QQ UID，来自 center/me 或 agent/common/details 的 qqUid）
  final String? qqUid;

  /// 已绑定的微信（微信 UID，来自 center/me 或 agent/common/details 的 wxUid）
  final String? wxUid;

  /// 开发者唯一标识（UID/开发者ID，来自 /center 的 developerId）
  final String? uid;

  /// 头像地址
  final String? avatar;

  /// 账户余额（self-details 的 balance / 账户余额）
  final String? balance;

  /// 卡密额度（单码类额度）
  final String? cardQuota;

  /// APP 额度（会员应用额度）
  final String? appQuota;

  /// 会员/应用到期时间
  final String? vipExpire;

  /// 用户标签（多个标签，逗号分隔展示）
  final String? label;

  /// 实名认证状态（0未认证 1已认证，或 -1 未认证等）
  final String? realAuth;

  /// 注册时间
  final String? regTime;

  UserInfo({
    this.id,
    this.username,
    this.nickname,
    this.email,
    this.phone,
    this.qqUid,
    this.wxUid,
    this.avatar,
    this.uid,
    this.balance,
    this.cardQuota,
    this.appQuota,
    this.vipExpire,
    this.label,
    this.realAuth,
    this.regTime,
  });

  /// 解析个人中心详情数据（GET /developer/center/details 的 data 对象）。
  /// data 顶层含 id、nickname、username、email、phone 等字段，并可能含
  /// 额度、到期、标签、实名、注册时间等；对所有取值做宽容解析，
  /// 兼容多种命名（snake/camel/different）以便不同后端返回都能展示。
  factory UserInfo.fromJson(Map<String, dynamic> json) {
    String? pick(List<Object?> keys) {
      for (final k in keys) {
        final v = json[k];
        if (v != null && v.toString().isNotEmpty) return v.toString();
      }
      return null;
    }

    final id = pick(['id', 'userId', 'user_id']);
    // UID = 开发者唯一编号；真实接口里 developerId / id 即用户编号
    final uid = pick([
      'uid',
      'UID',
      'developerId',
      'developer_id',
      'devUid',
      'inviteCode',
    ]) ??
        id;
    final avatar = pick([
      'avatar',
      'headImg',
      'head_img',
      'icon',
      'pic',
      'userIcon',
      'img',
    ]);
    // 卡密额度：真实字段 card
    final cardQuota = pick([
      'card',
      'cardQuota',
      'card_quota',
      'cardLine',
      'card_line',
      'quota',
      'cardLimit',
      'kaimiQuota',
      'singleQuota',
    ]);
    // APP额度：真实字段 app
    final appQuota = pick([
      'app',
      'appQuota',
      'app_quota',
      'vipQuota',
      'vip_quota',
      'appLimit',
      'memberQuota',
      'devNumber',
    ]);
    final balance = pick([
      'balance',
      'money',
      'accountBalance',
      'account_balance',
      '余额',
      'balanceAmount',
      'leftMoney',
    ]);
    // 会员/应用到期：真实字段 member
    final vipExpire = pick([
      'member',
      'vipExpire',
      'vip_expire',
      'expireTime',
      'expire_time',
      'expire',
      'vipEndTime',
      'vip_time',
      'endTime',
      'dueTime',
      'memberExpire',
    ]);
    final label = pick([
      'label',
      'labels',
      'tag',
      'tags',
      'labelName',
      'label_name',
      'userLabel',
      'remark',
    ]);
    final realAuth = pick([
      'realAuth',
      'real_auth',
      'realName',
      'real_name',
      'realNameStatus',
      'isRealName',
      'verify',
      'authStatus',
      'realId',
      'idCardVerified',
    ]);
    final regTime = pick([
      'regTime',
      'reg_time',
      'registerTime',
      'register_time',
      'createTime',
      'create_time',
      'registTime',
      'createdAt',
      'regDate',
    ]);
    return UserInfo(
      id: id,
      username: json['username']?.toString(),
      nickname: json['nickname']?.toString(),
      email: json['email']?.toString(),
      phone: json['phone']?.toString(),
      qqUid: pick(['qqUid', 'qq_uid', 'qqUid', 'qq']),
      wxUid: pick(['wxUid', 'wx_uid', 'wechatUid', 'wechat_uid', 'wx']),
      avatar: avatar,
      uid: uid,
      balance: balance,
      cardQuota: cardQuota,
      appQuota: appQuota,
      vipExpire: vipExpire,
      label: label,
      realAuth: realAuth,
      regTime: regTime,
    );
  }

  String get displayName {
    if (nickname != null && nickname!.isNotEmpty) return nickname!;
    if (username != null && username!.isNotEmpty) return username!;
    return '未登录用户';
  }

  /// 实名认证是否已通过（宽容判断多种取值）
  bool get isRealAuthed {
    final v = realAuth;
    if (v == null || v.isEmpty) return false;
    return v == '1' || v.toLowerCase() == 'true' || v == 'yes' ||
        v == 'Y' || v == '已认证' || v == '已实名';
  }

  /// 用户标签列表（逗号/顿号/空格分隔）
  List<String> get labelList {
    final v = label;
    if (v == null || v.isEmpty) return const [];
    return v
        .split(RegExp(r'[,，、\s]+'))
        .where((e) => e.isNotEmpty)
        .toList();
  }
}