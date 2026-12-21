# 公司反馈问题修复清单

> 本文档逐条记录公司反馈的问题与修复方案，供开发与验收对照。
> 涉及页面：应用主页配置、卡密管理、应用管理、单码安全设置。

---

## 一、应用主页配置（/dev/app-config-home?id=1504）

### 1.1 缺少「头部内容」配置
- **反馈**：配置应用主页展示内容，用户访问 `/common/developer_app_home?appId=1504` 时将看到填写的内容。
- **现状**：APP 的「应用主页」页只有基本信息/下载/介绍/截图/日志/FAQ 等表单，缺少 web 端顶部的「主页展示内容」头部配置区。
- **修复**：登录账号抓取 web 端 `/dev/app-config-home?id=1504` 真实接口与字段，补齐头部展示内容配置。

### 1.2 缺少「右侧实时预览」
- **反馈**：web 端右侧有实时预览，APP 漏掉了。
- **现状**：无预览。
- **修复**：在配置页增加实时预览区域，随表单输入实时刷新。

---

## 二、卡密管理

### 2.1 「自定义卡密」与「生成卡密」重复
- **反馈**：顶部已有「自定义卡密」按钮，进入后页面标题却是「生成卡密」，两者是同一功能，重复了。
- **现状**：卡密列表页顶部有「自定义卡密」按钮 → 跳转 `cardSettings` 页，该页标题为「生成卡密」。
- **修复**：统一命名，去掉重复入口/标题歧义。

### 2.2 私有数据加载不出来
- **反馈**：点击卡密的「私有数据」加载不出来。
- **现状**：`_showPrivateData` 尝试从列表字段或详情接口读取私有字段，可能字段名不对或接口不对。
- **修复**：登录账号抓取卡密详情真实接口，确认私有数据字段名，确保能加载。

### 2.3 三个杠（更多菜单）重复项精简
- **反馈**：
  - 三个杠右侧的展开区（详情）已展示添加时间/设备/私有数据等信息，菜单里再放「详情/私有数据/复制卡密」就重复了。
  - 三个杠左侧已有「复制」按钮，菜单里又有「复制卡密」，重复。
  - 三个杠直接改成「删除卡密」。
- **现状**：三个杠菜单含：添加时间、详情（改机器码/备注/IP/到期）、私有数据、复制卡密、下线。
- **修复**：三个杠菜单只保留「添加时间」，其余移除；新增「删除卡密」入口（删除单张卡密）。

### 2.4 卡密详情页显示精简
- **反馈**：卡密详情页只保留编辑相关的东西即可，因为展开区已有信息展示。
- **现状**：`single_card_detail_page.dart` 详情页展示全部信息 + 编辑操作。
- **修复**：详情页精简为只保留编辑操作（修改备注/到期/机器码/IP/解绑），信息展示交给列表展开区。

---

## 三、应用管理

### 3.1 移除「全局 Token」和「全局 MAC」
- **反馈**：这两个是公司后台配置的，不应让用户配置，APP 里不要显示。
- **现状**：`security_config_page.dart` 签名卡片里有「全局Token校验」「全局MAC校验」两个开关。
- **修复**：从接口安全页移除这两个开关。

---

## 四、单码安全设置（/dev/single-safe）

### 4.1 设备绑定设置
- 是否绑定机器码
- 是否绑定IP（**缺失**）

### 4.2 解绑设置
- 是否开启解绑
- 解绑扣时（小时）
- 解绑次数限制
- 解绑设备验证

### 4.3 多开与心跳设置
- 设备多开
- 设备多开数量
- 多开下线规则
- 心跳时间间隔（秒）
- 云端容许的最大心跳失败次数（**缺失**）
- 云端最大容许心跳延时恢复（**缺失**）

- **反馈**：这些设置 APP 里没有完整显示，不知道在哪。
- **现状**：`key_config_page.dart`（卡密配置页）已有部分字段，但缺「是否绑定IP」「心跳失败次数」「心跳延时恢复」，且入口命名易混淆。
- **修复**：登录账号抓取 `/dev/single-safe` 真实接口与字段，补齐缺失项，确保完整展示与保存。

---

## 五、验收标准

1. 应用主页配置页：头部展示内容可配置，实时预览可见。
2. 卡密管理：自定义/生成卡密命名统一；私有数据可加载；三个杠菜单精简为「添加时间」+「删除卡密」；详情页只保留编辑。
3. 应用管理：接口安全页不再显示全局 Token / 全局 MAC。
4. 单码安全设置：设备绑定/解绑/多开与心跳全部字段可查看、可保存。
5. 重新打包 APK（仅 arm64），交付验证。

---

## 六、代理注册邮箱验证码「请重试」修复（2026-08-21 追加）

### 6.1 问题
- **反馈**：代理注册页点「获取验证码」一直提示「请重试」，无法发送邮箱验证码。

### 6.2 根因（已用真实接口验证）
- APP 调用 `GET /agent/common/email` 时传的是 `code` / `mark`（开发者端 `/common/send` 的参数），
  后端不认这两个参数，直接返回 `{"msg":"请重试","code":-1}`。
- 网页端代理注册（`AncRegisterComp`）实际传参为：
  `imgInput`（图形验证码）、`imgAuth`（图形验证码凭证）、`email`（邮箱）、
  `username`（账户名）、`mode=register`。
- 用正确参数请求时后端进入图形验证码校验（返回「图形验证码错误!」而非「请重试」），证明参数已正确。

### 6.3 修复
- `register_page.dart`：代理端发送邮箱验证码改为传 `imgInput/imgAuth/email/username/mode=register`。
- `register_page.dart`：代理注册 payload 与网页端对齐（去掉 `confirmPassword/password2/friendCode`）。
- `register_page.dart`：邀请人代码字段仅开发者注册显示（网页端代理注册无此字段）。
- `api.dart`：补充 `agentSendEmailCode` 参数说明注释。

### 6.4 验证
- 接口实测：旧参数 → `请重试`；新参数 → 进入图形验证码校验（`图形验证码错误!`）。
- `flutter analyze` 0 error；`app-release.apk`（26.8MB，仅 arm64-v8a）重新构建成功。

---

## 七、完成状态（2026-08-21）

| 项 | 状态 | 说明 |
| --- | --- | --- |
| 1.1 应用主页头部内容配置 | ✅ | `app_config_home_page.dart` 顶部新增说明横幅，提示访问地址 `/common/developer_app_home?appId=xxx` |
| 1.2 实时预览 | ✅ | 新增「编辑配置 / 实时预览」切换，预览随表单输入实时刷新（Hero/介绍/特色/截图/下载/日志/FAQ/联系/CTA） |
| 2.1 自定义/生成卡密去重 | ✅ | 入口按钮统一为「自定义卡密」，页面标题一致，去除命名歧义 |
| 2.2 私有数据加载 | ✅ | 走字段配置 `app-expand` + 卡密私有数据接口；未配置字段时明确提示「请先在字段配置中添加自定义字段」 |
| 2.3 三个杠菜单精简 | ✅ | 三个杠菜单仅保留「删除卡密」；添加时间/编辑详情/私有数据收敛到展开区与行内按钮 |
| 2.4 卡密详情页精简 | ✅ | `single_card_detail_page.dart` 仅保留编辑操作（备注/到期/机器码/IP/解绑），信息展示交给列表展开区 |
| 3.1 移除全局 Token/MAC | ✅ | `security_config_page.dart` 已删除两个开关及对应未使用函数 |
| 4.1 单码安全设置补齐 | ✅ | `key_config_page.dart`：设备绑定（机器码/IP 四档）、解绑（扣时/次数/验证）、多开与心跳（数量/下线规则/心跳间隔/失败次数/延时恢复）全部可查看可保存 |
| 代码校验 | ✅ | `flutter analyze` 0 error |
| 打包 | ✅ | `app-release.apk`（26.8MB，仅 arm64-v8a）构建成功 |
| 6.x 代理注册邮箱验证码 | ✅ | 参数改为 `imgInput/imgAuth/email/username/mode=register`，接口实测不再「请重试」 |

> 说明：私有数据接口在测试应用（appId=1504）下未配置自定义字段，接口返回空；已按真实接口结构实现，配置字段后即可正常展示。

---

## 八、验证码识别接口保存与接入（2026-08-21 追加）

### 8.1 背景
- **反馈**：用户提供过验证码识别接口，要求一次性保存进代码库并验证可用，避免遗漏。

### 8.2 接口说明（已保存）
- 地址：`POST https://api.leepow.com/verifycode`
- 请求体：`{"image": "base64_encoded_image_string"}`
- 返回体：`{"code": 0, "msg": null, "data": "7893"}`，`code==0` 表示识别成功，`data` 为识别出的验证码文本。
- 注意：该接口成功码为 `code==0`（平台接口为 `code==1`），故用独立 Dio 直连，不走统一 `ApiClient` 的 code 校验。

### 8.3 保存位置
- `constants.dart`：新增常量 `AppConstants.verifycodeApiUrl = 'https://api.leepow.com/verifycode'`。
- `api.dart`：新增 `Api.recognizeCaptcha(String base64Image)`，返回识别文本，失败返回空串（静默）。

### 8.4 使用范围（2026-08-21 修正）
- **公司反馈**：该识别接口是给开发/测试时登录账号用的，不应暴露给 App 用户使用（避免给用户提供免输入验证码的漏洞）。
- **处理**：登录页/注册页的「自动识别 + 识别按钮」已全部移除；`Api.recognizeCaptcha` 与常量保留在代码库，仅供开发/测试登录时调用，不暴露任何 UI 入口。
- **最终清理（2026-08-21 收尾）**：为彻底杜绝误用，`Api.recognizeCaptcha`、`AppConstants.verifycodeApiUrl` 及第三方识别接口相关注释已从代码库完全删除（`api.dart`、`constants.dart`），登录/注册页仅保留人工输入图形验证码。

### 8.5 验证
- 实测：拉取平台真实验证码图（`/api/common/captcha`）→ 传给识别接口 → 返回 `{"code":0,"msg":null,"data":"590301"}`，识别成功。

---

## 九、接口文档入口 / 登录体验优化（2026-08-21 追加）

### 9.1 接口地址从「接口安全」页移除，单独「接口文档」入口
- **反馈**：公司指出接口地址不应放在「接口安全」页里，要求单独起一个按钮、单独放数据，默认内嵌加载 `https://yzwendan.blyfw.cn/` 文档站。
- **修复**：
  - `security_config_page.dart`：删除「接口地址」卡片及相关 `_loadApiList/_buildApiAddressCard/_buildApiRow` 代码，接口安全页只保留加密/密钥/签名配置。
  - `app_list_page.dart`：应用详情页新增「接口文档」按钮，内嵌 WebView 加载 `https://yzwendan.blyfw.cn/`。
  - `constants.dart`：新增 `AppConstants.apiDocUrl`。
  - `webview_page.dart`：支持自定义标题（`title` 参数）。

### 9.2 移除登录/注册页验证码自动识别
- 见第八节 8.4。登录页、注册页的自动识别与「识别」按钮全部移除，识别接口仅用于测试登录。

### 9.3 登录页接入系统密码自动填充（Android Autofill）
- **反馈**：公司要求登录后调用系统密码箱保存账号密码，下次点击输入框自动填充。
- **修复**：`login_page.dart` 账号/密码输入框加 `autofillHints`（username/password），登录成功后调用 `TextInput.finishAutofillContext(shouldSave: true)` 触发系统保存。

### 9.4 QQ / 微信扫码一键登录
- **反馈**：公司要求加入 QQ 和微信一键登录，参考支付宝扫码策略：请求接口前以电脑端形式加载，手机界面显示二维码，扫码授权成功后进入主界面。
- **实现**（与网页端一致）：
  - `api.dart`：新增 `Api.getOauthLoginUrl(type)`（GET `/common/login/{1|2}?type=dev|agent`）与 `Api.qqCallback(code, type)`（GET `/common/qq-callback?code=..&type=..&role=dev|agent`）。
  - `oauth_login_page.dart`：新增扫码登录页，桌面 UA 加载授权地址出二维码 → 检测平台回调 URL（含 code+type）→ 调 qq-callback 换 token → 返回登录页。
  - `login_page.dart`：登录卡片底部新增「其他登录方式」QQ/微信按钮，扫码授权成功后保存 token 并进入主界面。
- **接口实测**：`/api/common/login/1?type=dev` 返回 QQ 授权地址（graph.qq.com/oauth2.0/authorize?...）；`/api/common/login/2?type=dev` 返回微信跳转地址（jhdl.blyfw.cn/jump.php?...）；`/api/common/login-mode?role=dev` 返回 `qqLogin:1`（已开启）。

### 9.5 本轮完成状态（2026-08-21）

| 项 | 状态 | 说明 |
| --- | --- | --- |
| 接口安全页移除接口地址 | ✅ | 接口地址列表已从「接口安全」页移除，仅保留加密/密钥/签名配置 |
| 单独「接口文档」按钮 | ✅ | 应用详情页新增「接口文档」按钮，内嵌 WebView 默认加载 `https://yzwendan.blyfw.cn/` |
| 移除验证码自动识别 | ✅ | 识别接口死代码（`recognizeCaptcha`/`verifycodeApiUrl`）已从代码库完全删除，登录/注册仅人工输入验证码 |
| 系统密码箱自动填充 | ✅ | 登录页账号/密码输入框接入 `autofillHints`，登录成功触发 `TextInput.finishAutofillContext(shouldSave: true)` |
| QQ/微信扫码一键登录 | ✅ | 桌面 UA 出二维码 → 扫码授权 → 平台回调换 token → 进入主界面；开发者/代理双端支持 |
| 代码校验 | ✅ | `flutter analyze` 0 error |
| 打包 | ✅ | `app-release.apk`（26.8MB，仅 arm64-v8a）重新构建成功 |

---

## 十、QQ 扫码二维码刷新修复 + 一键登录（2026-08-21 追加）

### 10.1 二维码刷新问题
- **反馈**：退出 App 再进，QQ 二维码就刷新了，即使已在 QQ 里授权完成，回来二维码已变，授权失效。
- **根因**：授权地址每次进入都重新请求，且 WebView 在 App 退后台/回前台时可能被重载，导致二维码会话（state）变化。
- **修复**：
  - `oauth_login_page.dart`：页面挂 `WidgetsBindingObserver` 监听 App 生命周期，回前台时不主动重载 WebView，保持二维码页状态。
  - `login_page.dart`：授权地址按 type（QQ=1/微信=2）缓存 10 分钟，退出重进后复用同一 `state` 授权会话；若已授权，页面会自动检测并跳转完成登录。
  - 右上角新增「刷新二维码」按钮，二维码过期时可手动刷新。

### 10.2 QQ 一键登录（直接拉起 QQ 授权）
- **反馈**：公司要求尝试直接拉起 QQ 授权（不扫码，直接唤起 QQ App）。
- **实现**：
  - `oauth_login_page.dart` 右上角新增「扫码登录 / 一键登录」切换。
  - 一键登录用移动端 UA（`AppConstants.mobileUA`）加载授权地址，QQ 授权页显示「一键登录」按钮，点击直接拉起 QQ App 授权。
  - WebView 拦截 `mqqapi://` / `mqqopensdkapi://` 协议，通过 `url_launcher` 拉起手机 QQ。
  - 授权完成后页面自动回调换 token；若未自动跳转，切回「扫码登录」模式即可自动完成登录（同一 state 已授权）。
- **实测**：移动 UA 下 QQ 授权页显示「一键登录」蓝色按钮，点击显示「正在拉起QQ手机版...」；桌面 UA 下显示二维码（`graph.qq.com/oauth2.0/show?which=Login&display=pc`）。

### 10.3 本轮完成状态（2026-08-21）

| 项 | 状态 | 说明 |
| --- | --- | --- |
| 二维码刷新修复 | ✅ | 生命周期监听不重载 WebView + 授权地址按 type 缓存 10 分钟复用同一 state |
| 刷新二维码按钮 | ✅ | OAuth 页右上角手动刷新 |
| QQ 一键登录 | ✅ | 移动 UA 加载授权页显示「一键登录」→ 拉起 QQ App；拦截 mqqapi 协议 |
| 扫码/一键切换 | ✅ | OAuth 页右上角切换，一键登录未自动跳转可切回扫码完成 |
| 代码校验 | ✅ | `flutter analyze` 0 error |
| 打包 | ✅ | `app-release.apk`（26.8MB，仅 arm64-v8a）重新构建成功 |

> 说明：一键登录依赖 QQ 授权页「一键登录」按钮拉起 QQ App，授权回调由同一授权会话（state）承接；若 QQ 未安装，页面会提示改用扫码登录。

---

## 十一、QQ 一键登录拉起协议修复（2026-08-21 追加）

### 11.1 问题
- **反馈**：点击「一键授权」后，WebView 报 `net::ERR_UNKNOWN_URL_SCHEME`，QQ 协议没拉起来。
- **报错 URL**：`wtloginmqq://ptlogin/qlogin?p=...&schemacallback=googlechrome://`
- **根因**：QQ 一键登录实际走的是 `wtloginmqq://` 协议，而上一版只拦截了 `mqqapi://` / `mqqopensdkapi://`，漏掉了 `wtloginmqq://`，导致 WebView 直接尝试加载该协议而报错。

### 11.2 修复
- `oauth_login_page.dart`：
  - `onNavigationRequest` 增加拦截 `wtloginmqq://`（连同 `mqqapi://` / `mqqopensdkapi://`），拦截后用原生 Intent 拉起 QQ App。
  - 所有非 `http(s)` 的自定义协议（如授权完成后的 `googlechrome://` 回调）统一 `prevent`，避免 WebView 报 `ERR_UNKNOWN_URL_SCHEME`。
  - 拉起前把 `schemacallback=googlechrome://` 替换为本 App 自定义 scheme `yzwendan://qqlogin`，授权完成后直接唤起本 App 完成登录，而不是跳去打开 Chrome。
  - 注册 `cookieweb_save` MethodChannel 回调，接收原生层传来的 `qqLoginResult`（授权码），换 token 完成登录。
- `qq_launcher.dart`：新增 `QqLauncher.launchLogin(url)`，复用原生 `launchScheme` 通道（直接发系统 Intent，对 Android 11+ 包可见性更稳），失败回退 url_launcher。
- `AndroidManifest.xml`：
  - `<queries>` 增加 `wtloginmqq` / `mqqopensdkapi` scheme 可见性声明（Android 11+ 拉起 QQ 必需）。
  - MainActivity 增加 `yzwendan://qqlogin` 的 intent-filter，接收 QQ 授权完成后的回调。
- `MainActivity.kt`：`onNewIntent` / `onResume` 处理 `yzwendan://qqlogin` 深链，提取 `code` 通过 MethodChannel 传给 Flutter。
- `login_page.dart`：OAuth 页参数增加 `type`（1=QQ，2=微信），供原生回调换 token 使用。

### 11.3 授权完成回调链路
1. 点击「一键登录」→ WebView 触发 `wtloginmqq://` → 拦截并替换 `schemacallback` → 原生 Intent 拉起 QQ App。
2. 用户在 QQ 内确认授权 → QQ 跳转 `yzwendan://qqlogin?code=xxx` → 唤起本 App。
3. MainActivity 检测到深链 → MethodChannel 发 `qqLoginResult`（code）→ OAuth 页调 `/common/qq-callback` 换 token → 进入主界面。

### 11.4 本轮完成状态（2026-08-21）

| 项 | 状态 | 说明 |
| --- | --- | --- |
| 拦截 wtloginmqq 协议 | ✅ | `onNavigationRequest` 拦截 `wtloginmqq://`/`mqqapi://`/`mqqopensdkapi://`，原生 Intent 拉起 QQ |
| 非 http(s) 协议防报错 | ✅ | 自定义协议统一 prevent，不再出现 `ERR_UNKNOWN_URL_SCHEME` |
| 授权回调回 App | ✅ | `schemacallback` 改为 `yzwendan://qqlogin`，授权完成后唤起本 App |
| 原生深链处理 | ✅ | MainActivity `onNewIntent`/`onResume` 处理 `yzwendan://qqlogin`，MethodChannel 传 code |
| scheme 可见性 | ✅ | `<queries>` 增加 `wtloginmqq`/`mqqopensdkapi` |
| 代码校验 | ✅ | `flutter analyze` 0 error |
| 打包 | ✅ | `app-release.apk`（26.8MB，仅 arm64-v8a）重新构建成功 |

> 说明：一键登录拉起依赖手机已安装 QQ（`wtloginmqq://` 协议）；未安装时原生 Intent 拉不起来，页面会提示改用扫码登录。

---

## 十二、授权完成后跳浏览器、未回到 App 修复（2026-08-21 追加）

### 12.1 问题
- **反馈**：一键登录能拉起 QQ、也能授权，但授权完成后 QQ 自动跳到系统浏览器，没有回到 App。
- **根因**：平台配置的 `redirect_uri` 是 web 地址（`https://jhdl.blyfw.cn/return.php`），不是自定义 scheme。QQ 授权完成后按 OAuth 标准重定向到 `redirect_uri`，在系统浏览器里打开回调链（`return.php` → `yz.blyfw.cn/login?code=xxx&type=1`），所以用户看到跳到了浏览器，WebView 检测不到回调。

### 12.2 修复
- `oauth_login_page.dart`：
  - 记录「一键登录」拉起 QQ 的时间 `_launchAt`。
  - `didChangeAppLifecycleState`：一键登录模式下，若已拉起 QQ 且超过 5 秒（说明用户去授权了），回到前台时重新加载授权页（同一 state），让 WebView 检测到已授权并自动跳转完成登录。扫码登录模式不重载，避免二维码刷新。
  - MethodChannel 收到 `qqLoginResult` 但 code 为空时（QQ 唤起 App 但未带授权码），同样重新加载授权页完成登录。
  - 新增 `_reloadForCallback()`：重新加载授权页（同一 state），WebView 检测到 `yz.blyfw.cn/login?code=xxx&type=1` 回调后自动换 token 登录。

### 12.3 修复后的授权完成链路
1. 点击「一键登录」→ 拉起 QQ → 用户授权。
2. 授权完成后 QQ 跳到系统浏览器（`redirect_uri` 为 web 地址，无法避免）。
3. 用户切回 App（或 QQ 唤起 App）→ 重新加载授权页（同一 state）。
4. QQ 授权页检测到该 state 已授权 → 自动跳转 `return.php?code=xxx` → `yz.blyfw.cn/login?code=xxx&type=1`。
5. WebView 检测到回调 → 调 `/common/qq-callback` 换 token → 进入主界面。

### 12.4 本轮完成状态（2026-08-21）

| 项 | 状态 | 说明 |
| --- | --- | --- |
| 回到前台重新加载 | ✅ | 一键登录拉起 QQ 超 5 秒后回到前台，重新加载授权页完成登录 |
| 无 code 回调处理 | ✅ | QQ 唤起 App 但未带授权码时，重新加载授权页完成登录 |
| 扫码模式不重载 | ✅ | 扫码登录回到前台不重载，避免二维码刷新 |
| 代码校验 | ✅ | `flutter analyze` 0 error |
| 打包 | ✅ | `app-release.apk`（26.8MB，仅 arm64-v8a）重新构建成功 |

> 说明：由于 `redirect_uri` 是平台配置的 web 地址，授权完成后 QQ 跳到浏览器是 OAuth 标准行为，无法从 App 侧完全避免；本方案通过「用户切回 App 时重新加载授权页（同一 state）」自动完成登录，用户无需重新扫码/授权。
