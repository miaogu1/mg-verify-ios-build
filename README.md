# cookieWeb 应用说明

由 uni-app 项目迁移而来的 Flutter 跨平台应用，完整保留原项目的业务逻辑、接口协议与界面风格，可直接打包为 Android APK 安装使用。

## 技术栈

| 分类 | 技术选型 |
| --- | --- |
| 框架 | Flutter 3.24.5（Dart 3.5.4） |
| 状态管理 | Provider |
| 网络请求 | Dio |
| 本地存储 | SharedPreferences |
| WebView | webview_flutter |
| 日期处理 | intl |
| 构建目标 | Android（Java 17 + AGP 8.1.0） |

## 项目结构

```
cookieweb_app/
├── lib/
│   ├── main.dart                 # 应用入口、路由与主题
│   ├── core/
│   │   ├── constants.dart        # 全局常量、主题色与接口地址
│   │   ├── network/
│   │   │   ├── api.dart          # 接口定义层
│   │   │   └── api_client.dart   # HTTP 客户端与拦截器
│   │   ├── storage/storage.dart  # 本地存储封装
│   │   └── utils/                # 通用工具（格式化、系统信息等）
│   ├── models/                   # 数据模型（用户、应用、卡密）
│   ├── providers/                # 全局状态（登录态、用户信息）
│   ├── widgets/                  # 复用组件（渐变按钮、信息卡片、菜单项等）
│   └── pages/                    # 业务页面
│       ├── splash/               # 启动页
│       ├── login/                # 登录、注册
│       ├── main/                 # 底部 Tab 框架
│       ├── home/                 # 首页（应用列表入口）
│       ├── mine/                 # 我的（个人中心）
│       ├── webview/              # 内嵌网页
│       ├── app_manage/           # 应用管理（详情、密钥、安全、版本等）
│       ├── cardConfig/           # 卡密管理（配置、列表、设置）
│       ├── activity/             # 活动列表
│       └── vipMode/              # 会员签到（日历视图）
├── android/                      # Android 构建配置
├── ios/                          # iOS 工程（预留）
├── web/                          # Web 构建配置
├── static_assets/                # 静态图片资源
└── pubspec.yaml                  # 依赖声明
```

## 功能清单

| 模块 | 页面 | 说明 |
| --- | --- | --- |
| 用户 | 启动页 | 启动时校验登录态并自动跳转 |
| 用户 | 登录 / 注册 | 表单校验、验证码、Token 持久化 |
| 框架 | 底部 Tab | 首页、我的两个主入口 |
| 应用管理 | 应用列表 | 应用卡片展示与增删 |
| 应用管理 | 应用详情 | 基本信息与功能入口 |
| 应用管理 | 密钥配置 | 密钥的生成与管理 |
| 应用管理 | 安全配置 | 安全策略设置 |
| 应用管理 | 版本管理 | 版本信息维护 |
| 应用管理 | 变量管理 / 字段配置 / 云函数 | 对应后台配置功能 |
| 卡密 | 卡密配置 | 卡密类型与规则 |
| 卡密 | 卡密列表 | 分页展示、批量删除 |
| 卡密 | 卡密设置 | 生成参数设置 |
| 活动 | 活动列表 | 活动展示与参与 |
| 签到 | 签到日志 | 日历视图展示每日签到状态 |
| 其他 | WebView | 内嵌 H5 页面 |
| 主题 | 配色板 | 多套预设配色，一键切换、全局生效并持久化 |

## 环境要求

- Flutter SDK 3.24.5 及以上
- Dart SDK 3.5.4
- Java 17（Android 构建）
- Android SDK（API 34）

## 快速开始

```bash
# 安装依赖
flutter pub get

# 运行调试
flutter run

# 静态检查
flutter analyze
```

## 打包发布

```bash
# 一键重建（推荐）：仅打包 arm64-v8a，剔除 32 位 / x86 / x86_64
bash build_arm64.sh

# 或手动执行：
# 1. 加载构建环境（依赖统一在 YLML 目录）
source /workspace/YLML/env.sh
# 2. 仅打包 arm64（Flutter 3.47 必须用 --target-platform 才能只注入 arm64 引擎库，
#    仅靠 build.gradle 的 abiFilters 无法剔除 libapp.so / libflutter.so 的其它 ABI）
flutter build apk --release --target-platform android-arm64
```

产物输出路径：`build/app/outputs/flutter-apk/app-release.apk`

> 注意：不要用裸 `flutter build apk --release` 打包，否则会把 `armeabi-v7a`（32 位）和 `x86_64` 一起打进去，APK 体积变大且包含无用 ABI。`build_arm64.sh` 已内置该参数并会在构建后校验产物 ABI。

如需修改应用版本号，编辑 `pubspec.yaml` 中的 `version` 字段，或使用 `--build-name` 与 `--build-number` 参数覆盖。

## 配置说明

接口地址与主题色集中在 `lib/core/constants.dart` 中维护：

| 配置项 | 位置 | 说明 |
| --- | --- | --- |
| 接口地址（默认域名） | `AppConstants.baseUrl` | 后端 API 根地址（主域名） |
| 接口域名池 | `AppConstants.apiDomains` | 多域名列表，主域名网络失败时自动切换备用域名重试 |
| Token 键名 | `AppConstants.tokenKey` | 本地存储中的登录凭证键 |
| 主渐变 | `AppColors.primaryGradient` | 全局按钮与头部渐变（深空藏蓝 → 深邃宝蓝） |
| 会员渐变 | `AppColors.vipGradient` | 会员/VIP 卡片渐变（香槟金 → 古铜金） |
| 配色板 | `PalettePresets` | 内置多套主题色，`ThemeProvider` 切换与持久化 |
| 主题色 | `AppColors` | 文本、边框、功能色等统一管理 |

接口请求统一走 `lib/core/network/api_client.dart`，自动携带 Token 并处理登录失效跳转，新增接口只需在 `lib/core/network/api.dart` 中声明即可。
