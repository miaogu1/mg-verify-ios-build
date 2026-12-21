-------------使用说明--------
---对接之前请在你们后台的接口管理，接口安全根据以下内容配置
--[[
1、加密方式：RSA非对称加密（RSA/PKCS1_PADDING）
2、加密编码方式：Base64编码
3、请求加密方式：全部加密
4、响应加密方式：全部加密
5、随机数防劫持：开
6、签名方式：SHA256
7、时间戳验证 ：60000
8、签名计算规则：方式二
  脚本放置位置搜索词：这里放置你的脚本代码
]]
--
-- 应用编号
local appId = 6
-- RSA公钥（接口管理-接口安全中配置的公钥对应的私钥由服务器持有）
local rsaPublicKey = [[
-----BEGIN PUBLIC KEY-----
MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDDjL7eOWhuTa1K5gNAoxM/Ln4qxSzX0XQldsVAtN3neOwgC9tFVg2Z/ItfU7d4iXqiR/BRCSxLlluP9k/zPwVd4JlUeYpkGHysjf/yVvL2HDPQVryXGiHOClzILvr3toXVklBwisR8EcQBuPzD0Onc1WKyVO3YXFN+hLVQCkyYAwIDAQAB
-----END PUBLIC KEY-----
]]
-- 应用秘钥
local appKey = "NSUDK6OVCCDYCB85"
 -- 应用版本号
local version = "1.0"
 -- 店铺地址ID
local shopId = 9
 -- 公告变量ID
local noticeId = 551
-- 时间戳验证由后台控制，客户端不写死
local serverTimeOffset = 0  -- 本地时间与服务端时间的差值（毫秒）
local function getTimestamp()
    return os.time() * 1000 + serverTimeOffset
end
local http = gg.makeRequest
-- GG框架网络请求
local json = { _version = "0.1.2" }
-- JSON编解码对象
local shopAddr = ""
  -- 店铺地址

-- 请将您的主脚本代码放在这个函数内
local function developerMainScript()
    -- 这里放置你的脚本代码
    gg.alert("验证成功！开始执行主脚本...")
end

-- 主域名 / 备用域名（已还原为明文）
local DOMAINS = decryptDomains()
local currentDomain = DOMAINS[1]
local isDomainInitialized = false

-- HTTPS 失败时是否允许降级到 HTTP
-- true  = 保证可用性（HTTPS 异常时仍能启动，推荐，默认）
-- false = 更安全（禁止降级，但 HTTPS 不可用时脚本会加载失败）
local ALLOW_HTTP_FALLBACK = true

-- ==================== 存储路径

local CONFIG_FILE_NAME = ".cache.dat"
local MAC_BACKUP_FILE = ".cache.id"
-- 【修复·解绑崩溃】PERSIST_ID_FILE 原定义在 clearAllConfig 之后（第800行），
-- Lua 局部变量声明前不可见，导致 clearAllConfig 解绑清理时 PERSIST_ID_FILE 为 nil，
-- 执行 dir .. PERSIST_ID_FILE 报错，解绑成功后无法返回卡密登录界面。
-- 这里提前声明，下方原定义改为赋值（不重复 local）。
local PERSIST_ID_FILE = ".persist_id.dat"

-- 主存储目录
local HIDDEN_STORAGE_DIR = "/storage/emulated/0/.system_cache/"

-- 候选目录（读取时按顺序查找，写入时只写主目录）
local STORAGE_DIRS = {
    HIDDEN_STORAGE_DIR,               -- 主目录（持久、隐藏）
    "/storage/emulated/0/lua_secure/", -- 旧版路径（仅读取兼容）
    "/storage/emulated/0/",            -- 旧版路径（仅读取兼容）
    "/data/local/tmp/",                -- 临时目录（仅读取兼容）
}

local function isDirWritable(dir)
    local testFile = dir .. ".write_test"
    local ok, file = pcall(io.open, testFile, "w")
    if ok and file then
        file:write("1")
        file:close()
        os.remove(testFile)
        return true
    end
    return false
end

-- 初始化：确保隐藏目录存在且可写
local SECURE_STORAGE_DIR = HIDDEN_STORAGE_DIR
local function initStorageDir()
    pcall(os.execute, "mkdir -p " .. HIDDEN_STORAGE_DIR .. " 2>/dev/null")
    if not isDirWritable(HIDDEN_STORAGE_DIR) then
        -- 隐藏目录不可写，fallback 到临时目录（极端情况，机器码可能不持久）
        SECURE_STORAGE_DIR = "/data/local/tmp/"
    end
end
initStorageDir()

-- 外链地址：以后换地址或加线路，直接往表里追加即可，按顺序逐个尝试
local CRYPTO_MODULE_URLS = {
    "https://pan.new-cdn.com/f/x4XWtA/crypto.lua",
}

local function loadCryptoModule()
    local src
    for _, url in ipairs(CRYPTO_MODULE_URLS) do
        local ok, res = pcall(http, url)
        if ok and res and res.content and tostring(res.content) ~= "" then
            src = tostring(res.content)
            break
        end
    end
    if not src then
        gg.alert("加密模块加载失败\n请检查网络连接或联系作者")
        os.exit(0)
    end
    local loader = loadstring or load
    if not loader then
        gg.alert("当前Lua环境不支持动态加载加密模块")
        os.exit(0)
    end
    local chunk, err = loader(src, "@crypto.lua")
    if not chunk then
        gg.alert("加密模块解析失败：" .. tostring(err))
        os.exit(0)
    end
    local ok, mod = pcall(chunk)
    if not ok or type(mod) ~= "table" or type(mod.init) ~= "function" then
        gg.alert("加密模块运行失败：" .. tostring(mod))
        os.exit(0)
    end
    -- init 是模块初始化（解析 RSA 公钥），不是校验，必须保留
    local initOk, initErr = pcall(mod.init, {
        publicKey = rsaPublicKey, appId = appId, appKey = appKey
    })
    if not initOk then
        gg.alert("加密模块初始化失败：" .. tostring(initErr))
        os.exit(0)
    end
    return mod
end

local Crypto = loadCryptoModule()
local SHA256 = Crypto.sha256

-- ==================== 配置存储 + 内存缓存 ====================
-- 使用 appKey 派生密钥做 XOR 加密（加解密实现在 crypto.lua），防止明文暴露卡密和机器码
-- 内存缓存避免每次读写都做文件 I/O

local _configCache = nil       -- 内存缓存（table 或 nil）
local _configDirty = false     -- 是否有未写入的修改

local function getConfigEncryptKey()
    return SHA256(appKey .. appId .. "config_salt_v1")
end

local function stringTrim(str)
    str = tostring(str)
    return str:gsub("^%s+", ""):gsub("%s+$", "")
end

local function completeDomainProtocol(domain)
    domain = stringTrim(domain)
    if domain:find("^https?://") then
        if ALLOW_HTTP_FALLBACK then
            local alt = domain:gsub("^https://", "http://")
            if alt == domain then
                alt = domain:gsub("^http://", "https://")
            end
            if alt ~= domain then
                return { domain, alt }
            end
        end
        return { domain }
    end
    return { "https://" .. domain, "http://" .. domain }
end


-- ==================== 设备标识获取（框架/真机适配） ====================
-- 分三层获取：
--   第一层（高稳定）：system property + /proc 文件，框架和真机一致
--   第二层（中稳定）：Android ID / Serial No，框架中可能不同
--   第三层（低稳定）：IMEI，框架中可能无法获取
-- 机器码以第一层为主，保证同一台设备在框架和真机中机器码一致

local function readProcInfo(filePath, pattern)
    local ok, file = pcall(io.open, filePath, "r")
    if not ok or not file then
        return ""
    end
    local content = file:read("*a")
    file:close()
    if content and pattern then
        local match = content:match(pattern)
        if match then
            return stringTrim(match)
        end
    end
    return content or ""
end

-- 第一层：系统属性（框架中通常仍为真机值）
local function getStableHardwareId()
    local parts = {}
    -- ro.product.* 和 ro.build.* 是只读 system property
    -- 即使在虚拟空间/GG框架中，这些值通常仍是真机的
    local stableProps = {
        "ro.product.model",
        "ro.product.brand",
        "ro.product.device",
        "ro.product.manufacturer",
        "ro.build.fingerprint",
        "ro.build.display.id",
        "ro.bootloader",
        "ro.hardware",
        "ro.board.platform",
        "ro.product.cpu.abi",
        "ro.product.cpu.abilist"
    }
    for _, prop in ipairs(stableProps) do
        local ok, val = pcall(gg.getProperty, prop)
        if ok and val and stringTrim(val) ~= "" then
            table.insert(parts, prop .. "=" .. stringTrim(val))
        end
    end

    -- /proc/cpuinfo 中的 Hardware 信息（真机CPU，框架无法伪造）
    local cpuHardware = readProcInfo("/proc/cpuinfo", "Hardware%s*:%s*(.-)\n")
    if cpuHardware ~= "" then
        table.insert(parts, "cpu_hw=" .. cpuHardware)
    end
    local cpuInfo = readProcInfo("/proc/cpuinfo", nil)
    if cpuInfo ~= "" then
        local _, coreCount = cpuInfo:gsub("processor", "processor")
        if coreCount > 0 then
            table.insert(parts, "cores=" .. coreCount)
        end
    end

    -- /proc/meminfo 中的 MemTotal（真机内存总量，框架中通常一致）
    local memTotal = readProcInfo("/proc/meminfo", "MemTotal:%s*(%d+)")
    if memTotal ~= "" then
        table.insert(parts, "mem=" .. memTotal)
    end

    return parts
end

-- 第二层：Android ID / Serial No（框架中可能不同，作为辅助）
local function getAndroidId()
    local androidId = ""
    local ok, serialNo = pcall(gg.getProperty, "ro.serialno")
    if ok and serialNo and stringTrim(serialNo) ~= "" then
        androidId = stringTrim(serialNo)
    else
        local ok2, androidIdRaw = pcall(gg.getProperty, "persist.sys.android_id")
        if ok2 and androidIdRaw and stringTrim(androidIdRaw) ~= "" then
            androidId = stringTrim(androidIdRaw)
        end
    end
    return androidId
end

-- 第三层：IMEI（框架中可能无法获取，作为辅助）
local function getImei()
    local imei = ""
    local imeiPaths = {
        "/data/user_de/0/com.android.providers.telephony/databases/telephony.db",
        "/data/data/com.android.providers.telephony/databases/telephony.db"
    }
    for _, path in ipairs(imeiPaths) do
        local ok, file = pcall(io.open, path, "r")
        if ok and file then
            local content = file:read("*a")
            file:close()
            local matchImei = content:match("IMEI[^%d]*(%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d)")
            if matchImei then
                imei = matchImei
                break
            end
        end
    end
    return imei
end

-- 生成设备机器码（框架/真机适配）
local function generateAndroidDeviceMac()
    -- ====== 核心原则：只用框架和真机一致的标识符生成机器码 ======
    -- 第一层（稳定属性）是主要依据，第二三层仅在第一层完全为空时才 fallback
    -- 这样同一台设备无论从真机还是框架登录，机器码都一致

    -- 第一层：稳定硬件属性（框架和真机一致）
    local parts = getStableHardwareId()

    -- 屏幕分辨率也属于稳定标识（框架中通常与真机一致）
    local ok, w, h = pcall(gg.getScreenSize)
    if ok and w and h then
        table.insert(parts, "screen=" .. tostring(w) .. "x" .. tostring(h))
    end

    if #parts > 0 then
        local combined = table.concat(parts, "|")
        return SHA256(combined)
    end

    -- ====== 以下仅在第一层完全获取失败时才使用（极端情况） ======

    -- 第二层 fallback：Android ID / Serial No
    local androidId = getAndroidId()
    if androidId ~= "" then
        return SHA256("aid=" .. androidId)
    end

    -- 第三层 fallback：IMEI
    local imei = getImei()
    if imei ~= "" then
        return SHA256("imei=" .. imei)
    end

    -- 最终 fallback：随机数 + 时间戳（不稳定，仅用于极端情况）
    local deviceId = tostring(math.random(10000000, 99999999)) .. os.time()
    return SHA256(deviceId)
end

-- ==================== 设备标识增强（帖子方案 + 虚拟机方案） ====================
-- 说明：以下为新增能力，不改动上方 generateAndroidDeviceMac() 的机器码逻辑（mac 值不变）。
--   A. Widevine deviceUniqueId（帖子方案）：真机强锚点，尽力获取，失败返回 nil
--   B. 模拟器检测（虚拟机方案）
--   C. 软指纹（虚拟机方案）：弱锚点组合，用于模拟器/无 Widevine 设备
--   D. 持久化随机 ID（虚拟机方案）：模拟器实例区分，冗余安全存储（见存储段）
-- 以上锚点只用于"存储与校验"，不参与 mac 值生成，保证已绑定设备不失效。

-- A. Widevine deviceUniqueId（帖子方案）
-- GG 框架无法直接调用 MediaDrm Java API，采用尽力而为的方式：
--   1) 系统属性  2) Widevine provisioning 目录  3) 均失败返回 nil（不影响主流程）
function getWidevineDeviceId()
    -- 方式一：系统属性（部分设备/ROM 会暴露）
    local wvProps = {
        "ro.boot.widevine",
        "persist.widevine.device_id",
        "ro.widevine.device_id",
        "ro.boot.wv.deviceid",
        "persist.wv.device_id",
    }
    for _, p in ipairs(wvProps) do
        local ok, v = pcall(gg.getProperty, p)
        if ok and v and stringTrim(v) ~= "" and stringTrim(v) ~= "unknown" then
            return stringTrim(v)
        end
    end
    -- 方式二：Widevine provisioning 目录中稳定存在的标识文件（弱锚）
    local wvDirs = {
        "/data/vendor/mediadrm/",
        "/data/mediadrm/",
        "/data/vendor/mediadrm/wvdrm/",
        "/data/misc/mediadrm/",
    }
    for _, d in ipairs(wvDirs) do
        local ok, handle = pcall(io.popen, "ls -la " .. d .. " 2>/dev/null")
        if ok and handle then
            local listing = handle:read("*a")
            handle:close()
            if listing and listing ~= "" then
                local names = {}
                for fname in listing:gmatch("([%w_%-]+%.%w+)") do
                    if #fname >= 6 and #fname <= 40 then
                        names[#names + 1] = fname
                    end
                end
                if #names > 0 then
                    table.sort(names)
                    return SHA256("wvdir=" .. table.concat(names, ","))
                end
            end
        end
    end
    return nil
end

-- B. 模拟器检测（虚拟机方案）
function detectEmulator()
    -- qemu 内核标志
    local ok, qemu = pcall(gg.getProperty, "ro.kernel.qemu")
    if ok and qemu and stringTrim(qemu) == "1" then return true end
    -- Build 指纹特征
    local ok2, fp = pcall(gg.getProperty, "ro.build.fingerprint")
    if ok2 and fp then
        local f = string.lower(fp)
        if f:find("generic") or f:find("sdk") or f:find("emulator")
           or f:find("vbox") or f:find("nox") or f:find("bluestacks")
           or f:find("ldplayer") or f:find("mumu") or f:find("ttvm") then
            return true
        end
    end
    -- 模拟器专属文件/设备节点
    local emuPaths = {
        "/dev/socket/qemud", "/dev/goldfish_pipe", "/dev/goldfish",
        "/system/lib/libc_malloc_debug_qemu.so", "/system/bin/qemu-props",
        "/system/lib/libdroid4x.so", "/system/bin/androVM-prop",
        "/system/bin/nox-prop", "/system/bin/microvirt-prop",
    }
    for _, p in ipairs(emuPaths) do
        local ok3, file = pcall(io.open, p, "r")
        if ok3 and file then
            file:close()
            return true
        end
    end
    -- CPU 架构：模拟器常为 x86/x86_64（真机绝大多数为 ARM，仅作辅助信号）
    local ok4, abi = pcall(gg.getProperty, "ro.product.cpu.abi")
    if ok4 and abi and (abi:find("x86") or abi:find("x64")) then
        return true
    end
    return false
end

-- C. 软指纹（虚拟机方案）：弱锚点组合，用于模拟器/无 Widevine 设备
function getSoftFingerprint()
    local parts = {}
    -- Android ID / 序列号
    local ok, aid = pcall(gg.getProperty, "persist.sys.android_id")
    if ok and aid and stringTrim(aid) ~= "" then table.insert(parts, "aid=" .. stringTrim(aid)) end
    local ok2, serial = pcall(gg.getProperty, "ro.serialno")
    if ok2 and serial and stringTrim(serial) ~= "" then table.insert(parts, "serial=" .. stringTrim(serial)) end
    -- Build 信息
    local ok3, model = pcall(gg.getProperty, "ro.product.model")
    if ok3 and model and stringTrim(model) ~= "" then table.insert(parts, "model=" .. stringTrim(model)) end
    local ok4, brand = pcall(gg.getProperty, "ro.product.brand")
    if ok4 and brand and stringTrim(brand) ~= "" then table.insert(parts, "brand=" .. stringTrim(brand)) end
    local ok5, fp = pcall(gg.getProperty, "ro.build.fingerprint")
    if ok5 and fp and stringTrim(fp) ~= "" then table.insert(parts, "fp=" .. stringTrim(fp)) end
    -- MAC 地址（wlan0）
    local mac = readProcInfo("/sys/class/net/wlan0/address", nil)
    if mac and stringTrim(mac) ~= "" then table.insert(parts, "mac=" .. stringTrim(mac)) end
    -- 屏幕分辨率
    local ok6, w, h = pcall(gg.getScreenSize)
    if ok6 and w and h then table.insert(parts, "screen=" .. tostring(w) .. "x" .. tostring(h)) end
    if #parts == 0 then return nil end
    return SHA256(table.concat(parts, "|"))
end

function getRandomString()
    local charset = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    local result = ""
    for i = 1, 32 do
        local idx = math.random(1, #charset)
        result = result .. charset:sub(idx, idx)
    end
    return result
end

-- ==================== 加密核心已外置到 crypto.lua ====================
local rsaDecrypt = Crypto.rsaDecrypt

-- ==================== 业务参数处理 ====================
local function getBaseParams()
    return {
        timestamp = getTimestamp(),
        safeCode = getRandomString()
    }
end

-- 签名 + RSA 加密请求参数（实现在 crypto.lua 的 buildQuery，逻辑与原版一致）
local function goEncrypt(paramsMap)
    local base = getBaseParams()
    return Crypto.buildQuery(paramsMap, appId, appKey, base.timestamp, base.safeCode)
end

local DISABLE_KEYWORDS = {"停用", "关闭", "封禁", "冻结"}

local function containsDisableKeyword(text)
    if not text then return false end
    for _, kw in ipairs(DISABLE_KEYWORDS) do
        if text:find(kw) then return true end
    end
    return false
end

-- 提取服务端明文提示（应用被停用时，服务端不走加密通道，直接返回明文JSON）
local function extractPlainHint(body)
    if not body or body == "" then return nil end
    local ok, j = pcall(json.decode, body)
    if ok and type(j) == "table" and j.msg ~= nil then
        return tostring(j.msg)
    end
    local text = tostring(body)
    text = text:gsub("<[^>]*>", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if #text > 80 then return nil end
    return text
end

-- RSA解密响应（对应 C++ 的 decrypt_response + resCommonInit 验证）
-- 增强：解密失败时检测是否为应用停用提示
local appDisabled = false  -- 全局停用标志

local function rsaDecryptResponse(responseContent)
    if not responseContent or responseContent == "" then
        return nil
    end
    local decryptStr = rsaDecrypt(responseContent)
    if decryptStr and decryptStr ~= "" then
        local success, jsonRes = pcall(json.decode, decryptStr)
        if success and jsonRes then
            -- 用服务端返回的时间戳校正本地时间偏差
            if jsonRes.timestamp then
                local serverTs = tonumber(jsonRes.timestamp)
                if serverTs then
                    serverTimeOffset = serverTs - os.time() * 1000
                end
            end
            return jsonRes
        end
    end
    -- RSA解密失败：可能服务端已停用/封禁，尝试提取明文提示
    local hint = extractPlainHint(responseContent)
    if hint and containsDisableKeyword(hint) then
        appDisabled = true
    end
    return nil
end

-- 存储目录已在前文初始化（initStorageDir）

local function writeConfig(configData)
    _configCache = configData
    _configDirty = true
    -- 只写到主存储目录（不散落到多个目录，避免垃圾文件）
    local ok, file = pcall(io.open, SECURE_STORAGE_DIR .. CONFIG_FILE_NAME, "w")
    if not ok or not file then
        -- 主目录不可写时 fallback 到临时目录
        ok, file = pcall(io.open, "/data/local/tmp/" .. CONFIG_FILE_NAME, "w")
        if not ok or not file then
            return false
        end
    end
    local jsonData = json.encode(configData)
    -- XOR 加密 + Base64 编码，防止明文暴露卡密和机器码
    local encKey = getConfigEncryptKey()
    local encrypted = Crypto.xorCipher(jsonData, encKey)
    local encoded = Crypto.encodeForStorage(encrypted)
    file:write(encoded)
    file:close()
    _configDirty = false
    return true
end

local function readConfig()
    -- 优先返回内存缓存（避免频繁文件 I/O）
    if _configCache ~= nil then
        return _configCache
    end

    -- 遍历所有候选目录查找配置文件
    local fileData = nil
    local dirs = {SECURE_STORAGE_DIR}
    for _, d in ipairs(STORAGE_DIRS) do
        if d ~= SECURE_STORAGE_DIR then
            table.insert(dirs, d)
        end
    end

    for _, dir in ipairs(dirs) do
        local ok, file = pcall(io.open, dir .. CONFIG_FILE_NAME, "r")
        if not ok or not file then
            -- 尝试旧版文件名
            ok, file = pcall(io.open, dir .. "secure_config.dat", "r")
        end
        if ok and file then
            fileData = file:read("*all")
            file:close()
            if fileData and fileData ~= "" then
                break
            end
        end
    end

    if not fileData or fileData == "" then
        _configCache = {}
        return _configCache
    end

    -- 尝试解密新版加密格式
    local encKey = getConfigEncryptKey()
    local decoded = Crypto.decodeFromStorage(fileData)
    local decrypted = Crypto.xorCipher(decoded, encKey)
    local success, configData = pcall(json.decode, decrypted)

    if not success then
        -- 兼容旧版明文格式（自动迁移）
        success, configData = pcall(json.decode, fileData)
        if not success then
            _configCache = {}
            return _configCache
        end
        -- 旧格式读取成功，标记需要加密重写
        _configDirty = true
    end

    _configCache = configData or {}
    -- 如果是旧格式或有未写入修改，自动加密保存
    if _configDirty then
        writeConfig(_configCache)
    end
    return _configCache
end

-- 机器码备份（使用与配置相同的目录，不在根目录生成文件）
-- 安全增强：备份文件加密存储 + 完整性校验（防明文暴露、防篡改）
-- 格式：v2:Base64(xorCipher(mac|SHA256(mac..key), key))；兼容旧版明文格式

-- 读取机器码备份（遍历所有候选目录）
local function readMacBackup()
    local dirs = {SECURE_STORAGE_DIR}
    for _, d in ipairs(STORAGE_DIRS) do
        if d ~= SECURE_STORAGE_DIR then
            table.insert(dirs, d)
        end
    end
    local encKey = getConfigEncryptKey()
    for _, dir in ipairs(dirs) do
        local ok, file = pcall(io.open, dir .. MAC_BACKUP_FILE, "r")
        if ok and file then
            local data = file:read("*a")
            file:close()
            if data and data ~= "" then
                data = stringTrim(data)
                -- 新版加密格式：v2:Base64(xorCipher(mac|hash, key))
                if data:sub(1, 3) == "v2:" then
                    local decoded = Crypto.decodeFromStorage(data:sub(4))
                    local decrypted = Crypto.xorCipher(decoded, encKey)
                    if decrypted and decrypted ~= "" then
                        local macPart, hashPart = decrypted:match("^(.-)|(%x+)$")
                        if macPart and hashPart and #macPart >= 32 then
                            local expectHash = SHA256(macPart .. encKey)
                            if expectHash == hashPart then
                                return macPart
                            end
                            -- 完整性校验失败：备份被篡改，忽略该备份
                        end
                    end
                else
                    -- 旧版明文格式（兼容，读取后由 saveMac 自动升级为加密格式）
                    if #data >= 32 then
                        return data
                    end
                end
            end
        end
    end
    return nil
end

-- 写入机器码备份（只写到主存储目录，不散落垃圾文件；加密 + 完整性）
local function writeMacBackup(mac)
    if not mac or mac == "" then return end
    local encKey = getConfigEncryptKey()
    local macHash = SHA256(mac .. encKey)
    local payload = mac .. "|" .. macHash
    local encrypted = Crypto.xorCipher(payload, encKey)
    local encoded = "v2:" .. Crypto.encodeForStorage(encrypted)
    local ok, file = pcall(io.open, SECURE_STORAGE_DIR .. MAC_BACKUP_FILE, "w")
    if ok and file then
        file:write(encoded)
        file:close()
    end
end

local function getMac()
    -- 1. 先从主配置读取（带完整性校验，防篡改）
    local config = readConfig()
    if config.mac then
        local encKey = getConfigEncryptKey()
        local expectHash = SHA256(config.mac .. encKey)
        if config.macHash == expectHash then
            return config.mac
        elseif config.macHash == nil then
            -- 无 macHash 字段：可能是旧版配置，也可能是篡改者删除了 macHash
            -- 用备份交叉验证区分：备份存在且与配置不一致 → 判定篡改，从备份恢复
            local backupMac = readMacBackup()
            if backupMac and backupMac ~= config.mac then
                config.mac = backupMac
                config.macHash = SHA256(backupMac .. encKey)
                writeConfig(config)
                writeMacBackup(config.mac)
                return backupMac
            end
            -- 备份不存在或与配置一致：视为旧版配置，迁移补写 macHash
            config.macHash = expectHash
            writeConfig(config)
            -- 同步把旧明文备份升级为加密格式
            writeMacBackup(config.mac)
            return config.mac
        end
        -- macHash 存在但不匹配：可能被篡改，忽略并尝试从备份恢复
        config.mac = nil
        config.macHash = nil
    end
    -- 2. 主配置没有/校验失败，从备份文件恢复
    local backupMac = readMacBackup()
    if backupMac then
        config.mac = backupMac
        config.macHash = SHA256(backupMac .. getConfigEncryptKey())
        writeConfig(config)
        return backupMac
    end
    return nil
end

local function saveMac(mac)
    local config = readConfig()
    config.mac = mac
    config.macHash = SHA256(mac .. getConfigEncryptKey())
    writeConfig(config)
    -- 同时写入加密备份文件
    writeMacBackup(mac)
    -- 同时保存设备增强信息（帖子方案 + 虚拟机方案，仅存储校验，不改变 mac 值）
    pcall(ensureDeviceInfo, mac)
    return true
end

local function saveCard(card)
    local config = readConfig()
    config.card = card
    return writeConfig(config)
end

local function getCard()
    local config = readConfig()
    return config.card or ""
end

local function saveAutoLogin(isEnable, isUserChecked, isUserRejected)
    local config = readConfig()
    if type(config.autoLogin) ~= "table" then
        config.autoLogin = {}
    end
    config.autoLogin.enable = isEnable
    config.autoLogin.checked = isUserChecked
    config.autoLogin.rejected = isUserRejected
    return writeConfig(config)
end

local function getAutoLoginStatus()
    local config = readConfig()
    if not config.autoLogin or type(config.autoLogin) ~= "table" then
        return false, false, false
    end
    return config.autoLogin.enable or false,
           config.autoLogin.checked or false,
           config.autoLogin.rejected or false
end

local function clearCard()
    local config = readConfig()
    config.card = nil
    if type(config.autoLogin) ~= "table" then
        config.autoLogin = {}
    end
    config.autoLogin.enable = false
    config.autoLogin.checked = false
    config.autoLogin.rejected = false
    return writeConfig(config)
end

local function clearAllConfig()
    _configCache = nil
    _configDirty = false
    local success = false
    -- 遍历所有候选目录清理文件
    local dirs = {SECURE_STORAGE_DIR}
    for _, d in ipairs(STORAGE_DIRS) do
        if d ~= SECURE_STORAGE_DIR then
            table.insert(dirs, d)
        end
    end

    for _, dir in ipairs(dirs) do
        -- 清理新格式配置文件
        if pcall(os.remove, dir .. CONFIG_FILE_NAME) then success = true end
        -- 清理旧格式配置文件
        if pcall(os.remove, dir .. "secure_config.dat") then success = true end
        -- 清理机器码备份
        pcall(os.remove, dir .. MAC_BACKUP_FILE)
        -- 清理旧版备份文件名
        pcall(os.remove, dir .. ".device_id")
        -- 清理持久化 ID 备份
        pcall(os.remove, dir .. PERSIST_ID_FILE)
    end
    return success
end

-- ==================== 持久化 ID + 设备信息安全存储（虚拟机方案） ====================
-- 说明：以下为新增能力，不改动机器码逻辑（mac 值不变）。
--   D. 持久化随机 ID：模拟器/无稳定硬件标识设备的主身份，冗余安全存储
--   E. 设备增强信息：widevineId + softFp + emulator + persistId 加密存储，用于校验

-- 【修复·解绑崩溃】改为复用顶部已声明的 PERSIST_ID_FILE（原为重复 local 定义）
_persistIdCache = nil

-- 读取持久化 ID（配置优先，其次独立备份，最后生成）
function getPersistentDeviceId()
    if _persistIdCache then return _persistIdCache end
    -- 1. 从配置读取
    local config = readConfig()
    if config.persistId and #config.persistId >= 32 then
        _persistIdCache = config.persistId
        return _persistIdCache
    end
    -- 2. 从独立备份读取（冗余存储）
    local dirs = {SECURE_STORAGE_DIR}
    for _, d in ipairs(STORAGE_DIRS) do
        if d ~= SECURE_STORAGE_DIR then
            table.insert(dirs, d)
        end
    end
    for _, dir in ipairs(dirs) do
        local ok, file = pcall(io.open, dir .. PERSIST_ID_FILE, "r")
        if ok and file then
            local data = file:read("*a")
            file:close()
            if data and #stringTrim(data) >= 32 then
                _persistIdCache = stringTrim(data)
                return _persistIdCache
            end
        end
    end
    -- 3. 生成新 ID 并冗余存储
    local newId = SHA256(getRandomString() .. os.time() .. tostring(math.random()))
    _persistIdCache = newId
    config.persistId = newId
    writeConfig(config)
    local ok2, file2 = pcall(io.open, SECURE_STORAGE_DIR .. PERSIST_ID_FILE, "w")
    if ok2 and file2 then
        file2:write(newId)
        file2:close()
    end
    return newId
end

-- 读取设备增强信息（内存缓存 + 配置存储）
local _deviceInfoCache = nil
function getDeviceInfo()
    if _deviceInfoCache then return _deviceInfoCache end
    local config = readConfig()
    local info = config.deviceInfo
    if type(info) ~= "table" then
        info = {}
    end
    _deviceInfoCache = info
    return info
end

-- 保存设备增强信息
function saveDeviceInfo(info)
    local config = readConfig()
    config.deviceInfo = info
    writeConfig(config)
    _deviceInfoCache = info
end

-- 计算并保存设备增强信息（帖子方案 + 虚拟机方案）
function ensureDeviceInfo(mac)
    local info = getDeviceInfo()
    local changed = false
    -- A. Widevine deviceUniqueId（帖子方案，真机强锚点）
    if not info.widevineId then
        local wv = getWidevineDeviceId()
        if wv then
            info.widevineId = wv
            changed = true
        end
    end
    -- B. 模拟器检测（虚拟机方案）
    if info.emulator == nil then
        info.emulator = detectEmulator() and 1 or 0
        changed = true
    end
    -- C. 软指纹（虚拟机方案，弱锚点组合）
    if not info.softFp then
        local fp = getSoftFingerprint()
        if fp then
            info.softFp = fp
            changed = true
        end
    end
    -- D. 持久化随机 ID（虚拟机方案，模拟器实例区分）
    if not info.persistId then
        local pid = getPersistentDeviceId()
        if pid then
            info.persistId = pid
            changed = true
        end
    end
    -- 记录首次绑定时间与 mac 绑定关系（用于校验设备是否更换）
    if mac and info.boundMac ~= mac then
        info.boundMac = mac
        info.boundAt = os.time()
        changed = true
    end
    if changed then
        saveDeviceInfo(info)
    end
    return info
end

-- 校验设备一致性：返回 true 表示设备增强信息与当前环境一致，false 表示可能更换了设备/被篡改
function verifyDeviceConsistency()
    local info = getDeviceInfo()
    if not info or not info.boundMac then
        return true, "无历史设备信息"
    end
    -- 1. 软指纹一致性（若已记录）
    if info.softFp then
        local curFp = getSoftFingerprint()
        if curFp and curFp ~= info.softFp then
            return false, "软指纹不一致"
        end
    end
    -- 2. Widevine 一致性（若已记录）
    if info.widevineId then
        local curWv = getWidevineDeviceId()
        if curWv and curWv ~= info.widevineId then
            return false, "Widevine ID 不一致"
        end
    end
    -- 3. 模拟器环境一致性（若已记录）
    if info.emulator ~= nil then
        local curEmu = detectEmulator() and 1 or 0
        if curEmu ~= info.emulator then
            return false, "模拟器环境变化"
        end
    end
    return true, "设备信息一致"
end

-- 帖子核心逻辑：机器码多来源交叉验证（对应帖子 Java/native 双路径校验思想）
-- 从三个独立来源读取机器码并比对：
--   1. 主配置（加密存储 + macHash 完整性校验）
--   2. 加密备份文件（v2: 格式）
--   3. 硬件重算（generateAndroidDeviceMac，仅作设备变更参考，不改存储值）
-- 返回: true, "一致" 或 false, "不一致原因"
function verifyMacCrossCheck()
    local encKey = getConfigEncryptKey()
    local config = readConfig()
    -- 来源1：主配置（先做完整性校验，防篡改）
    local configMac = nil
    if config.mac then
        if config.macHash == SHA256(config.mac .. encKey) then
            configMac = config.mac
        else
            return false, "配置机器码完整性校验失败（可能被篡改）"
        end
    end
    -- 来源2：加密备份
    local backupMac = readMacBackup()
    -- 来源3：硬件重算（帖子核心：硬件锚点优先）
    local hardwareMac = generateAndroidDeviceMac()
    -- 交叉比对：配置 vs 备份（双路径一致性，篡改检测）
    if configMac and backupMac and configMac ~= backupMac then
        return false, "配置与备份机器码不一致（可能被篡改）"
    end
    -- 交叉比对：配置 vs 硬件重算（设备变更检测，软信号）
    if configMac and hardwareMac and configMac ~= hardwareMac then
        return false, "机器码与硬件重算不一致（设备可能已更换）"
    end
    -- 交叉比对：备份 vs 硬件重算
    if backupMac and hardwareMac and backupMac ~= hardwareMac then
        return false, "备份机器码与硬件重算不一致（设备可能已更换）"
    end
    return true, "机器码多来源一致"
end

local function isProtocolDomainAvailable(protocolDomain)
    local testParams = { safeCode = getRandomString() }
    local encryptStr = goEncrypt(testParams)
    local fullUrl = protocolDomain .. "/api/expand/new-ver?" .. encryptStr
    local ok, response = pcall(http, fullUrl)
    if not ok or not response then
        return false
    end
    local responseContent = tostring(response.content)
    if responseContent == "" then
        return false
    end
    local blockKeywords = { "屏蔽", "拦截", "禁止访问", "404 Not Found", "502 Bad Gateway", "503 Service Unavailable" }
    for _, keyword in ipairs(blockKeywords) do
        if string.find(responseContent, keyword) then
            return false
        end
    end
    local jsonRes = rsaDecryptResponse(responseContent)
    return jsonRes and jsonRes.code == 1 or false
end

local function switchToAvailableDomain()
    if isDomainInitialized then
        return true
    end
    local foundAvailable = false
    -- 先试各域名的首选协议，再试备用协议，避免在失效的 http 上浪费时间
    local candidates, backups = {}, {}
    for _, domain in ipairs(DOMAINS) do
        local list = completeDomainProtocol(domain)
        candidates[#candidates + 1] = list[1]
        if list[2] then backups[#backups + 1] = list[2] end
    end
    for _, c in ipairs(backups) do candidates[#candidates + 1] = c end
    for _, protoDomain in ipairs(candidates) do
        if isProtocolDomainAvailable(protoDomain) then
            currentDomain = protoDomain
            foundAvailable = true
            isDomainInitialized = true
            break
        end
    end
    return foundAvailable
end

local function enhancedDomainCheck()
    if not switchToAvailableDomain() then
        local testParams = { safeCode = getRandomString() }
        local encryptStr = goEncrypt(testParams)
        local testUrl = currentDomain .. "/api/expand/new-ver?" .. encryptStr
        local ok, response = pcall(http, testUrl)
        if not ok or not response then
            gg.alert("网络连接失败，请检查网络设置")
            return false
        end
        local responseContent = tostring(response.content)
        if responseContent == "" then
            gg.alert("服务器无响应，请稍后重试")
            return false
        end
        local jsonRes = rsaDecryptResponse(responseContent)
        if not jsonRes then
            if appDisabled then
                gg.alert("开发者已关闭，当前应用已停用")
                os.exit(0)
            end
            gg.alert("签名验证失败，请检查加密配置")
            return false
        end
        if jsonRes.code and jsonRes.msg then
            gg.alert("签名计算有误\n请检查后台配置\n将接口管理，接口安全改为\n加密方式：RSA\n签名方式：SHA256\n签名计算规则：方法二")
        else
            gg.alert("服务器响应异常")
        end
        return false
    end
    return true
end

local function enhancedMultiDomainRequest(apiPath, encryptStr)
    if not isDomainInitialized then
        if not switchToAvailableDomain() then
            return nil
        end
    end
    local fullUrl = currentDomain .. apiPath .. "?" .. encryptStr
    local ok, response = pcall(http, fullUrl)
    if not ok or not response then
        return nil
    end
    local responseContent = tostring(response.content)
    if responseContent == "" then
        return nil
    end
    local jsonRes = rsaDecryptResponse(responseContent)
    if not jsonRes then
        -- 检测到应用被停用，直接提示并退出
        if appDisabled then
            gg.alert("开发者已关闭，当前应用已停用")
            os.exit(0)
        end
        return nil
    end
    -- 检测响应中的停用提示
    if jsonRes.msg and containsDisableKeyword(jsonRes.msg) and jsonRes.code ~= 1 then
        appDisabled = true
        gg.alert("开发者已关闭，当前应用已停用")
        os.exit(0)
    end
    return jsonRes
end

-- 统一请求封装：自动处理时间戳过期(-10028)校正+重试
-- 与 Java DhNetworkUtils / Shell requestEncrypted 逻辑一致：
--   1. paramsFn() 生成参数（含 timestamp）→ 加密 → 请求
--   2. 响应 code == -10028（时间戳过期）：用响应 timestamp 校正后重试一次
--   3. rsaDecryptResponse 已自动从所有响应中提取 timestamp 校正 serverTimeOffset
-- 所有业务请求（登录/心跳/公告/版本/店铺/解绑/卡密信息）统一走此函数
local function requestWithRetry(apiPath, paramsFn)
    local paramsMap = paramsFn()
    local encryptStr = goEncrypt(paramsMap)
    local jsonRes = enhancedMultiDomainRequest(apiPath, encryptStr)
    -- 时间戳过期：校正后重试一次（与 Java/Shell 一致）
    if jsonRes and jsonRes.code == -10028 then
        if jsonRes.timestamp then
            local serverTs = tonumber(jsonRes.timestamp)
            if serverTs then
                serverTimeOffset = serverTs - os.time() * 1000
            end
        end
        local retryParams = paramsFn()
        local retryEnc = goEncrypt(retryParams)
        jsonRes = enhancedMultiDomainRequest(apiPath, retryEnc)
    end
    return jsonRes
end

local function getAppStatus()
    if not enhancedDomainCheck() then
        return nil
    end
    local jsonRes = requestWithRetry("/api/expand/app-status", function()
        return {
            safeCode = getRandomString(),
            timestamp = getTimestamp()
        }
    end)
    return jsonRes
end

local function isFreeMode()
    local appStatus = getAppStatus()
    if appStatus and appStatus.code == 1 then
        if appStatus.msg and (appStatus.msg:find("免费模式") or appStatus.msg:find("免费")) then
            return true
        end
        if appStatus.data then
            if type(appStatus.data) == "table" then
                for _, item in ipairs(appStatus.data) do
                    if item.values and tostring(item.values):find("免费") then
                        return true
                    end
                    if item.mark and tostring(item.mark):find("免费") then
                        return true
                    end
                end
            elseif type(appStatus.data) == "string" and appStatus.data:find("免费") then
                return true
            end
        end
    end
    return false
end

local function getCardInfo(card)
    if not enhancedDomainCheck() then
        return nil
    end
    local jsonRes = requestWithRetry("/api/single/info", function()
        return {
            card = card,
            safeCode = getRandomString(),
            timestamp = getTimestamp()
        }
    end)
    return jsonRes
end

-- ==================== 会话状态（供 unbind 与心跳共用） ====================
-- 注意：authToken 与 stopHeartbeat 都必须在 unbind 之前声明/前向声明，
-- 否则 unbind 内的赋值/调用会落到全局表，产生作用域 bug。
local authToken = ""        -- 登录成功后保存的 token，心跳携带；解绑时清空使其下线
local stopHeartbeat          -- 前向声明：真实定义在下方心跳段

local function unbind(card)
    if not card or card == "" then
        gg.alert("请输入卡密进行解绑")
        return false
    end
    local cardInfo = getCardInfo(card)
    if not cardInfo or cardInfo.code ~= 1 then
        gg.alert("获取卡密信息失败，无法进行解绑操作")
        return false
    end
    local boundMac = cardInfo.data and cardInfo.data.mac or ""
    if not boundMac or boundMac == "" then
        gg.alert("该卡密未绑定任何设备，无需解绑")
        return false
    end
    local currentMac = getMac()
    if not currentMac then
        currentMac = generateAndroidDeviceMac()
        saveMac(currentMac)
    end
    local function tryUnbind(withOriginalMac, originalMacValue)
        return requestWithRetry("/api/single/unbind", function()
            local tempParams = {
                safeCode = getRandomString(),
                card = card,
                newMac = "",
                timestamp = getTimestamp()
            }
            if withOriginalMac and originalMacValue and originalMacValue ~= "" then
                tempParams.originalMac = originalMacValue
            end
            return tempParams
        end)
    end
    local jsonRes = tryUnbind(false, nil)
    if jsonRes and jsonRes.code == -10010 then
        if currentMac ~= boundMac then
            gg.alert("只能在绑定的设备上解绑！", "确定")
            return false
        end
        jsonRes = tryUnbind(true, boundMac)
    end
    if jsonRes and jsonRes.code == 1 then
        if jsonRes.msg ~= "应用当前为免费模式" then
            gg.alert((jsonRes.msg or "") .. "\n您可以在其他设备进行重新登录。")
            -- 解绑成功：停止心跳 + 清空 token，使当前卡密会话立即下线
            stopHeartbeat()
            authToken = ""
            clearAllConfig()
            return true
        else
            gg.alert("当前应用为免费模式无需解绑")
        end
    elseif jsonRes then
        local errorMsg = "解绑失败：\n" .. (jsonRes.msg or "")
        if jsonRes.code == -10009 then
            errorMsg = errorMsg .. "\n可能原因：该应用不允许解绑操作"
        elseif jsonRes.code == -10010 then
            errorMsg = errorMsg .. "\n可能原因：只能在原设备解绑"
        end
        gg.alert(errorMsg)
    else
        gg.alert("解绑失败：网络请求异常")
    end
    return false
end

-- ==================== 心跳检测 + 停用提示 ====================
-- 心跳完全由服务端控制：客户端只负责定时发心跳，服务端决定是否接受。
-- 正常心跳间隔 30 秒；网络类失败时快速重试（每次间隔 3 秒），
-- 连续失败累计达到 5 次才下线（即停止心跳调度），脚本本体继续运行，绝不 os.exit。
-- 中途任意一次成功会重置失败计数；服务端明确拒绝（被踢/停用/失效/超时）则直接下线。
-- authToken 已在 unbind 之前的会话段声明，此处不再重复定义。
local HEART_INTERVAL = 30000       -- 正常心跳间隔 30 秒
local HEART_RETRY_INTERVAL = 3000  -- 网络失败后的重试间隔 3 秒
local HEART_RETRY_LIMIT = 5        -- 连续失败重试次数上限
local heartRunning = false
local heartTimerId = nil
local heartFailCount = 0           -- 连续网络失败计数（成功时清零）
local lastHeartResult = "ok"       -- 上一次心跳结果，用于决定下次调度间隔

-- 单次心跳请求
-- 返回值：ok 心跳成功；fail 网络类失败（可重试）；reject 服务端明确拒绝（直接下线）。
-- 本函数不再直接 stopHeartbeat，由 scheduleHeartbeat 依据结果决定重试或下线。
local function heartBeatOnce()
    if not isDomainInitialized then
        if not switchToAvailableDomain() then return "fail" end
    end
    -- 心跳请求封装（含 -10028 时间戳过期自动校正+重试，与 Java/Shell 一致）
    local function doHeart()
        local paramsMap = {
            safeCode = getRandomString(),
            timestamp = getTimestamp()
        }
        if authToken ~= "" then
            paramsMap.token = authToken
        end
        local encryptStr = goEncrypt(paramsMap)
        local fullUrl = currentDomain .. "/api/single/heart?" .. encryptStr
        local ok, response = pcall(http, fullUrl)
        if not ok or not response then return nil end
        local responseContent = tostring(response.content)
        if responseContent == "" then return nil end
        return rsaDecryptResponse(responseContent)
    end
    local jsonRes = doHeart()
    if not jsonRes then
        -- 网络类失败：交由调度层重试
        return "fail"
    end
    -- 时间戳过期：校正后重试一次（与 Java/Shell requestEncrypted 一致）
    if jsonRes.code == -10028 then
        if jsonRes.timestamp then
            local serverTs = tonumber(jsonRes.timestamp)
            if serverTs then
                serverTimeOffset = serverTs - os.time() * 1000
            end
        end
        jsonRes = doHeart()
        if not jsonRes then
            return "fail"
        end
    end
    -- 停用/封禁：标记下线（服务端明确拒绝，不重试）
    if jsonRes.msg and containsDisableKeyword(jsonRes.msg) and jsonRes.code ~= 1 then
        appDisabled = true
        return "reject"
    end
    -- 用户不在线（后台未配置心跳或会话超时）：服务端明确拒绝，不重试
    if jsonRes.code == -10035 then
        return "reject"
    end
    -- 服务端返回非成功（被踢/失效/过期等）：明确拒绝，不重试
    if jsonRes.code ~= 1 then
        return "reject"
    end
    return "ok"
end

-- 心跳定时器
-- 不依赖 coroutine，也绝不用阻塞循环（否则会让脚本卡死）：
--   有 gg.setTimeout → 用原生异步定时器维持心跳；
--   没有            → 跳过定时心跳，登录和主流程照常执行，不阻塞。
local _hasNativeTimer = type(gg.setTimeout) == "function"

local function _setTimeout(cb, ms)
    if not _hasNativeTimer then return nil end
    local ok, id = pcall(gg.setTimeout, cb, ms)
    if ok then return id end
    return nil
end

local function _clearTimeout(id)
    if id and type(gg.clearTimeout) == "function" then
        pcall(gg.clearTimeout, id)
    end
end

-- 心跳调度（非阻塞）：
--   成功        → 30 秒后下一次正常心跳，并清零失败计数。
--   网络失败    → 3 秒后快速重试；连续失败达到 5 次才停止调度（下线）。
--   服务端拒绝  → 直接停止调度（下线）。
local function scheduleHeartbeat()
    if not heartRunning then return end
    local delay
    if lastHeartResult == "reject" then
        -- 服务端明确拒绝（被踢/停用/失效/超时）：直接下线
        stopHeartbeat()
        return
    elseif lastHeartResult == "fail" then
        heartFailCount = heartFailCount + 1
        if heartFailCount >= HEART_RETRY_LIMIT then
            -- 连续失败达到上限：下线（停止调度），脚本继续运行
            stopHeartbeat()
            return
        end
        delay = HEART_RETRY_INTERVAL
    else
        -- 成功：清零失败计数并进入正常周期
        heartFailCount = 0
        delay = HEART_INTERVAL
    end
    heartTimerId = _setTimeout(function()
        if not heartRunning then return end
        lastHeartResult = heartBeatOnce()
        scheduleHeartbeat()
    end, delay)
end

-- 启动心跳：有原生定时器才异步调度，否则由主流程末尾的阻塞心跳接管
local function startHeartbeat()
    heartRunning = true
    if _hasNativeTimer then
        scheduleHeartbeat()
    end
end

-- 停止心跳（前向声明于 unbind 之前，此处仅赋值，不可再用 local 重声明）
stopHeartbeat = function()
    heartRunning = false
    if heartTimerId then
        _clearTimeout(heartTimerId)
        heartTimerId = nil
    end
end

local function login(card, isUserCheckedAutoLogin)
    if not card or card == "" then
        saveAutoLogin(false, false, true)
        return 0, "卡密不能为空"
    end
    local currentMac = getMac()
    if not currentMac then
        currentMac = generateAndroidDeviceMac()
        saveMac(currentMac)
    end
    -- 设备增强信息存储（帖子方案 + 虚拟机方案）：非阻塞，不改变 mac 值
    pcall(ensureDeviceInfo, currentMac)
    -- 帖子核心逻辑：机器码多来源交叉验证（非阻塞，仅记录结果供测试/风控参考）
    local xOk, xMsg = verifyMacCrossCheck()
    local xInfo = getDeviceInfo()
    xInfo.crossCheckOk = xOk and 1 or 0
    xInfo.crossCheckMsg = xMsg
    xInfo.crossCheckAt = os.time()
    pcall(saveDeviceInfo, xInfo)
    -- 使用统一请求封装（自动处理 -10028 时间戳过期校正+重试）
    local jsonRes = requestWithRetry("/api/single/login", function()
        return {
            card = card,
            safeCode = getRandomString(),
            mac = currentMac,
            timestamp = getTimestamp()
        }
    end)
    if jsonRes and jsonRes.code == 1 then
        -- 保存 token（心跳使用）
        if jsonRes.data and jsonRes.data.token then
            authToken = jsonRes.data.token
        end
        saveCard(card)
        local popupContent = ""
        local callback = nil
        if jsonRes.data and jsonRes.data.endTime then
            popupContent = string.format("登录成功！\n到期时间为：%s", jsonRes.data.endTime)
        else
            popupContent = "登录成功！"
        end
        if isUserCheckedAutoLogin then
            callback = gg.alert(popupContent, "确定", "取消自动登录")
        else
            callback = gg.alert(popupContent, "确定")
        end
        local finalEnable = false
        local finalChecked = false
        local finalRejected = false
        if isUserCheckedAutoLogin then
            if callback ~= nil and callback == 2 then
                finalEnable = false
                finalChecked = true
                finalRejected = true
            else
                finalEnable = true
                finalChecked = true
                finalRejected = false
            end
        else
            finalEnable = false
            finalChecked = false
            finalRejected = true
        end
        saveAutoLogin(finalEnable, finalChecked, finalRejected)
        -- 登录成功，启动心跳检测
        startHeartbeat()
        return 1, "登录成功"
    elseif jsonRes then
        saveAutoLogin(false, false, true)
        return 0, "登录失败：" .. (jsonRes.msg or "未知错误")
    else
        saveAutoLogin(false, false, true)
        return 0, "登录失败：网络请求异常"
    end
end

local function main()
    if not enhancedDomainCheck() then
        os.exit(0)
    end
    local freeMode = isFreeMode()
    if freeMode then
        gg.alert("当前为免费模式")
        return 1, "免费模式"
    end
    local input = {}
    local savedCard = getCard()
    local isAutoLoginEnable, isAutoLoginChecked, isUserRejected = getAutoLoginStatus()
    if savedCard and savedCard ~= "" then
        input[1] = savedCard
    end
    if isAutoLoginEnable and isAutoLoginChecked and not isUserRejected and savedCard ~= "" then
        gg.alert("正在自动登录...")
        local loginResult, loginMsg = login(savedCard, true)
        if loginResult == 1 then
            return 1, "自动登录成功"
        else
            gg.alert("自动登录失败：" .. loginMsg .. "\n请手动登录")
            saveAutoLogin(false, false, true)
        end
    end
    while true do
        -- 用 repeat..until true 包裹，内部 break 等价于 continue：跳出本回合，
        -- 随即进入 while 下一轮（兼容 Lua 5.1 / LuaJIT，避免使用 Lua 5.2+ 的 goto）
        repeat
            local defaultAutoLogin = isAutoLoginEnable and not isUserRejected
            local promptOk, promptResult
            if shopAddr == nil or shopAddr == "" then
                promptOk, promptResult = pcall(gg.prompt,
                    { "请输入卡密", "自动登录", "解绑卡密", "退出脚本" },
                    { input[1] or "", defaultAutoLogin, false, false },
                    { "text", "checkbox", "checkbox", "checkbox" })
            else
                promptOk, promptResult = pcall(gg.prompt,
                    { "请输入卡密", "自动登录", "解绑卡密", "复制购卡地址", "退出脚本" },
                    { input[1] or "", defaultAutoLogin, false, false, false },
                    { "text", "checkbox", "checkbox", "checkbox", "checkbox" })
            end
            if not promptOk or promptResult == nil then
                gg.setVisible(false)
                while not gg.isVisible() do
                    gg.sleep(300)
                end
                break
            end
            input = promptResult
            local exitIndex = (shopAddr == nil or shopAddr == "") and 4 or 5
            if input[exitIndex] then
                return 0, "用户退出脚本"
            end
            if input[2] and input[3] then
                gg.alert("不可同时选中\"自动登录\"和\"解绑卡密\"")
                break
            end
            if input[3] then
                local result = unbind(input[1])
                if result then
                    input[1] = ""
                end
                break
            end
            if input[4] then
                gg.alert("已复制购卡地址")
                gg.copyText(shopAddr)
                break
            end
            local loginResult, loginMsg = login(input[1], input[2])
            if loginResult == 1 then
                return 1, loginMsg
            else
                gg.alert(loginMsg .. "\n请重新输入卡密")
            end
        until true
    end
end

-- 公告获取（与 Java 版 showNoticeDialog 一致：标题"系统公告"，原样显示后台内容）
local function getNotice()
    if not enhancedDomainCheck() then
        return
    end
    local jsonRes = requestWithRetry("/api/expand/variable", function()
        return {
            variableId = noticeId,
            safeCode = getRandomString(),
            timestamp = getTimestamp()
        }
    end)
    if jsonRes and jsonRes.code == 1 then
        if jsonRes.data and jsonRes.data.content then
            -- 与 Java 版一致：标题"系统公告"，内容原样输出（后台 \n 已是换行）
            gg.alert(jsonRes.data.content, "我知道了")
        end
    end
end

local function getShop()
    if not enhancedDomainCheck() then
        return
    end
    local jsonRes = requestWithRetry("/api/expand/variable", function()
        return {
            safeCode = getRandomString(),
            variableId = shopId,
            timestamp = getTimestamp()
        }
    end)
    if jsonRes and jsonRes.code == 1 then
        if jsonRes.data and jsonRes.data.content then
            shopAddr = jsonRes.data.content
        end
    end
end

-- 版本检查（与 Java 版 showUpdateDialog 一致）
-- Java 版显示字段：当前版本、最新版本、更新时间、更新内容
-- Lua 用 gg.alert 模拟卡片布局，每项独立一行，带标签
local function checkVersion()
    if not enhancedDomainCheck() then
        return
    end
    local jsonRes = requestWithRetry("/api/expand/new-ver", function()
        return {
            safeCode = getRandomString(),
            timestamp = getTimestamp()
        }
    end)
    if jsonRes and jsonRes.code == 1 then
        if jsonRes.data and jsonRes.data.num and jsonRes.data.num ~= version then
            -- 与 Java 版一致：组装显示内容，每项独立一行带标签
            local verData = jsonRes.data
            local msg = "当前版本：v" .. version .. "\n"
            msg = msg .. "最新版本：v" .. (verData.num or "") .. "\n"
            -- 更新时间：仅非空时显示（与 Java 一致）
            if verData.updateTime and verData.updateTime ~= "" then
                msg = msg .. "更新时间：" .. verData.updateTime .. "\n"
            end
            -- 更新内容：与 Java 一致，原样输出后台内容
            msg = msg .. "更新内容：\n" .. (verData.content or "新版本已发布，建议尽快更新")

            if verData.forced == 0 then
                -- 普通更新：与 Java 一致的按钮文字
                local result = gg.alert(msg, "去更新", "暂不更新")
                if result == 1 then
                    gg.copyText(verData.addr or "")
                    gg.alert("已为您复制更新地址，请打开浏览器访问")
                end
            else
                -- 强制更新：与 Java 一致，提示强制更新
                msg = msg .. "\n\n此为强制更新，请更新后继续使用"
                while true do
                    local result = gg.alert(msg, "去更新", "退出脚本")
                    if result == 1 then
                        gg.copyText(verData.addr or "")
                        gg.alert("已为您复制更新下载地址，请打开浏览器访问\n更新完成后重新启动脚本")
                        os.exit(0)
                    elseif result == 2 then
                        os.exit(0)
                    end
                end
            end
        end
    end
end

-- JSON编解码库（完整代码）
local encode
local escape_char_map = {
    ["\\"] = "\\",
    ["\""] = "\"",
    ["\b"] = "b",
    ["\f"] = "f",
    ["\n"] = "n",
    ["\r"] = "r",
    ["\t"] = "t",
}
local escape_char_map_inv = { ["/"] = "/" }
for k, v in pairs(escape_char_map) do
    escape_char_map_inv[v] = k
end
local function escape_char(c)
    return "\\" .. (escape_char_map[c] or string.format("u%04x", c:byte()))
end
local function encode_nil(val)
    return "null"
end
local function encode_table(val, stack)
    local res = {}
    stack = stack or {}
    if stack[val] then error("circular reference") end
    stack[val] = true
    if rawget(val, 1) ~= nil or next(val) == nil then
        local n = 0
        for k in pairs(val) do
            if type(k) ~= "number" then
                error("invalid table: mixed or invalid key types")
            end
            n = n + 1
        end
        if n ~= #val then
            error("invalid table: sparse array")
        end
        for i, v in ipairs(val) do
            table.insert(res, encode(v, stack))
        end
        stack[val] = nil
        return "[" .. table.concat(res, ",") .. "]"
    else
        for k, v in pairs(val) do
            if type(k) ~= "string" then
                error("invalid table: mixed or invalid key types")
            end
            table.insert(res, encode(k, stack) .. ":" .. encode(v, stack))
        end
        stack[val] = nil
        return "{" .. table.concat(res, ",") .. "}"
    end
end
local function encode_string(val)
    return '"' .. val:gsub('[%z\1-\31\\"]', escape_char) .. '"'
end
local function encode_number(val)
    if val ~= val or val <= -math.huge or val >= math.huge then
        error("unexpected number value '" .. tostring(val) .. "'")
    end
    return string.format("%.14g", val)
end
local type_func_map = {
    ["nil"] = encode_nil,
    ["table"] = encode_table,
    ["string"] = encode_string,
    ["number"] = encode_number,
    ["boolean"] = tostring,
}
encode = function(val, stack)
    local t = type(val)
    local f = type_func_map[t]
    if f then
        return f(val, stack)
    end
    error("unexpected type '" .. t .. "'")
end
function json.encode(val)
    return (encode(val))
end
local parse
local function create_set(...)
    local res = {}
    for i = 1, select("#", ...) do
        res[select(i, ...)] = true
    end
    return res
end
local space_chars  = create_set(" ", "\t", "\r", "\n")
local delim_chars  = create_set(" ", "\t", "\r", "\n", "]", "}", ",")
local escape_chars = create_set("\\", "/", '"', "b", "f", "n", "r", "t", "u")
local literals     = create_set("true", "false", "null")
local literal_map  = {
    ["true"] = true,
    ["false"] = false,
    ["null"] = nil,
}
local function next_char(str, idx, set, negate)
    for i = idx, #str do
        if set[str:sub(i, i)] ~= negate then
            return i
        end
    end
    return #str + 1
end
local function decode_error(str, idx, msg)
    local line_count = 1
    local col_count = 1
    for i = 1, idx - 1 do
        col_count = col_count + 1
        if str:sub(i, i) == "\n" then
            line_count = line_count + 1
            col_count = 1
        end
    end
    error(string.format("%s at line %d col %d", msg, line_count, col_count))
end
local function codepoint_to_utf8(n)
    local f = math.floor
    if n <= 127 then
        return string.char(n)
    elseif n <= 2047 then
        return string.char(f(n / 64) + 192, n % 64 + 128)
    elseif n <= 65535 then
        return string.char(f(n / 4096) + 224, f(n % 4096 / 64) + 128, n % 64 + 128)
    elseif n <= 1114111 then
        return string.char(f(n / 262144) + 240, f(n % 262144 / 4096) + 128,
            f(n % 4096 / 64) + 128, n % 64 + 128)
    end
    error(string.format("invalid unicode codepoint '%x'", n))
end
local function parse_unicode_escape(s)
    local n1 = tonumber(s:sub(1, 4), 16)
    local n2 = tonumber(s:sub(7, 10), 16)
    if n2 then
        return codepoint_to_utf8((n1 - 55296) * 1024 + (n2 - 56320) + 65536)
    else
        return codepoint_to_utf8(n1)
    end
end
local function parse_string(str, i)
    local res = ""
    local j = i + 1
    local k = j
    while j <= #str do
        local x = str:byte(j)
        if x < 32 then
            decode_error(str, j, "control character in string")
        elseif x == 92 then
            res = res .. str:sub(k, j - 1)
            j = j + 1
            local c = str:sub(j, j)
            if c == "u" then
                local hex = str:match("^[dD][89aAbB]%x%x\\u%x%x%x%x", j + 1)
                    or str:match("^%x%x%x%x", j + 1)
                    or decode_error(str, j - 1, "invalid unicode escape in string")
                res = res .. parse_unicode_escape(hex)
                j = j + #hex
            else
                if not escape_chars[c] then
                    decode_error(str, j - 1, "invalid escape char '" .. c .. "' in string")
                end
                res = res .. escape_char_map_inv[c]
            end
            k = j + 1
        elseif x == 34 then
            res = res .. str:sub(k, j - 1)
            return res, j + 1
        end
        j = j + 1
    end
    decode_error(str, i, "expected closing quote for string")
end
local function parse_number(str, i)
    local x = next_char(str, i, delim_chars)
    local s = str:sub(i, x - 1)
    local n = tonumber(s)
    if not n then
        decode_error(str, i, "invalid number '" .. s .. "'")
    end
    return n, x
end
local function parse_literal(str, i)
    local x = next_char(str, i, delim_chars)
    local word = str:sub(i, x - 1)
    if not literals[word] then
        decode_error(str, i, "invalid literal '" .. word .. "'")
    end
    return literal_map[word], x
end
local function parse_array(str, i)
    local res = {}
    local n = 1
    i = i + 1
    while 1 do
        local x
        i = next_char(str, i, space_chars, true)
        if str:sub(i, i) == "]" then
            i = i + 1
            break
        end
        x, i = parse(str, i)
        res[n] = x
        n = n + 1
        i = next_char(str, i, space_chars, true)
        local chr = str:sub(i, i)
        i = i + 1
        if chr == "]" then break end
        if chr ~= "," then decode_error(str, i, "expected ']'或','") end
    end
    return res, i
end
local function parse_object(str, i)
    local res = {}
    i = i + 1
    while 1 do
        local key, val
        i = next_char(str, i, space_chars, true)
        if str:sub(i, i) == "}" then
            i = i + 1
            break
        end
        if str:sub(i, i) ~= '"' then
            decode_error(str, i, "expected string for key")
        end
        key, i = parse(str, i)
        i = next_char(str, i, space_chars, true)
        if str:sub(i, i) ~= ":" then
            decode_error(str, i, "expected ':' after key")
        end
        i = next_char(str, i + 1, space_chars, true)
        val, i = parse(str, i)
        res[key] = val
        i = next_char(str, i, space_chars, true)
        local chr = str:sub(i, i)
        i = i + 1
        if chr == "}" then break end
        if chr ~= "," then decode_error(str, i, "expected '}'或','") end
    end
    return res, i
end
local char_func_map = {
    ['"'] = parse_string,
    ["0"] = parse_number, ["1"] = parse_number, ["2"] = parse_number,
    ["3"] = parse_number, ["4"] = parse_number, ["5"] = parse_number,
    ["6"] = parse_number, ["7"] = parse_number, ["8"] = parse_number,
    ["9"] = parse_number, ["-"] = parse_number,
    ["t"] = parse_literal, ["f"] = parse_literal, ["n"] = parse_literal,
    ["["] = parse_array, ["{"] = parse_object,
}
parse = function(str, idx)
    local chr = str:sub(idx, idx)
    local f = char_func_map[chr]
    if f then
        return f(str, idx)
    end
    decode_error(str, idx, "unexpected character '" .. chr .. "'")
end
function json.decode(str)
    if type(str) ~= "string" then
        error("expected argument of type string, got " .. type(str))
    end
    local res, idx = parse(str, next_char(str, 1, space_chars, true))
    idx = next_char(str, idx, space_chars, true)
    if idx <= #str then
        decode_error(str, idx, "trailing garbage")
    end
    return res
end

-- 主执行流程
-- 增强随机种子：融合系统时间与运行时钟（纳秒级），并预热打散，
-- 降低 RSA PKCS#1 v1.5 填充所用 PRNG 的可预测性
math.randomseed(os.time() * 1000 + math.floor((os.clock and os.clock() or 0) * 1000))
local _seedWarm = {}
for _ = 1, 4 do _seedWarm[#_seedWarm + 1] = math.random() end
_seedWarm = nil
math.random()
if enhancedDomainCheck() then
    checkVersion()
    getNotice()
    getShop()
    local authResult, authMsg = main()
    if authResult == 1 then
        local success, err = pcall(developerMainScript)
        if not success then
            gg.alert("脚本执行出错：" .. tostring(err))
        end
    else
        if authMsg and authMsg ~= "用户取消登录" then
            gg.alert(authMsg .. "\n脚本停止运行")
        end
        os.exit(0)
    end
else
    os.exit(0)
end
