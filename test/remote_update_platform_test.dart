// 版本更新：iOS / 安卓按平台选链测试。
// realNotice 来自线上公告 html_content 的真实结构化文本（2026-12-08 拉取），
// 后台 ios 链接已改成真正的 .ipa，用它验证 iOS 拿 ipa、安卓拿 apk。
import 'package:flutter_test/flutter_test.dart';
import 'package:cookieweb_app/services/remote_update_service.dart';

void main() {
  const realNotice = '''
公告：喵咕网络验证
版本：1.0.7
更新内容：1:优化界面，与apk注入功能2:修复多处已知bug
强制更新：否
是否直链：否
更新链接：https://pan.new-cdn.com/f/d/3bmMI5/%E5%96%B5%E5%A7%91%E7%BD%91%E7%BB%9C%E9%AA%8C%E8%AF%81.apk
外部更新链接：https://share.feijipan.com/s/Xq86ugl9
ios更新链接：https://pan.new-cdn.com/f/4G3kT8/%E5%96%B5%E5%92%95%E7%BD%91%E7%BB%9C%E9%AA%8C%E8%AF%81.ipa
ios外部更新链接：https://share.feijipan.com/s/Xq86ugl9
反馈群：421284359
客服QQ：1035482713
''';

  tearDown(() => RemoteUpdateService.debugOverrideIsIOS = null);

  test('线上真实公告解析：4 个链接字段全部正确', () {
    final cfg = RemoteUpdateService.instance.parseForTest(realNotice);
    expect(cfg.version, '1.0.7');
    expect(cfg.forceUpdate, false);
    expect(cfg.isDirectLink, false);
    expect(cfg.updateUrl, endsWith('.apk'));
    expect(cfg.externalUpdateUrl, 'https://share.feijipan.com/s/Xq86ugl9');
    expect(cfg.iosUpdateUrl, endsWith('.ipa'));
    expect(cfg.iosExternalUpdateUrl, 'https://share.feijipan.com/s/Xq86ugl9');
    expect(cfg.feedbackGroup, '421284359');
    expect(cfg.feedbackQQ, '1035482713');
  });

  test('iOS：拿到真正的 .ipa 链接，绝不拿到 .apk', () {
    RemoteUpdateService.debugOverrideIsIOS = true;
    final cfg = RemoteUpdateService.instance.parseForTest(realNotice);
    expect(cfg.isIOSPlatform, true);
    expect(cfg.effectiveUpdateUrl, endsWith('.ipa'));
    expect(cfg.effectiveUpdateUrl, isNot(endsWith('.apk')));
    expect(cfg.effectiveExternalUrl, 'https://share.feijipan.com/s/Xq86ugl9');
    expect(cfg.hasEffectiveUpdateUrl, true);
  });

  test('安卓：拿到 .apk 链接，行为不变', () {
    RemoteUpdateService.debugOverrideIsIOS = false;
    final cfg = RemoteUpdateService.instance.parseForTest(realNotice);
    expect(cfg.isIOSPlatform, false);
    expect(cfg.effectiveUpdateUrl, endsWith('.apk'));
    expect(cfg.effectiveUpdateUrl, isNot(endsWith('.ipa')));
    expect(cfg.effectiveExternalUrl, 'https://share.feijipan.com/s/Xq86ugl9');
  });

  test('两平台链接确实不同（不会互相串台）', () {
    RemoteUpdateService.debugOverrideIsIOS = true;
    final iosUrl = RemoteUpdateService.instance
        .parseForTest(realNotice)
        .effectiveUpdateUrl;
    RemoteUpdateService.debugOverrideIsIOS = false;
    final apkUrl = RemoteUpdateService.instance
        .parseForTest(realNotice)
        .effectiveUpdateUrl;
    expect(iosUrl, isNot(apkUrl));
    expect(iosUrl, endsWith('.ipa'));
    expect(apkUrl, endsWith('.apk'));
  });

  test('后台未填 ios 链接时 iOS 回退通用链接（兼容旧公告）', () {
    RemoteUpdateService.debugOverrideIsIOS = true;
    final oldNotice = realNotice
        .replaceAll(RegExp(r'ios更新链接：.*\n'), '')
        .replaceAll(RegExp(r'ios外部更新链接：.*\n'), '');
    final cfg = RemoteUpdateService.instance.parseForTest(oldNotice);
    expect(cfg.iosUpdateUrl, '');
    expect(cfg.effectiveUpdateUrl, cfg.updateUrl);
    expect(cfg.effectiveExternalUrl, cfg.externalUpdateUrl);
  });

  test('版本比较：1.0.7 > 本地 1.0.0 会提示更新', () {
    final s = RemoteUpdateService.instance;
    expect(s.compareVersion('1.0.7', RemoteUpdateService.localVersion) > 0,
        true);
  });

  test('多行公告/更新内容：续行保留并用换行连接（2222/111 场景）', () {
    final s = RemoteUpdateService.instance;
    const multi = '''
公告：第一行公告
2222
111
版本：2.0.0
更新内容：修复若干bug
新增功能A
新增功能B
反馈群：421284359
''';
    final cfg = s.parseForTest(multi);
    expect(cfg.announcement, '第一行公告\n2222\n111');
    expect(cfg.updateContent, '修复若干bug\n新增功能A\n新增功能B');
    expect(cfg.version, '2.0.0');
    expect(cfg.feedbackGroup, '421284359');
  });

  test('单行公告不回归：原有格式仍正确', () {
    final cfg = RemoteUpdateService.instance.parseForTest(realNotice);
    expect(cfg.updateContent, '1:优化界面，与apk注入功能2:修复多处已知bug');
  });

  test('更新内容带编号冒号多行：1:/2: 不误判为字段，全部保留换行', () {
    const notice = '''
公告：测试公告
版本：2.0.0
更新内容：
1:优化界面
2:修复bug
3:新增功能
强制更新：否
更新链接：https://pan.new-cdn.com/f/d/3bmMI5/app.apk
''';
    final cfg = RemoteUpdateService.instance.parseForTest(notice);
    expect(cfg.updateContent, '1:优化界面\n2:修复bug\n3:新增功能');
    expect(cfg.version, '2.0.0');
    expect(cfg.forceUpdate, false);
    expect(cfg.updateUrl, endsWith('.apk')); // URL 里的 http: 不误判
    expect(cfg.announcement, '测试公告');
  });
}
