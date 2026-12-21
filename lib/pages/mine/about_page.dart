import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../services/qq_launcher.dart';
import '../../services/remote_update_service.dart';

/// 关于我们页：关于QQ / 官方群 / 隐私协议 / 备案 / 软著
/// 反馈 QQ 与 QQ 群统一放于此页（公司要求）。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  RemoteUpdateConfig? _config;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cfg = await RemoteUpdateService.instance.fetchConfig();
    if (mounted) setState(() => _config = cfg);
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _config ?? RemoteUpdateConfig.empty();

    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: const Text('关于我们'),
        backgroundColor: AppColors.pageBg,
        elevation: 0.5,
      ),
      body: ListView(
        children: [
          // 顶部 Logo / 版本信息
          _buildHeader(),
          const SizedBox(height: 8),
          _section(
            '反馈与联系',
            [
              if (cfg.feedbackQQ.isNotEmpty)
                _entry(
                  icon: Icons.chat_bubble_outline,
                  color: AppColors.info,
                  title: '反馈QQ',
                  sub: '客服${cfg.feedbackQQ}',
                  onTap: () => QqLauncher.openChat(cfg.feedbackQQ),
                ),
              if (cfg.feedbackGroup.isNotEmpty)
                _entry(
                  icon: Icons.group_outlined,
                  color: AppColors.accentGreen,
                  title: '官方群',
                  sub: 'QQ群 ${cfg.feedbackGroup}',
                  onTap: () => QqLauncher.openGroup(cfg.feedbackGroup),
                ),
            ],
          ),
          _section('法律与权益', [
            _entry(
              icon: Icons.privacy_tip_outlined,
              color: AppColors.purple,
              title: '隐私协议',
              sub: '用户注册协议与隐私政策',
              onTap: () => _openDoc('隐私协议', _privacyText),
            ),
            _entry(
              icon: Icons.badge_outlined,
              color: AppColors.warning,
              title: 'App备案',
              sub: '国家互联网信息服务备案',
              onTap: () => _openDoc(
                'App备案',
                '本应用已依法向国家互联网信息办公室完成移动互联网应用程序（App）备案。\n\n'
                    '备案主体：喵咕网络验证。\n'
                    '备案编号：待补充。\n\n'
                    '如遇备案信息相关问题，可联系我们核实。',
              ),
            ),
            _entry(
              icon: Icons.copyright_outlined,
              color: AppColors.success,
              title: '版权声明',
              sub: '软件著作权与版权',
              onTap: () => _openDoc('版权声明', _copyrightText),
            ),
          ]),
          const SizedBox(height: 24),
          Center(
            child: Text(
              '${AppConstants.appName} v${RemoteUpdateService.localVersion}',
              style: const TextStyle(color: AppColors.textLight, fontSize: 12),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 24),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.15),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.asset(
              'static_assets/images/ic_logo.png',
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            AppConstants.appName,
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '专业的网络验证管理平台',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> entries) {
    if (entries.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              title,
              style: const TextStyle(
                color: AppColors.textSub,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ...entries,
        ],
      ),
    );
  }

  Widget _entry({
    required IconData icon,
    required Color color,
    required String title,
    required String sub,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 22),
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppColors.textMain,
          ),
        ),
        subtitle: Text(
          sub,
          style: const TextStyle(fontSize: 12, color: AppColors.textLight),
        ),
        trailing: const Icon(Icons.chevron_right, color: AppColors.textLight),
        onTap: onTap,
      ),
    );
  }

  /// 打开协议/声明全文
  void _openDoc(String title, String content) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _DocPage(title: title, content: content),
      ),
    );
  }
}

/// 协议/声明正文页
class _DocPage extends StatelessWidget {
  final String title;
  final String content;
  const _DocPage({required this.title, required this.content});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(
        title: Text(title),
        backgroundColor: AppColors.pageBg,
        elevation: 0.5,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: SelectableText(
          content,
          style: const TextStyle(
            fontSize: 14,
            height: 1.8,
            color: AppColors.textSub,
          ),
          // 全局已配置中文 localizations，长按复制菜单自动显示"复制/粘贴/全选"
          // （无需手动构建 contextMenuBuilder）
        ),
      ),
    );
  }
}

/// 隐私协议（用户注册协议 + 隐私政策，公司提供的注册协议已补全扩充）
const String _privacyText = '''
喵咕网络验证 · 用户注册协议及隐私政策

欢迎您使用喵咕网络验证。为使用本平台服务，请您仔细阅读并充分理解本协议的全部内容，特别是涉及您权利义务、个人信息保护以及责任豁免的条款。您完成注册或开始使用平台服务，即视为您已阅读、理解并同意接受本协议约束。

一、用户信息与注册
1. 您在注册账号时，需按本平台要求提供真实、准确、完整且有效的信息，包括但不限于个人用户的姓名、手机号码、电子邮箱，企业用户的企业名称、统一社会信用代码、法定代表人信息、联系方式等。
2. 若您提供的注册信息发生变更（如手机号码更换、企业名称变更、经营地址调整等），需在变更之日起7日内登录平台账号完成信息更新，以保障账户安全与平台业务正常开展。
3. 您应妥善保管账号、密码及实名认证使用的主体身份信息，并对以您的账号实施的全部行为负责。因您保管不善导致的损失，由您自行承担。

二、账号使用规范
1. 一个账号仅限本人或本企业使用，不得出借、转租、转售或以其他方式允许他人使用。
2. 不得利用本平台从事任何违法违规活动，包括但不限于制作、传播计算机病毒、恶意代码，从事网络攻击、流量劫持、恶意刷量等行为。
3. 您发布、上传、接入本平台的信息与程序，应符合法律法规及社会主义核心价值观，不得侵犯第三方知识产权或其他合法权益。

三、隐私保护
1. 我们高度重视您的个人信息安全，将按照相关法律法规采取合理必要的技术与管理措施，保障您的个人信息不受非法收集、使用、披露与篡改。
2. 我们仅在为您提供服务所必需的范围内收集、使用您的个人信息，并仅用于账户管理、安全验证、服务改进等合理用途。
3. 未经您的同意，我们不会向任何第三方出售或非法提供您的个人信息，法律法规另有规定或有权机关要求的情形除外。
4. 您可通过本平台提供的渠道查询、更正、删除您的个人信息，或依法行使其他个人信息相关权利。

四、服务的变更、中断与终止
1. 我们可能会根据业务发展需要对平台功能、服务内容进行调整，并尽可能提前告知。
2. 如因系统维护、升级或不可抗力导致服务中断，我们将尽力恢复并及时通知，但不承担由此产生的直接或间接损失。
3. 您存在违反本协议或法律法规行为的，我们有权视情节采取警示提醒、限制功能、暂停服务直至注销账号等措施。

五、知识产权与版权
1. 本平台及其关联产品所涉及的商标、LOGO、界面设计、文档、程序代码等知识产权归平台所有或依法取得授权。
2. 未经我们书面许可，任何单位或个人不得擅自复制、修改、传播、反编译或以其他方式使用上述成果。
3. 您在平台上接入的程序、内容的所有权归您所有，您保证其来源合法、不侵犯第三方权益。

六、免责声明
1. 对于因您自身原因（如泄露账号、不当操作、误信诈骗等）造成的损失，本平台不承担法律责任。
2. 对于因不可抗力、黑客攻击、网络故障、第三方服务中断等非本平台过错导致的损失，本平台在法律法规允许的范围内免除责任。
3. 您应对通过本平台接入、上传、发布、传播的程序、代码、内容及行为承担全部法律责任。如因您个人违反国家法律法规、政策规定，或存在软件侵权、侵犯第三方知识产权、传播违法信息、从事网络犯罪等行为，由此产生的一切法律责任与后果均由您自行承担，本平台不承担任何责任。
4. 您使用本平台从事的任何经营活动、商业行为及其产生的交易纠纷、税务问题、行政处罚等，均由您自行负责处理并承担相应责任，本平台仅提供技术服务，不参与也不承担相关责任。
5. 因您未妥善保管账号、密码、密钥、授权信息等导致账号被盗、数据泄露、资金损失或其他后果的，由您自行承担，本平台不承担法律责任。
6. 本平台提供的软件、工具、模板及示例代码仅供学习交流与技术参考使用，您在使用过程中产生的任何直接或间接损失，本平台不承担赔偿责任。

七、争议解决
本协议的订立、履行及争议解决均适用中华人民共和国法律。因本协议产生的争议，双方应友好协商解决；协商不成的，任何一方均可提交平台所在地有管辖权的人民法院处理。

八、协议更新与最终解释权
1. 我们可能会根据法律法规及业务变化适时更新本协议。更新后的协议将通过平台公示或以其他适当方式通知您。您继续使用平台服务，即视为接受更新后的协议。
2. 本协议的解释权归本平台所有。本平台有权在法律允许的范围内对本协议条款进行解释，并有权根据平台运营需要对本协议进行修订、补充或调整，修订后的协议自公示之日起生效。
3. 如本协议的任何条款被认定为无效或不可执行，不影响其余条款的效力，其余条款仍应继续履行。

九、联系我们
如您对本协议或平台服务有任何疑问、意见或建议，欢迎通过本平台公示的官方QQ、官方群等渠道与我们联系，我们将在收到反馈后及时处理。
''';

/// 版权声明
const String _copyrightText = '''
喵咕网络验证 · 版权与软件著作权声明

1. 本应用（包括但不限于移动客户端程序、服务端程序、文档说明、商标、视觉标识等）的著作权、专利权、商标权及其他知识产权归权利人所有或依法取得授权，受《中华人民共和国著作权法》及相关法律法规保护。

2. 本应用的软件著作权已依法登记（登记信息详见应用内备案与软著公示栏目），任何单位或个人不得未经授权复制、发行、反向工程、拆解、编译或制作衍生作品。

3. 接入本平台进行网络验证的应用开发者，对其在平台内创建、上传、配置的程序代码与数据内容享有相应权利，并承诺其来源合法、不侵犯任何第三方的知识产权。

4. 任何未经授权使用本应用或其组成部分的行为，均视为侵权，我们保留依法追究法律责任的权利。

如您发现有侵犯版权、软著或其他知识产权的情形，欢迎联系我们举报核实。
''';