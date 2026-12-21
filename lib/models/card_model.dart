/// 卡密信息模型
class CardModel {
  final String? id;
  final String? card;
  final int type; // 0 小时卡, 1 天卡, 2 周卡, 3 半月卡, 4 月卡, 5 季度卡, 6 半年卡, 7 年卡, 8 永久卡
  final int isDisable; // 0 正常, 1 禁用
  final int isUsed; // 0 未使用, 1 已使用
  final String? mark;
  final String? mac;
  final String? createTime;
  final String? endTime;
  final String? useTime;
  final Map<String, dynamic> raw;

  CardModel({
    this.id,
    this.card,
    this.type = 0,
    this.isDisable = 0,
    this.isUsed = 0,
    this.mark,
    this.mac,
    this.createTime,
    this.endTime,
    this.useTime,
    Map<String, dynamic>? raw,
  }) : raw = raw ?? {};

  factory CardModel.fromJson(Map<String, dynamic> json) => CardModel(
        id: json['id']?.toString(),
        card: json['card']?.toString(),
        type: _toInt(json['type']),
        isDisable: _toInt(json['isDisable'] ?? json['status']),
        isUsed: _toInt(json['isUsed'] ?? json['cardIsUsed']),
        mark: json['mark']?.toString(),
        mac: json['mac']?.toString(),
        createTime: json['createTime']?.toString(),
        endTime: json['endTime']?.toString(),
        useTime: json['useTime']?.toString(),
        raw: json,
      );

  static int _toInt(dynamic value) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  String get displayId => id ?? card ?? '';
  String get statusText => isDisable == 0 ? '正常' : '禁用中';
  bool get isActive => isDisable == 0;
  bool get isUsedText => isUsed == 1;

  String get typeText {
    const typeMap = {
      0: '小时卡',
      1: '天卡',
      2: '周卡',
      3: '半月卡',
      4: '月卡',
      5: '季度卡',
      6: '半年卡',
      7: '年卡',
      8: '永久卡',
    };
    return typeMap[type] ?? '未知类型';
  }
}
