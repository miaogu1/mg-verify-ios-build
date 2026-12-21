/// 应用信息模型
class AppModel {
  final String? id;
  final String? appId;
  final String? name;
  final String? appName;
  final String? icon;
  final int type; // 0 单码应用, 1 会员应用
  final int mode; // 0 收费, 1 免费
  final int isDisable; // 0 正常, 1 停用
  final String? appKey;
  final Map<String, dynamic> raw;

  AppModel({
    this.id,
    this.appId,
    this.name,
    this.appName,
    this.icon,
    this.type = 0,
    this.mode = 0,
    this.isDisable = 0,
    this.appKey,
    Map<String, dynamic>? raw,
  }) : raw = raw ?? {};

  factory AppModel.fromJson(Map<String, dynamic> json) => AppModel(
        id: json['id']?.toString(),
        appId: json['appId']?.toString(),
        name: json['name']?.toString(),
        appName: json['appName']?.toString(),
        icon: json['icon']?.toString(),
        type: (json['type'] ?? json['appType'] ?? 0) is int
            ? (json['type'] ?? json['appType'] ?? 0) as int
            : int.tryParse((json['type'] ?? json['appType'] ?? 0).toString()) ??
                0,
        mode: (json['mode'] ?? json['isFree'] ?? 0) is int
            ? (json['mode'] ?? json['isFree'] ?? 0) as int
            : int.tryParse((json['mode'] ?? json['isFree'] ?? 0).toString()) ??
                0,
        isDisable: (json['isDisable'] ?? json['status'] ?? 0) is int
            ? (json['isDisable'] ?? json['status'] ?? 0) as int
            : int.tryParse(
                    (json['isDisable'] ?? json['status'] ?? 0).toString()) ??
                0,
        appKey: json['appKey']?.toString(),
        raw: json,
      );

  String get displayId => id ?? appId ?? '';
  String get displayName => name ?? appName ?? '未知应用';

  String get typeText => type == 1 ? '会员应用' : '单码应用';
  String get modeText => mode == 1 ? '免费' : '收费';
  String get statusText => isDisable == 0 ? '正常' : '停用';
  bool get isActive => isDisable == 0;

  Map<String, dynamic> toJson() => {...raw};
}
