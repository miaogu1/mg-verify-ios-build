import 'services/remote_update_service.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/constants.dart';
import 'core/network/api_client.dart';
import 'core/storage/storage.dart';
import 'providers/auth_provider.dart';
import 'providers/theme_provider.dart';
import 'services/notification_service.dart';
import 'pages/splash/splash_page.dart';
import 'pages/login/login_page.dart';
import 'pages/login/oauth_login_page.dart';
import 'pages/login/register_page.dart';
import 'pages/login/forget_password_page.dart';
import 'pages/main/main_tab_page.dart';
import 'pages/webview/webview_page.dart';
import 'pages/app_manage/app_list_page.dart';
import 'pages/app_manage/app_detail_page.dart';
import 'pages/app_manage/key_config_page.dart';
import 'pages/app_manage/security_config_page.dart';
import 'pages/app_manage/version_manage_page.dart';
import 'pages/app_manage/variable_manage_page.dart';
import 'pages/app_manage/field_config_page.dart';
import 'pages/app_manage/app_config_home_page.dart';
import 'pages/app_manage/cloud_function_page.dart';
import 'pages/cardConfig/card_config_page.dart';
import 'pages/cardConfig/card_list_page.dart';
import 'pages/cardConfig/card_settings_page.dart';
import 'pages/cardConfig/card_import_page.dart';
import 'pages/activity/activity_list_page.dart';
import 'pages/vipMode/sign_log_page.dart';
import 'pages/palettes/palettes_page.dart';
import 'pages/settings/settings_page.dart';
import 'pages/agent/agent_center_page.dart';
import 'pages/agent_portal/agent_single_page.dart';
import 'pages/agent_portal/agent_member_page.dart';
import 'pages/agent_portal/agent_level_page.dart';
import 'pages/agent_portal/agent_dock_page.dart';
import 'pages/agent_portal/agent_apply_page.dart';
import 'pages/agent_portal/agent_center_page.dart';
import 'pages/agent_portal/agent_message_page.dart';
import 'pages/agent_portal/agent_recharge_page.dart';
import 'pages/agent_portal/agent_orders_page.dart';
import 'pages/dev/dev_center_page.dart';
import 'pages/member/vip_user_page.dart';
import 'pages/member/vip_level_page.dart';
import 'pages/member/vip_sign_log_page.dart';
import 'pages/member/work_type_page.dart';
import 'pages/shop/shop_goods_page.dart';
import 'pages/shop/shop_order_page.dart';
import 'pages/shop/shop_withdrawal_page.dart';
import 'pages/api/api_interface_page.dart';
import 'pages/api/api_extend_page.dart';
import 'pages/api/api_record_page.dart';
import 'pages/api/api_stats_page.dart';
import 'pages/api/api_security_page.dart';
import 'pages/api/custom_response_code_page.dart';
import 'pages/api/app_subject_change_page.dart';
import 'pages/single/single_card_detail_page.dart';
import 'pages/app_manage/app_group_page.dart';
import 'pages/promotion/generalization_page.dart';
import 'pages/vip/vip_center_page.dart';
import 'pages/vip/vip_buy_page.dart';
import 'pages/hall/hall_page.dart';
import 'pages/dev/docking_template_page.dart';
import 'pages/docking/docking_home_page.dart';
import 'pages/docking/docking_service.dart';
import 'pages/docking/docking_flow_page.dart';
import 'pages/docking/docking_result_page.dart';
import 'pages/recharge/recharge_page.dart';
import 'pages/recharge/order_list_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Storage.init();
  await RemoteUpdateService.loadInstalledVersion();
  await ThemeProvider.instance.load();
  // 预加载一键对接「改配置」所需的 TXT 配置（改 TXT 即改配置）；
  // 失败不阻塞，DockingTypes 内置默认配置兜底
  try {
    await DockingTypes.loadFromTxt();
  } catch (_) {}
  // 通知服务：初始化 + 注册前后台切换监听（回前台时检测新活动）+
  // 启动即请求通知权限并做一次新活动检测
  final notify = NotificationService.instance;
  await notify.init();
  WidgetsBinding.instance.addObserver(notify);
  // 先等系统通知权限弹窗结果，再检测并弹通知，避免竞态导致首个通知丢失
  await notify.requestPermission();
  unawaited(notify.checkAndNotify());
  runApp(const CookieWebApp());
}

/// 应用根组件
class CookieWebApp extends StatelessWidget {
  const CookieWebApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()..init()),
        ChangeNotifierProvider.value(value: ThemeProvider.instance),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, _, child) {
          return MaterialApp(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            navigatorKey: navigatorKey,
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: ThemeData(
              scaffoldBackgroundColor: AppColors.pageBg,
              fontFamily: null,
              colorScheme:
                  ColorScheme.fromSeed(seedColor: AppColors.primary),
              useMaterial3: true,
              // 玻璃质感 AppBar：半透明白 + 弱分隔线
              appBarTheme: const AppBarTheme(
                backgroundColor: AppColors.glassFillStrong,
                elevation: 0,
                scrolledUnderElevation: 0,
                centerTitle: true,
                foregroundColor: AppColors.textMain,
                surfaceTintColor: Colors.transparent,
                titleTextStyle: TextStyle(
                  color: AppColors.textMain,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              // 玻璃质感输入框
              inputDecorationTheme: InputDecorationTheme(
                filled: true,
                fillColor: AppColors.glassFill,
                floatingLabelBehavior: FloatingLabelBehavior.always,
                labelStyle: const TextStyle(color: AppColors.textSub),
                floatingLabelStyle: const TextStyle(color: AppColors.textSub),
                hintStyle: const TextStyle(color: AppColors.textLight),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.glassBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.glassBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.primary),
                ),
              ),
              // 玻璃屋檐卡片
              cardTheme: CardThemeData(
                elevation: 0,
                color: AppColors.glassFill,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: AppColors.glassBorder),
                ),
              ),
              // 玻璃按钮
              elevatedButtonTheme: ElevatedButtonThemeData(
                style: ElevatedButton.styleFrom(
                  elevation: 0,
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            initialRoute: '/splash',
            routes: {
              '/splash': (_) => const SplashPage(),
              '/login': (_) => const LoginPage(),
              '/oauthLogin': (_) => const OauthLoginPage(),
              '/register': (ctx) {
                final args = ModalRoute.of(ctx)?.settings.arguments;
                final isAgent =
                    args is Map && args['isAgent'] is bool
                        ? args['isAgent'] as bool
                        : false;
                return RegisterPage(initialIsAgent: isAgent);
              },
              '/forgetPassword': (_) => const ForgetPasswordPage(),
              '/main': (_) => const MainTabPage(),
              '/webview': (_) => const WebviewPage(),
              '/appList': (_) => const AppListPage(),
              '/appDetail': (_) => const AppDetailPage(),
              '/keyConfig': (_) => const KeyConfigPage(),
              '/securityConfig': (_) => const SecurityConfigPage(),
              '/versionManage': (_) => const VersionManagePage(),
              '/variableManage': (_) => const VariableManagePage(),
              '/fieldConfig': (_) => const FieldConfigPage(),
              '/appConfigHome': (_) => const AppConfigHomePage(),
              '/cloudFunction': (_) => const CloudFunctionPage(),
              '/cardConfig': (_) => const CardConfigPage(),
              '/cardList': (_) => const CardListPage(),
              '/cardSettings': (_) => const CardSettingsPage(),
              '/cardImport': (_) => const CardImportPage(),
              '/activityList': (_) => const ActivityListPage(),
              '/signLog': (_) => const SignLogPage(),
              '/palettes': (_) => const PalettesPage(),
              '/settings': (_) => const SettingsPage(),
              '/agentCenter': (_) => const AgentCenterPage(),
              // 代理端门户（代理登录后进入）
              '/agentSingle': (_) => const AgentSinglePage(),
              '/agentMember': (_) => const AgentMemberPage(),
              '/agentLevel': (_) => const AgentLevelPage(),
              '/agentDock': (_) => const AgentDockPage(),
              '/agentApply': (_) => const AgentApplyPage(),
              '/agentPortalCenter': (_) => const AgentPortalCenterPage(),
              '/agentMessage': (_) => const AgentMessagePage(),
              '/agentRecharge': (_) => const AgentRechargePage(),
              '/agentOrders': (_) => const AgentOrdersPage(),
              '/devCenter': (_) => const DevCenterPage(),
              '/vipUser': (_) => const VipUserPage(),
              '/vipLevel': (_) => const VipLevelPage(),
              '/vipSignLog': (_) => const VipSignLogPage(),
              '/workType': (_) => const WorkTypePage(),
              '/shopGoods': (_) => const ShopGoodsPage(),
              '/shopOrder': (_) => const ShopOrderPage(),
              '/shopWithdrawal': (_) => const ShopWithdrawalPage(),
              '/apiInterface': (_) => const ApiInterfacePage(),
              '/apiRecord': (_) => const ApiRecordPage(),
              '/apiStats': (_) => const ApiStatsPage(),
              '/apiResponseCode': (_) => const CustomResponseCodePage(),
              '/apiSecurity': (_) => const ApiSecurityPage(),
              '/apiExtend': (_) => const ApiExtendPage(),
              '/appSubjectChange': (_) => const AppSubjectChangePage(),
              '/singleCardDetail': (_) => const SingleCardDetailPage(),
              '/appGroup': (_) => const AppGroupPage(),
              '/generalization': (_) => const GeneralizationPage(),
              '/vipCenter': (_) => const VipCenterPage(),
              '/vipBuy': (_) => const VipBuyPage(),
              '/recharge': (_) => const RechargePage(),
              '/order': (_) => const OrderListPage(),
              '/hall': (_) => const HallPage(),
              '/dockingTemplates': (_) => const DockingTemplatePage(),
              '/docking': (_) => const DockingHomePage(),
              '/dockingFlow': (_) => const DockingFlowPage(),
              '/dockingResult': (_) => const DockingResultPage(),
            },
          );
        },
      ),
    );
  }
}
