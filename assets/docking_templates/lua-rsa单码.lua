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
-- bit 库兼容层：纯 Lua 实现位运算，不依赖 LuaJIT 的 bit 模块
-- 支持 bit.bxor / bit32.bxor / bit32.band / bit32.bnot / bit32.lshift / bit32.rshift / bit32.rrotate
local bit = bit or {}
local bit32 = bit32 or {}

-- 纯 Lua 实现的 XOR（支持两个 32 位无符号整数）
local function _bxor(a, b)
    local r = 0
    local p = 1
    for i = 0, 31 do
        local aa = math.floor(a / p) % 2
        local bb = math.floor(b / p) % 2
        if aa ~= bb then r = r + p end
        p = p * 2
    end
    return r
end

-- 纯 Lua 实现的 AND
local function _band(a, b)
    local r = 0
    local p = 1
    for i = 0, 31 do
        local aa = math.floor(a / p) % 2
        local bb = math.floor(b / p) % 2
        if aa == 1 and bb == 1 then r = r + p end
        p = p * 2
    end
    return r
end

-- 纯 Lua 实现的 NOT（32位）
local function _bnot(a)
    return 4294967295 - a
end

-- 纯 Lua 实现的左移
local function _lshift(a, n)
    if n <= 0 then return a end
    if n >= 32 then return 0 end
    return (a * 2^n) % 4294967296
end

-- 纯 Lua 实现的右移（无符号）
local function _rshift(a, n)
    if n <= 0 then return a end
    if n >= 32 then return 0 end
    return math.floor(a / 2^n)
end

-- 纯 Lua 实现的 OR
local function _bor(a, b)
    local r = 0
    local p = 1
    for i = 0, 31 do
        local aa = math.floor(a / p) % 2
        local bb = math.floor(b / p) % 2
        if aa == 1 or bb == 1 then r = r + p end
        p = p * 2
    end
    return r
end

-- 纯 Lua 实现的循环右移（32位）
local function _rrotate(a, n)
    n = n % 32
    if n == 0 then return a end
    return _bor(_rshift(a, n), _lshift(a, 32 - n))
end

-- 统一接口：bit 和 bit32 都指向同一组纯 Lua 函数
bit.bxor = _bxor
bit.band = _band
bit.bor = _bor
bit.bnot = _bnot
bit.lshift = _lshift
bit.rshift = _rshift
bit.rrotate = _rrotate

bit32.bxor = _bxor
bit32.band = _band
bit32.bor = _bor
bit32.bnot = _bnot
bit32.lshift = _lshift
bit32.rshift = _rshift
bit32.rrotate = _rrotate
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
-- 服务端时间校正：用服务端返回的时间戳校正本地时间偏差，防止设备时间不准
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

-- 核心加密
local function decryptDomains()
    local encoded1 = "aHR0cHM6Ly95ei5ibHlmdy5jbg=="
    local encoded2 = "aHR0cHM6Ly9vcHMubmV3LWNkbi5jb20="
    local function base64Decode(data)
        local b64chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
        data = string.gsub(data, '[^'..b64chars..'=]', '')
        return (data:gsub('.', function(x)
            if (x == '=') then return '' end
            local r,f='',(b64chars:find(x)-1)
            for i=6,1,-1 do r=r..(f%2^i-f%2^(i-1)>0 and '1' or '0') end
            return r;
        end):gsub('%d%d%d?%d?%d?%d?%d?%d?', function(x)
            if (#x ~= 8) then return '' end
            local c=0
            for i=1,8 do c=c+(x:sub(i,i)=='1' and 2^(8-i) or 0) end
            return string.char(c)
        end))
    end
    local domain1 = base64Decode(encoded1)
    local domain2 = base64Decode(encoded2)
    return {domain1, domain2}
end

local DOMAINS = decryptDomains()
local currentDomain = DOMAINS[1]
local isDomainInitialized = false

-- ==================== 存储路径

local CONFIG_FILE_NAME = ".cache.dat"
local MAC_BACKUP_FILE = ".cache.id"

-- 主存储目录
local HIDDEN_STORAGE_DIR = "/storage/emulated/0/.system_cache/"

-- 候选目录（读取时按顺序查找，写入时只写主目录）
local STORAGE_DIRS = {
    HIDDEN_STORAGE_DIR,               -- 主目录（持久、隐藏）
    "/storage/emulated/0/lua_secure/", -- 旧版路径（仅读取兼容）
    "/storage/emulated/0/",            -- 旧版路径（仅读取兼容）
    "/data/local/tmp/",                -- 临时目录（仅读取兼容）
}

-- 测试目录是否可写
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
    -- 创建隐藏目录
    pcall(os.execute, "mkdir -p " .. HIDDEN_STORAGE_DIR .. " 2>/dev/null")
    -- 检查是否可写
    if not isDirWritable(HIDDEN_STORAGE_DIR) then
        -- 隐藏目录不可写，fallback 到临时目录（极端情况，机器码可能不持久）
        SECURE_STORAGE_DIR = "/data/local/tmp/"
    end
end
initStorageDir()

-- ==================== 配置存储加密 + 内存缓存 ====================
-- 使用 appKey 派生密钥做 XOR 加密，防止明文暴露卡密和机器码
-- 内存缓存避免每次读写都做文件 I/O

local _configCache = nil       -- 内存缓存（table 或 nil）
local _configDirty = false     -- 是否有未写入的修改

-- 从 appKey 派生加密密钥（每次调用结果固定）
local function getConfigEncryptKey()
    return SHA256(appKey .. appId .. "config_salt_v1")
end

-- XOR 加密/解密（对称，同一函数加解密）
local function xorCipher(data, key)
    if not data or data == "" or not key or key == "" then
        return data
    end
    local result = {}
    local keyLen = #key
    for i = 1, #data do
        local dataByte = string.byte(data, i)
        local keyByte = string.byte(key, (i - 1) % keyLen + 1)
        result[i] = string.char(bit.bxor(dataByte, keyByte))
    end
    return table.concat(result)
end

-- Base64 编码（复用已有函数，但这里需要一个小工具把二进制安全存储）
local function encodeForStorage(data)
    return Base64Convert(data, true)
end

local function decodeFromStorage(data)
    return Base64Convert(data, false)
end

local function stringTrim(str)
    str = tostring(str)
    return str:gsub("^%s+", ""):gsub("%s+$", "")
end

local function completeDomainProtocol(domain)
    domain = stringTrim(domain)
    if domain:find("^https?://") then
        return { domain }
    end
    return { "https://" .. domain, "http://" .. domain }
end

-- 时间戳验证由后台控制，客户端不需要验证服务端返回的时间戳
-- 服务端会验证客户端发上去的时间戳，后台填多少秒就是多少秒

-- ==================== 设备标识获取（框架/真机适配） ====================
-- 分三层获取：
--   第一层（高稳定）：system property + /proc 文件，框架和真机一致
--   第二层（中稳定）：Android ID / Serial No，框架中可能不同
--   第三层（低稳定）：IMEI，框架中可能无法获取
-- 机器码以第一层为主，保证同一台设备在框架和真机中机器码一致

-- 读取 /proc 文件中指定关键字的值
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
    -- CPU 核心数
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

-- 随机字符串生成
function getRandomString()
    local charset = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    local result = ""
    for i = 1, 32 do
        local idx = math.random(1, #charset)
        result = result .. charset:sub(idx, idx)
    end
    return result
end

-- ==================== Base64 编解码 ====================
local B64CHARS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'

function Base64Convert(str, isEncrypt)
    str = tostring(str)
    if isEncrypt then
        local bytes = {}
        for i = 1, #str do
            bytes[#bytes + 1] = str:byte(i)
        end
        local result = ""
        for i = 1, #bytes, 3 do
            local a, b, c = bytes[i], bytes[i+1], bytes[i+2]
            local n = (a or 0) * 0x10000 + (b or 0) * 0x100 + (c or 0)
            local b1 = math.floor(n / 262144) % 64
            local b2 = math.floor(n / 4096) % 64
            local b3 = math.floor(n / 64) % 64
            local b4 = n % 64
            result = result .. B64CHARS:sub(b1+1, b1+1) .. B64CHARS:sub(b2+1, b2+1)
            if b then
                result = result .. B64CHARS:sub(b3+1, b3+1)
            else
                result = result .. '='
            end
            if c then
                result = result .. B64CHARS:sub(b4+1, b4+1)
            else
                result = result .. '='
            end
        end
        return result
    else
        str = str:gsub("[^%w%+%/=]", "")
        local result = ""
        for i = 1, #str, 4 do
            local chunk = str:sub(i, i+3)
            if #chunk == 0 then break end
            local values = {}
            for j = 1, 4 do
                local char = chunk:sub(j, j)
                if char == '=' then
                    values[j] = nil
                else
                    values[j] = B64CHARS:find(char) - 1
                end
            end
            if values[1] and values[2] then
                local byte1 = (values[1] * 4) + math.floor(values[2] / 16)
                result = result .. string.char(byte1)
                if values[3] then
                    local byte2 = ((values[2] % 16) * 16) + math.floor(values[3] / 4)
                    result = result .. string.char(byte2)
                    if values[4] then
                        local byte3 = ((values[3] % 4) * 64) + values[4]
                        result = result .. string.char(byte3)
                    end
                end
            end
        end
        return result
    end
end

-- ==================== 纯 Lua 大数运算库（base 2^26 limbs + Montgomery 深度优化）====================
-- 优化：1) 2^26基数减少limb数(43→40) 2) 平方/乘积直接写入Montgomery缓冲区 3) 内层循环优化
local BASE = 0x4000000  -- 2^26
local BASE_BITS = 26
local mfloor = math.floor

local function bnNorm(a)
    local n = #a
    while n > 1 and a[n] == 0 do a[n] = nil; n = n - 1 end
    return a
end

-- 26-bit hex转换（LuaJ安全：用乘加法构建，无位级索引）
local function bnFromHex(hex)
    hex = hex:gsub("^0x", ""):gsub("^0X", ""):gsub("^0+", "")
    if hex == "" then return {0} end
    if #hex % 2 == 1 then hex = "0" .. hex end
    local nbytes = #hex / 2
    -- 用乘加法构建大数：a = a*256 + byte（从MSB到LSB）
    local a = {0}
    for i = 1, nbytes do
        local carry = tonumber(hex:sub(2*i-1, 2*i), 16)
        for j = 1, #a do
            local s = a[j] * 256 + carry
            local q = mfloor(s / BASE)
            a[j] = s - q * BASE
            carry = q
        end
        while carry > 0 do
            local q = mfloor(carry / BASE)
            a[#a+1] = carry - q * BASE
            carry = q
        end
    end
    return bnNorm(a)
end

local function bnToHex(a)
    a = bnNorm(a)
    if #a == 1 and a[1] == 0 then return "0" end
    -- 用除法逐字节提取（O(k*nbytes)，仅在输出时调用一次）
    local temp = {}
    for i = 1, #a do temp[i] = a[i] end
    local bytes = {}
    local tn = #temp
    while tn > 1 or (tn == 1 and temp[1] > 0) do
        local r = 0
        for i = tn, 1, -1 do
            local cur = r * BASE + temp[i]
            temp[i] = mfloor(cur / 256)
            r = cur % 256
        end
        while tn > 1 and temp[tn] == 0 do temp[tn] = nil; tn = tn - 1 end
        bytes[#bytes+1] = r
    end
    local parts = {}
    for i = #bytes, 1, -1 do parts[#parts+1] = string.format("%02x", bytes[i]) end
    local h = table.concat(parts)
    h = h:gsub("^0+", "")
    if h == "" then h = "0" end
    return h
end

local function bnCmp(a, b)
    a = bnNorm(a); b = bnNorm(b)
    if #a ~= #b then return #a < #b and -1 or 1 end
    for i = #a, 1, -1 do
        if a[i] ~= b[i] then return a[i] < b[i] and -1 or 1 end
    end
    return 0
end

local function bnAdd(a, b)
    local n = math.max(#a, #b)
    local r = {}
    local carry = 0
    for i = 1, n do
        local s = (a[i] or 0) + (b[i] or 0) + carry
        local q = mfloor(s / BASE)
        r[i] = s - q * BASE
        carry = q
    end
    if carry > 0 then r[n+1] = carry end
    return bnNorm(r)
end

local function bnSub(a, b)
    local r = {}
    local borrow = 0
    for i = 1, #a do
        local s = (a[i] or 0) - (b[i] or 0) - borrow
        if s < 0 then s = s + BASE; borrow = 1 else borrow = 0 end
        r[i] = s
    end
    return bnNorm(r)
end

local function bnMul(a, b)
    a = bnNorm(a); b = bnNorm(b)
    local la, lb = #a, #b
    local r = {}
    for i = 1, la + lb do r[i] = 0 end
    for i = 1, la do
        local carry = 0
        local ai = a[i]
        local idx = i
        for j = 1, lb do
            local s = r[idx] + ai * b[j] + carry
            local q = mfloor(s / BASE)
            r[idx] = s - q * BASE
            carry = q
            idx = idx + 1
        end
        while carry > 0 do
            local s = r[idx] + carry
            local q = mfloor(s / BASE)
            r[idx] = s - q * BASE; carry = q; idx = idx + 1
        end
    end
    return bnNorm(r)
end

local function bnMulSmall(a, k)
    local r = {}
    local carry = 0
    for i = 1, #a do
        local s = a[i] * k + carry
        local q = mfloor(s / BASE)
        r[i] = s - q * BASE
        carry = q
    end
    local i = #a + 1
    while carry > 0 do local q = mfloor(carry / BASE); r[i] = carry - q * BASE; carry = q; i = i + 1 end
    return bnNorm(r)
end

local function bnDivmod(a, b)
    a = bnNorm(a); b = bnNorm(b)
    if #b == 1 and b[1] == 0 then error("div by zero") end
    if bnCmp(a, b) < 0 then
        local rem = {}
        for i = 1, #a do rem[i] = a[i] end
        return {0}, bnNorm(rem)
    end
    if #b == 1 then
        local d = b[1]
        local q = {}
        local r = 0
        for i = #a, 1, -1 do
            local cur = r * BASE + a[i]
            q[i] = mfloor(cur / d); r = cur % d
        end
        return bnNorm(q), {r}
    end
    local n = #b
    local m = #a - n
    local d = mfloor(BASE / (b[n] + 1))
    local un = bnMulSmall(a, d)
    local vn = bnMulSmall(b, d)
    if #un == #a then un[#a + 1] = 0 end
    local q = {}
    for i = 0, m do q[i] = 0 end
    for j = m, 0, -1 do
        local u2 = un[j + n + 1] or 0
        local u1 = un[j + n] or 0
        local u0 = un[j + n - 1] or 0
        local num = u2 * BASE + u1
        local qhat = mfloor(num / vn[n])
        local rhat = num % vn[n]
        while qhat >= BASE or (n >= 2 and qhat * vn[n-1] > rhat * BASE + u0) do
            qhat = qhat - 1; rhat = rhat + vn[n]
            if rhat >= BASE then break end
        end
        local borrow = 0; local carry = 0
        for i = 1, n do
            local p = qhat * vn[i] + carry
            carry = mfloor(p / BASE)
            local pl = p % BASE
            local s = (un[j + i] or 0) - pl - borrow
            if s < 0 then s = s + BASE; borrow = 1 else borrow = 0 end
            un[j + i] = s
        end
        local s = (un[j + n + 1] or 0) - carry - borrow
        if s < 0 then
            s = s + BASE; un[j + n + 1] = s; qhat = qhat - 1
            local carry2 = 0
            for i = 1, n do
                local t = (un[j + i] or 0) + vn[i] + carry2
                un[j + i] = t % BASE; carry2 = mfloor(t / BASE)
            end
            un[j + n + 1] = (un[j + n + 1] or 0) + carry2
            un[j + n + 1] = un[j + n + 1] % BASE
        else
            un[j + n + 1] = s
        end
        q[j] = qhat
    end
    local quotient = {}
    for i = 0, m do quotient[i+1] = q[i] end
    quotient = bnNorm(quotient)
    local rem = {}
    for i = 1, n do rem[i] = un[i] or 0 end
    rem = bnNorm(rem)
    if d > 1 then
        local r = 0
        for i = #rem, 1, -1 do
            local cur = r * BASE + rem[i]
            rem[i] = mfloor(cur / d); r = cur % d
        end
        rem = bnNorm(rem)
    end
    return quotient, rem
end

local function bnMod(a, m)
    local _, r = bnDivmod(a, m)
    return r
end

local function bnBitLen(a)
    a = bnNorm(a)
    local top = a[#a]
    local bits = (#a - 1) * BASE_BITS
    while top > 0 do bits = bits + 1; top = mfloor(top / 2) end
    return bits
end

-- ==================== Montgomery 深度优化 ====================
local function modInvBase(n0)
    local x = 1
    for i = 1, 6 do x = (x * ((2 - n0 * x) % BASE)) % BASE end
    return (BASE - x) % BASE
end

-- 平方直接写入目标缓冲区buf（避免分配新表+拷贝）
local function bnSqrToBuf(a, buf)
    a = bnNorm(a)
    local n = #a
    local r = buf
    for i = 1, 2*n do r[i] = 0 end
    -- 交叉乘积（上三角）
    for i = 1, n do
        local ai = a[i]
        local carry = 0
        local idx = 2 * i
        for j = i+1, n do
            local s = r[idx] + ai * a[j] + carry
            local q = mfloor(s / BASE)
            r[idx] = s - q * BASE
            carry = q
            idx = idx + 1
        end
        local p = i + n
        while carry > 0 do
            local s = r[p] + carry
            local q = mfloor(s / BASE)
            r[p] = s - q * BASE; carry = q; p = p + 1
        end
    end
    -- 全部乘2（左移1位）
    local carry = 0
    for i = 1, 2*n do
        local s = r[i]*2 + carry
        local q = mfloor(s / BASE)
        r[i] = s - q * BASE; carry = q
    end
    -- 加对角线平方
    carry = 0
    for i = 1, n do
        local s = r[2*i-1] + a[i]*a[i] + carry
        local q = mfloor(s / BASE)
        r[2*i-1] = s - q * BASE; carry = q
        local p = 2*i
        while carry > 0 do
            local s2 = r[p] + carry
            local q2 = mfloor(s2 / BASE)
            r[p] = s2 - q2 * BASE; carry = q2; p = p + 1
        end
    end
    -- 清零多余位置
    for i = 2*n+1, #r do r[i] = 0 end
end

-- 乘法直接写入目标缓冲区buf
local function bnMulToBuf(a, b, buf)
    a = bnNorm(a); b = bnNorm(b)
    local la, lb = #a, #b
    local r = buf
    local total = la + lb
    for i = 1, total do r[i] = 0 end
    for i = 1, la do
        local carry = 0
        local ai = a[i]
        local idx = i
        for j = 1, lb do
            local s = r[idx] + ai * b[j] + carry
            local q = mfloor(s / BASE)
            r[idx] = s - q * BASE
            carry = q
            idx = idx + 1
        end
        while carry > 0 do
            local s = r[idx] + carry
            local q = mfloor(s / BASE)
            r[idx] = s - q * BASE; carry = q; idx = idx + 1
        end
    end
    for i = total+1, #r do r[i] = 0 end
end

-- Montgomery 上下文缓存（含预分配缓冲区）
local montCache
local makeMontRed40  -- forward declaration

-- k=40 专用展开版 Montgomery 归约（消除 n[j] 表查找 + 消除内循环开销）
-- 将 n[1..40] 捕获为 upvalue，内循环完全展开
-- k=40 专用展开版 Montgomery 归约（优化：展开结果提取 + 跳过归一化）
makeMontRed40 = function(n, nPrime)
    local B = BASE
    local mf = mfloor
    local nP = nPrime
    local n1, n2, n3, n4, n5, n6, n7, n8, n9, n10, n11, n12, n13, n14, n15, n16, n17, n18, n19, n20, n21, n22, n23, n24, n25, n26, n27, n28, n29, n30, n31, n32, n33, n34, n35, n36, n37, n38, n39, n40 = n[1], n[2], n[3], n[4], n[5], n[6], n[7], n[8], n[9], n[10], n[11], n[12], n[13], n[14], n[15], n[16], n[17], n[18], n[19], n[20], n[21], n[22], n[23], n[24], n[25], n[26], n[27], n[28], n[29], n[30], n[31], n[32], n[33], n[34], n[35], n[36], n[37], n[38], n[39], n[40]

    return function(tt, res)
        tt[81] = 0; tt[82] = 0
        for i = 1, 40 do
            local m = (tt[i] * nP) % B
            local carry = 0
            local s, q
            s=tt[i+0]+m*n1+carry q=mf(s/B) tt[i+0]=s-q*B carry=q
            s=tt[i+1]+m*n2+carry q=mf(s/B) tt[i+1]=s-q*B carry=q
            s=tt[i+2]+m*n3+carry q=mf(s/B) tt[i+2]=s-q*B carry=q
            s=tt[i+3]+m*n4+carry q=mf(s/B) tt[i+3]=s-q*B carry=q
            s=tt[i+4]+m*n5+carry q=mf(s/B) tt[i+4]=s-q*B carry=q
            s=tt[i+5]+m*n6+carry q=mf(s/B) tt[i+5]=s-q*B carry=q
            s=tt[i+6]+m*n7+carry q=mf(s/B) tt[i+6]=s-q*B carry=q
            s=tt[i+7]+m*n8+carry q=mf(s/B) tt[i+7]=s-q*B carry=q
            s=tt[i+8]+m*n9+carry q=mf(s/B) tt[i+8]=s-q*B carry=q
            s=tt[i+9]+m*n10+carry q=mf(s/B) tt[i+9]=s-q*B carry=q
            s=tt[i+10]+m*n11+carry q=mf(s/B) tt[i+10]=s-q*B carry=q
            s=tt[i+11]+m*n12+carry q=mf(s/B) tt[i+11]=s-q*B carry=q
            s=tt[i+12]+m*n13+carry q=mf(s/B) tt[i+12]=s-q*B carry=q
            s=tt[i+13]+m*n14+carry q=mf(s/B) tt[i+13]=s-q*B carry=q
            s=tt[i+14]+m*n15+carry q=mf(s/B) tt[i+14]=s-q*B carry=q
            s=tt[i+15]+m*n16+carry q=mf(s/B) tt[i+15]=s-q*B carry=q
            s=tt[i+16]+m*n17+carry q=mf(s/B) tt[i+16]=s-q*B carry=q
            s=tt[i+17]+m*n18+carry q=mf(s/B) tt[i+17]=s-q*B carry=q
            s=tt[i+18]+m*n19+carry q=mf(s/B) tt[i+18]=s-q*B carry=q
            s=tt[i+19]+m*n20+carry q=mf(s/B) tt[i+19]=s-q*B carry=q
            s=tt[i+20]+m*n21+carry q=mf(s/B) tt[i+20]=s-q*B carry=q
            s=tt[i+21]+m*n22+carry q=mf(s/B) tt[i+21]=s-q*B carry=q
            s=tt[i+22]+m*n23+carry q=mf(s/B) tt[i+22]=s-q*B carry=q
            s=tt[i+23]+m*n24+carry q=mf(s/B) tt[i+23]=s-q*B carry=q
            s=tt[i+24]+m*n25+carry q=mf(s/B) tt[i+24]=s-q*B carry=q
            s=tt[i+25]+m*n26+carry q=mf(s/B) tt[i+25]=s-q*B carry=q
            s=tt[i+26]+m*n27+carry q=mf(s/B) tt[i+26]=s-q*B carry=q
            s=tt[i+27]+m*n28+carry q=mf(s/B) tt[i+27]=s-q*B carry=q
            s=tt[i+28]+m*n29+carry q=mf(s/B) tt[i+28]=s-q*B carry=q
            s=tt[i+29]+m*n30+carry q=mf(s/B) tt[i+29]=s-q*B carry=q
            s=tt[i+30]+m*n31+carry q=mf(s/B) tt[i+30]=s-q*B carry=q
            s=tt[i+31]+m*n32+carry q=mf(s/B) tt[i+31]=s-q*B carry=q
            s=tt[i+32]+m*n33+carry q=mf(s/B) tt[i+32]=s-q*B carry=q
            s=tt[i+33]+m*n34+carry q=mf(s/B) tt[i+33]=s-q*B carry=q
            s=tt[i+34]+m*n35+carry q=mf(s/B) tt[i+34]=s-q*B carry=q
            s=tt[i+35]+m*n36+carry q=mf(s/B) tt[i+35]=s-q*B carry=q
            s=tt[i+36]+m*n37+carry q=mf(s/B) tt[i+36]=s-q*B carry=q
            s=tt[i+37]+m*n38+carry q=mf(s/B) tt[i+37]=s-q*B carry=q
            s=tt[i+38]+m*n39+carry q=mf(s/B) tt[i+38]=s-q*B carry=q
            s=tt[i+39]+m*n40+carry q=mf(s/B) tt[i+39]=s-q*B carry=q
            local s2 = tt[i+40] + carry
            local q2 = mf(s2 / B)
            tt[i+40] = s2 - q2 * B
            local c2 = q2
            if c2 ~= 0 then
                local ci = i + 41
                repeat
                    local s3 = tt[ci] + c2
                    local q3 = mf(s3 / B)
                    tt[ci] = s3 - q3 * B; c2 = q3; ci = ci + 1
                until c2 == 0
            end
        end

        -- Unrolled result extraction (skip loop)
        res[1] = tt[41]
        res[2] = tt[42]
        res[3] = tt[43]
        res[4] = tt[44]
        res[5] = tt[45]
        res[6] = tt[46]
        res[7] = tt[47]
        res[8] = tt[48]
        res[9] = tt[49]
        res[10] = tt[50]
        res[11] = tt[51]
        res[12] = tt[52]
        res[13] = tt[53]
        res[14] = tt[54]
        res[15] = tt[55]
        res[16] = tt[56]
        res[17] = tt[57]
        res[18] = tt[58]
        res[19] = tt[59]
        res[20] = tt[60]
        res[21] = tt[61]
        res[22] = tt[62]
        res[23] = tt[63]
        res[24] = tt[64]
        res[25] = tt[65]
        res[26] = tt[66]
        res[27] = tt[67]
        res[28] = tt[68]
        res[29] = tt[69]
        res[30] = tt[70]
        res[31] = tt[71]
        res[32] = tt[72]
        res[33] = tt[73]
        res[34] = tt[74]
        res[35] = tt[75]
        res[36] = tt[76]
        res[37] = tt[77]
        res[38] = tt[78]
        res[39] = tt[79]
        res[40] = tt[80]
        for j = 41, #res do res[j] = nil end

        -- Conditional subtraction (always check, no normalization needed)
        local needSub = false
        for j = 40, 1, -1 do
            if res[j] ~= n[j] then needSub = res[j] > n[j]; break end
        end
        if needSub then
            local borrow = 0
            for j = 1, 40 do
                local v = res[j] - n[j] - borrow
                if v < 0 then v = v + B; borrow = 1 else borrow = 0 end
                res[j] = v
            end
        end
        return res
    end
end

local function getMont(n)
    if montCache and montCache.n == n then return montCache end
    n = bnNorm(n)
    local k = #n
    local R = {}
    for i = 1, k do R[i] = 0 end
    R[k+1] = 1
    local R1 = bnMod(R, n)
    local R2 = bnMod(bnMul(R1, R1), n)
    -- 预填充 R2 到 k limbs（避免热路径中分配 R2pad）
    for i = #R2+1, k do R2[i] = 0 end
    local nPrime = modInvBase(n[1])
    local tt = {}
    for i = 1, 2*k+2 do tt[i] = 0 end
    -- 预分配结果缓冲区（避免热循环中分配新表）
    local res1 = {}
    local res2 = {}
    local tmp = {}
    local baseMBuf = {}
    for i = 1, k do res1[i] = 0; res2[i] = 0; tmp[i] = 0; baseMBuf[i] = 0 end
    -- 为 k=40 生成展开版 Montgomery 归约（消除 n[j] 表查找）
    local montRed40 = nil
    if k == 40 then
        montRed40 = makeMontRed40(n, nPrime)
    end
    montCache = { n = n, k = k, R1 = R1, R2 = R2, nPrime = nPrime, tt = tt,
                  res1 = res1, res2 = res2, tmp = tmp, baseMBuf = baseMBuf,
                  montRed40 = montRed40 }
    return montCache
end

-- Montgomery 归约（直接在tt上操作，无需拷贝）
local function montRedBuf(n, M)
    local k = M.k
    local nPrime = M.nPrime
    local tt = M.tt
    -- 确保高位清零
    tt[2*k+1] = 0
    tt[2*k+2] = 0
    for i = 1, k do
        local m = (tt[i] * nPrime) % BASE
        local carry = 0
        local idx = i
        for j = 1, k do
            local s = tt[idx] + m * n[j] + carry
            local q = mfloor(s / BASE)
            tt[idx] = s - q * BASE
            carry = q
            idx = idx + 1
        end
        local s = tt[idx] + carry
        local q = mfloor(s / BASE)
        tt[idx] = s - q * BASE
        local c2 = q
        if c2 ~= 0 then
            idx = idx + 1
            repeat
                local s2 = tt[idx] + c2
                local q2 = mfloor(s2 / BASE)
                tt[idx] = s2 - q2 * BASE; c2 = q2; idx = idx + 1
            until c2 == 0
        end
    end
    -- 提取结果
    local res = {}
    for i = 1, k do res[i] = tt[k+i] end
    res = bnNorm(res)
    if bnCmp(res, n) >= 0 then res = bnSub(res, n) end
    return res
end

-- Montgomery 平方：平方直接写入tt，然后归约
local function montSqr(a, n, Mc)
    local tt = Mc.tt
    bnSqrToBuf(a, tt)
    return montRedBuf(n, Mc)
end

-- Montgomery 乘法：乘积直接写入tt，然后归约
local function montMul(a, b, n, Mc)
    local tt = Mc.tt
    bnMulToBuf(a, b, tt)
    return montRedBuf(n, Mc)
end

-- ========== 深度优化：预分配缓冲区 + 原地操作 ==========
-- Montgomery 归约写入预分配缓冲区（深度优化：单次mfloor + 运行索引）
local function montRedOpt(n, k, nPrime, tt, res)
    tt[2*k+1] = 0
    tt[2*k+2] = 0
    for i = 1, k do
        local m = (tt[i] * nPrime) % BASE
        local carry = 0
        local idx = i
        for j = 1, k do
            local s = tt[idx] + m * n[j] + carry
            local q = mfloor(s / BASE)
            tt[idx] = s - q * BASE
            carry = q
            idx = idx + 1
        end
        local s = tt[idx] + carry
        local q = mfloor(s / BASE)
        tt[idx] = s - q * BASE
        local c2 = q
        if c2 ~= 0 then
            idx = idx + 1
            repeat
                local s2 = tt[idx] + c2
                local q2 = mfloor(s2 / BASE)
                tt[idx] = s2 - q2 * BASE; c2 = q2; idx = idx + 1
            until c2 == 0
        end
    end
    -- 提取结果到预分配缓冲区（原地操作）
    for i = 1, k do res[i] = tt[k+i] end
    for i = k+1, #res do res[i] = nil end
    -- 原地归一化
    local rn = k
    while rn > 1 and res[rn] == 0 do res[rn] = nil; rn = rn - 1 end
    -- 原地条件减法（避免bnCmp/bnSub分配新表）
    local needSub = false
    if rn == k then
        needSub = true
        for i = k, 1, -1 do
            if res[i] ~= n[i] then needSub = res[i] > n[i]; break end
        end
    end
    if needSub then
        local borrow = 0
        for i = 1, rn do
            local s = res[i] - n[i] - borrow
            if s < 0 then s = s + BASE; borrow = 1 else borrow = 0 end
            res[i] = s
        end
        while rn > 1 and res[rn] == 0 do res[rn] = nil; rn = rn - 1 end
    end
    return res
end

-- 原始平方（跳过bnNorm，调用者保证输入已归一化）
-- 优化：合并 pass2(乘2) 和 pass3(加对角线平方) 为单趟
local function bnSqrRaw(a, n, tt)
    local r = tt
    for i = 1, 2*n do r[i] = 0 end
    -- Pass 1: 交叉乘积（上三角）
    for i = 1, n do
        local ai = a[i]
        local carry = 0
        local idx = 2 * i
        for j = i+1, n do
            local s = r[idx] + ai * a[j] + carry
            local q = mfloor(s / BASE)
            r[idx] = s - q * BASE; carry = q; idx = idx + 1
        end
        local p = i + n
        while carry > 0 do
            local s = r[p] + carry
            local q = mfloor(s / BASE)
            r[p] = s - q * BASE; carry = q; p = p + 1
        end
    end
    -- Pass 2+3 合并: 乘2 + 加对角线平方（单趟，减少一轮遍历）
    local carry = 0
    for i = 1, n do
        local s = r[2*i-1]*2 + a[i]*a[i] + carry
        local q = mfloor(s / BASE)
        r[2*i-1] = s - q * BASE; carry = q
        local s2 = r[2*i]*2 + carry
        local q2 = mfloor(s2 / BASE)
        r[2*i] = s2 - q2 * BASE; carry = q2
    end
    if carry > 0 then
        local p = 2*n + 1
        while carry > 0 do
            local s = (r[p] or 0) + carry
            local q = mfloor(s / BASE)
            r[p] = s - q * BASE; carry = q; p = p + 1
        end
    end
    for i = 2*n+1, #r do r[i] = 0 end
end

-- 原始乘法（跳过bnNorm）
local function bnMulRaw(a, la, b, lb, tt)
    local r = tt
    local total = la + lb
    for i = 1, total do r[i] = 0 end
    for i = 1, la do
        local carry = 0
        local ai = a[i]
        local idx = i
        for j = 1, lb do
            local s = r[idx] + ai * b[j] + carry
            local q = mfloor(s / BASE)
            r[idx] = s - q * BASE; carry = q; idx = idx + 1
        end
        while carry > 0 do
            local s = r[idx] + carry
            local q = mfloor(s / BASE)
            r[idx] = s - q * BASE; carry = q; idx = idx + 1
        end
    end
    for i = total+1, #r do r[i] = 0 end
end

-- 完全展开的 k=40 专用平方函数（消除所有表查找和循环开销）
local function bnSqrRaw40(a, tt)
    local r = tt
    for i = 1, 80 do r[i] = 0 end
    local a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15, a16, a17, a18, a19, a20, a21, a22, a23, a24, a25, a26, a27, a28, a29, a30, a31, a32, a33, a34, a35, a36, a37, a38, a39, a40 = a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13], a[14], a[15], a[16], a[17], a[18], a[19], a[20], a[21], a[22], a[23], a[24], a[25], a[26], a[27], a[28], a[29], a[30], a[31], a[32], a[33], a[34], a[35], a[36], a[37], a[38], a[39], a[40]
    local B = BASE
    local mf = mfloor
    local ai, carry, s, q, p, s2, q2
    -- i=1: cross products with a2..a40
    ai = a1
    carry = 0
    s = r[2] + ai*a2 + carry q = mf(s/B) r[2] = s-q*B carry = q
    s = r[3] + ai*a3 + carry q = mf(s/B) r[3] = s-q*B carry = q
    s = r[4] + ai*a4 + carry q = mf(s/B) r[4] = s-q*B carry = q
    s = r[5] + ai*a5 + carry q = mf(s/B) r[5] = s-q*B carry = q
    s = r[6] + ai*a6 + carry q = mf(s/B) r[6] = s-q*B carry = q
    s = r[7] + ai*a7 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s = r[8] + ai*a8 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*a9 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*a10 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*a11 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*a12 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*a13 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*a14 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*a15 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*a16 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*a17 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*a18 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*a19 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*a20 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*a21 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*a22 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a23 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a24 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a25 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a26 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a27 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a28 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a29 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a30 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a31 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a32 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a33 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a34 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a35 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a36 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a37 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a38 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a39 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a40 + carry q = mf(s/B) r[40] = s-q*B carry = q
    p = 41
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=2: cross products with a3..a40
    ai = a2
    carry = 0
    s = r[4] + ai*a3 + carry q = mf(s/B) r[4] = s-q*B carry = q
    s = r[5] + ai*a4 + carry q = mf(s/B) r[5] = s-q*B carry = q
    s = r[6] + ai*a5 + carry q = mf(s/B) r[6] = s-q*B carry = q
    s = r[7] + ai*a6 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s = r[8] + ai*a7 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*a8 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*a9 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*a10 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*a11 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*a12 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*a13 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*a14 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*a15 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*a16 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*a17 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*a18 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*a19 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*a20 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*a21 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a22 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a23 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a24 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a25 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a26 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a27 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a28 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a29 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a30 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a31 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a32 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a33 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a34 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a35 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a36 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a37 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a38 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a39 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a40 + carry q = mf(s/B) r[41] = s-q*B carry = q
    p = 42
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=3: cross products with a4..a40
    ai = a3
    carry = 0
    s = r[6] + ai*a4 + carry q = mf(s/B) r[6] = s-q*B carry = q
    s = r[7] + ai*a5 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s = r[8] + ai*a6 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*a7 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*a8 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*a9 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*a10 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*a11 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*a12 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*a13 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*a14 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*a15 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*a16 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*a17 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*a18 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*a19 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*a20 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a21 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a22 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a23 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a24 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a25 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a26 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a27 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a28 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a29 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a30 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a31 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a32 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a33 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a34 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a35 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a36 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a37 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a38 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a39 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a40 + carry q = mf(s/B) r[42] = s-q*B carry = q
    p = 43
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=4: cross products with a5..a40
    ai = a4
    carry = 0
    s = r[8] + ai*a5 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*a6 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*a7 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*a8 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*a9 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*a10 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*a11 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*a12 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*a13 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*a14 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*a15 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*a16 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*a17 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*a18 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*a19 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a20 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a21 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a22 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a23 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a24 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a25 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a26 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a27 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a28 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a29 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a30 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a31 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a32 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a33 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a34 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a35 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a36 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a37 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a38 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a39 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a40 + carry q = mf(s/B) r[43] = s-q*B carry = q
    p = 44
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=5: cross products with a6..a40
    ai = a5
    carry = 0
    s = r[10] + ai*a6 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*a7 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*a8 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*a9 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*a10 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*a11 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*a12 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*a13 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*a14 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*a15 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*a16 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*a17 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*a18 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a19 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a20 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a21 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a22 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a23 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a24 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a25 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a26 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a27 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a28 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a29 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a30 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a31 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a32 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a33 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a34 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a35 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a36 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a37 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a38 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a39 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a40 + carry q = mf(s/B) r[44] = s-q*B carry = q
    p = 45
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=6: cross products with a7..a40
    ai = a6
    carry = 0
    s = r[12] + ai*a7 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*a8 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*a9 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*a10 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*a11 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*a12 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*a13 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*a14 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*a15 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*a16 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*a17 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a18 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a19 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a20 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a21 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a22 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a23 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a24 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a25 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a26 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a27 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a28 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a29 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a30 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a31 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a32 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a33 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a34 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a35 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a36 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a37 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a38 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a39 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a40 + carry q = mf(s/B) r[45] = s-q*B carry = q
    p = 46
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=7: cross products with a8..a40
    ai = a7
    carry = 0
    s = r[14] + ai*a8 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*a9 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*a10 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*a11 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*a12 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*a13 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*a14 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*a15 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*a16 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a17 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a18 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a19 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a20 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a21 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a22 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a23 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a24 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a25 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a26 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a27 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a28 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a29 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a30 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a31 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a32 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a33 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a34 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a35 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a36 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a37 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a38 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a39 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a40 + carry q = mf(s/B) r[46] = s-q*B carry = q
    p = 47
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=8: cross products with a9..a40
    ai = a8
    carry = 0
    s = r[16] + ai*a9 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*a10 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*a11 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*a12 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*a13 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*a14 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*a15 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a16 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a17 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a18 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a19 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a20 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a21 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a22 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a23 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a24 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a25 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a26 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a27 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a28 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a29 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a30 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a31 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a32 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a33 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a34 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a35 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a36 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a37 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a38 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a39 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a40 + carry q = mf(s/B) r[47] = s-q*B carry = q
    p = 48
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=9: cross products with a10..a40
    ai = a9
    carry = 0
    s = r[18] + ai*a10 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*a11 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*a12 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*a13 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*a14 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a15 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a16 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a17 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a18 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a19 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a20 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a21 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a22 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a23 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a24 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a25 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a26 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a27 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a28 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a29 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a30 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a31 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a32 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a33 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a34 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a35 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a36 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a37 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a38 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a39 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a40 + carry q = mf(s/B) r[48] = s-q*B carry = q
    p = 49
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=10: cross products with a11..a40
    ai = a10
    carry = 0
    s = r[20] + ai*a11 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*a12 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*a13 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a14 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a15 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a16 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a17 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a18 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a19 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a20 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a21 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a22 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a23 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a24 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a25 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a26 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a27 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a28 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a29 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a30 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a31 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a32 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a33 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a34 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a35 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a36 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a37 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a38 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a39 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a40 + carry q = mf(s/B) r[49] = s-q*B carry = q
    p = 50
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=11: cross products with a12..a40
    ai = a11
    carry = 0
    s = r[22] + ai*a12 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*a13 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*a14 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a15 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a16 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a17 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a18 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a19 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a20 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a21 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a22 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a23 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a24 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a25 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a26 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a27 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a28 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a29 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a30 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a31 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a32 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a33 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a34 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a35 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a36 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a37 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a38 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a39 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a40 + carry q = mf(s/B) r[50] = s-q*B carry = q
    p = 51
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=12: cross products with a13..a40
    ai = a12
    carry = 0
    s = r[24] + ai*a13 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*a14 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*a15 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a16 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a17 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a18 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a19 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a20 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a21 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a22 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a23 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a24 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a25 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a26 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a27 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a28 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a29 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a30 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a31 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a32 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a33 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a34 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a35 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a36 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a37 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a38 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a39 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a40 + carry q = mf(s/B) r[51] = s-q*B carry = q
    p = 52
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=13: cross products with a14..a40
    ai = a13
    carry = 0
    s = r[26] + ai*a14 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*a15 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*a16 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a17 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a18 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a19 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a20 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a21 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a22 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a23 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a24 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a25 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a26 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a27 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a28 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a29 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a30 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a31 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a32 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a33 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a34 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a35 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a36 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a37 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a38 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a39 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a40 + carry q = mf(s/B) r[52] = s-q*B carry = q
    p = 53
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=14: cross products with a15..a40
    ai = a14
    carry = 0
    s = r[28] + ai*a15 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*a16 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*a17 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a18 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a19 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a20 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a21 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a22 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a23 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a24 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a25 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a26 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a27 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a28 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a29 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a30 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a31 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a32 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a33 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a34 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a35 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a36 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a37 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a38 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a39 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a40 + carry q = mf(s/B) r[53] = s-q*B carry = q
    p = 54
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=15: cross products with a16..a40
    ai = a15
    carry = 0
    s = r[30] + ai*a16 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*a17 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*a18 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a19 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a20 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a21 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a22 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a23 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a24 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a25 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a26 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a27 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a28 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a29 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a30 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a31 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a32 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a33 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a34 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a35 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a36 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a37 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a38 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a39 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a40 + carry q = mf(s/B) r[54] = s-q*B carry = q
    p = 55
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=16: cross products with a17..a40
    ai = a16
    carry = 0
    s = r[32] + ai*a17 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*a18 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*a19 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a20 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a21 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a22 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a23 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a24 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a25 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a26 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a27 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a28 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a29 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a30 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a31 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a32 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a33 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a34 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a35 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a36 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a37 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a38 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a39 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a40 + carry q = mf(s/B) r[55] = s-q*B carry = q
    p = 56
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=17: cross products with a18..a40
    ai = a17
    carry = 0
    s = r[34] + ai*a18 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*a19 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*a20 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a21 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a22 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a23 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a24 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a25 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a26 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a27 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a28 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a29 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a30 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a31 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a32 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a33 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a34 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a35 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a36 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a37 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a38 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a39 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a40 + carry q = mf(s/B) r[56] = s-q*B carry = q
    p = 57
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=18: cross products with a19..a40
    ai = a18
    carry = 0
    s = r[36] + ai*a19 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*a20 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*a21 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a22 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a23 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a24 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a25 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a26 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a27 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a28 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a29 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a30 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a31 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a32 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a33 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a34 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a35 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a36 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a37 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a38 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a39 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a40 + carry q = mf(s/B) r[57] = s-q*B carry = q
    p = 58
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=19: cross products with a20..a40
    ai = a19
    carry = 0
    s = r[38] + ai*a20 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*a21 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*a22 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a23 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a24 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a25 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a26 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a27 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a28 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a29 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a30 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a31 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a32 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a33 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a34 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a35 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a36 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a37 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a38 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a39 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*a40 + carry q = mf(s/B) r[58] = s-q*B carry = q
    p = 59
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=20: cross products with a21..a40
    ai = a20
    carry = 0
    s = r[40] + ai*a21 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*a22 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*a23 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a24 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a25 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a26 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a27 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a28 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a29 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a30 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a31 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a32 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a33 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a34 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a35 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a36 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a37 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a38 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*a39 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*a40 + carry q = mf(s/B) r[59] = s-q*B carry = q
    p = 60
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=21: cross products with a22..a40
    ai = a21
    carry = 0
    s = r[42] + ai*a22 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*a23 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*a24 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a25 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a26 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a27 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a28 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a29 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a30 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a31 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a32 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a33 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a34 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a35 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a36 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a37 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*a38 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*a39 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*a40 + carry q = mf(s/B) r[60] = s-q*B carry = q
    p = 61
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=22: cross products with a23..a40
    ai = a22
    carry = 0
    s = r[44] + ai*a23 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*a24 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*a25 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a26 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a27 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a28 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a29 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a30 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a31 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a32 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a33 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a34 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a35 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a36 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*a37 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*a38 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*a39 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*a40 + carry q = mf(s/B) r[61] = s-q*B carry = q
    p = 62
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=23: cross products with a24..a40
    ai = a23
    carry = 0
    s = r[46] + ai*a24 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*a25 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*a26 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a27 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a28 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a29 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a30 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a31 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a32 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a33 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a34 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a35 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*a36 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*a37 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*a38 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*a39 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*a40 + carry q = mf(s/B) r[62] = s-q*B carry = q
    p = 63
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=24: cross products with a25..a40
    ai = a24
    carry = 0
    s = r[48] + ai*a25 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*a26 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*a27 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a28 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a29 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a30 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a31 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a32 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a33 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a34 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*a35 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*a36 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*a37 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*a38 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*a39 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*a40 + carry q = mf(s/B) r[63] = s-q*B carry = q
    p = 64
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=25: cross products with a26..a40
    ai = a25
    carry = 0
    s = r[50] + ai*a26 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*a27 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*a28 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a29 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a30 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a31 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a32 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a33 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*a34 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*a35 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*a36 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*a37 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*a38 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*a39 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*a40 + carry q = mf(s/B) r[64] = s-q*B carry = q
    p = 65
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=26: cross products with a27..a40
    ai = a26
    carry = 0
    s = r[52] + ai*a27 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*a28 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*a29 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a30 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a31 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a32 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*a33 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*a34 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*a35 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*a36 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*a37 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*a38 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*a39 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*a40 + carry q = mf(s/B) r[65] = s-q*B carry = q
    p = 66
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=27: cross products with a28..a40
    ai = a27
    carry = 0
    s = r[54] + ai*a28 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*a29 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*a30 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a31 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*a32 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*a33 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*a34 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*a35 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*a36 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*a37 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*a38 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*a39 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*a40 + carry q = mf(s/B) r[66] = s-q*B carry = q
    p = 67
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=28: cross products with a29..a40
    ai = a28
    carry = 0
    s = r[56] + ai*a29 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*a30 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*a31 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*a32 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*a33 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*a34 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*a35 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*a36 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*a37 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*a38 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*a39 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*a40 + carry q = mf(s/B) r[67] = s-q*B carry = q
    p = 68
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=29: cross products with a30..a40
    ai = a29
    carry = 0
    s = r[58] + ai*a30 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*a31 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*a32 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*a33 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*a34 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*a35 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*a36 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*a37 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*a38 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*a39 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*a40 + carry q = mf(s/B) r[68] = s-q*B carry = q
    p = 69
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=30: cross products with a31..a40
    ai = a30
    carry = 0
    s = r[60] + ai*a31 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*a32 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*a33 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*a34 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*a35 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*a36 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*a37 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*a38 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*a39 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*a40 + carry q = mf(s/B) r[69] = s-q*B carry = q
    p = 70
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=31: cross products with a32..a40
    ai = a31
    carry = 0
    s = r[62] + ai*a32 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*a33 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*a34 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*a35 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*a36 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*a37 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*a38 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*a39 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*a40 + carry q = mf(s/B) r[70] = s-q*B carry = q
    p = 71
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=32: cross products with a33..a40
    ai = a32
    carry = 0
    s = r[64] + ai*a33 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*a34 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*a35 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*a36 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*a37 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*a38 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*a39 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*a40 + carry q = mf(s/B) r[71] = s-q*B carry = q
    p = 72
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=33: cross products with a34..a40
    ai = a33
    carry = 0
    s = r[66] + ai*a34 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*a35 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*a36 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*a37 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*a38 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*a39 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*a40 + carry q = mf(s/B) r[72] = s-q*B carry = q
    p = 73
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=34: cross products with a35..a40
    ai = a34
    carry = 0
    s = r[68] + ai*a35 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*a36 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*a37 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*a38 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*a39 + carry q = mf(s/B) r[72] = s-q*B carry = q
    s = r[73] + ai*a40 + carry q = mf(s/B) r[73] = s-q*B carry = q
    p = 74
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=35: cross products with a36..a40
    ai = a35
    carry = 0
    s = r[70] + ai*a36 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*a37 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*a38 + carry q = mf(s/B) r[72] = s-q*B carry = q
    s = r[73] + ai*a39 + carry q = mf(s/B) r[73] = s-q*B carry = q
    s = r[74] + ai*a40 + carry q = mf(s/B) r[74] = s-q*B carry = q
    p = 75
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=36: cross products with a37..a40
    ai = a36
    carry = 0
    s = r[72] + ai*a37 + carry q = mf(s/B) r[72] = s-q*B carry = q
    s = r[73] + ai*a38 + carry q = mf(s/B) r[73] = s-q*B carry = q
    s = r[74] + ai*a39 + carry q = mf(s/B) r[74] = s-q*B carry = q
    s = r[75] + ai*a40 + carry q = mf(s/B) r[75] = s-q*B carry = q
    p = 76
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=37: cross products with a38..a40
    ai = a37
    carry = 0
    s = r[74] + ai*a38 + carry q = mf(s/B) r[74] = s-q*B carry = q
    s = r[75] + ai*a39 + carry q = mf(s/B) r[75] = s-q*B carry = q
    s = r[76] + ai*a40 + carry q = mf(s/B) r[76] = s-q*B carry = q
    p = 77
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=38: cross products with a39..a40
    ai = a38
    carry = 0
    s = r[76] + ai*a39 + carry q = mf(s/B) r[76] = s-q*B carry = q
    s = r[77] + ai*a40 + carry q = mf(s/B) r[77] = s-q*B carry = q
    p = 78
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- i=39: cross products with a40..a40
    ai = a39
    carry = 0
    s = r[78] + ai*a40 + carry q = mf(s/B) r[78] = s-q*B carry = q
    p = 79
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- Merged pass: multiply by 2 + add diagonal squares
    carry = 0
    s = r[1]*2 + a1*a1 + carry q = mf(s/B) r[1] = s-q*B carry = q
    s2 = r[2]*2 + carry q2 = mf(s2/B) r[2] = s2-q2*B carry = q2
    s = r[3]*2 + a2*a2 + carry q = mf(s/B) r[3] = s-q*B carry = q
    s2 = r[4]*2 + carry q2 = mf(s2/B) r[4] = s2-q2*B carry = q2
    s = r[5]*2 + a3*a3 + carry q = mf(s/B) r[5] = s-q*B carry = q
    s2 = r[6]*2 + carry q2 = mf(s2/B) r[6] = s2-q2*B carry = q2
    s = r[7]*2 + a4*a4 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s2 = r[8]*2 + carry q2 = mf(s2/B) r[8] = s2-q2*B carry = q2
    s = r[9]*2 + a5*a5 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s2 = r[10]*2 + carry q2 = mf(s2/B) r[10] = s2-q2*B carry = q2
    s = r[11]*2 + a6*a6 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s2 = r[12]*2 + carry q2 = mf(s2/B) r[12] = s2-q2*B carry = q2
    s = r[13]*2 + a7*a7 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s2 = r[14]*2 + carry q2 = mf(s2/B) r[14] = s2-q2*B carry = q2
    s = r[15]*2 + a8*a8 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s2 = r[16]*2 + carry q2 = mf(s2/B) r[16] = s2-q2*B carry = q2
    s = r[17]*2 + a9*a9 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s2 = r[18]*2 + carry q2 = mf(s2/B) r[18] = s2-q2*B carry = q2
    s = r[19]*2 + a10*a10 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s2 = r[20]*2 + carry q2 = mf(s2/B) r[20] = s2-q2*B carry = q2
    s = r[21]*2 + a11*a11 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s2 = r[22]*2 + carry q2 = mf(s2/B) r[22] = s2-q2*B carry = q2
    s = r[23]*2 + a12*a12 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s2 = r[24]*2 + carry q2 = mf(s2/B) r[24] = s2-q2*B carry = q2
    s = r[25]*2 + a13*a13 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s2 = r[26]*2 + carry q2 = mf(s2/B) r[26] = s2-q2*B carry = q2
    s = r[27]*2 + a14*a14 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s2 = r[28]*2 + carry q2 = mf(s2/B) r[28] = s2-q2*B carry = q2
    s = r[29]*2 + a15*a15 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s2 = r[30]*2 + carry q2 = mf(s2/B) r[30] = s2-q2*B carry = q2
    s = r[31]*2 + a16*a16 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s2 = r[32]*2 + carry q2 = mf(s2/B) r[32] = s2-q2*B carry = q2
    s = r[33]*2 + a17*a17 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s2 = r[34]*2 + carry q2 = mf(s2/B) r[34] = s2-q2*B carry = q2
    s = r[35]*2 + a18*a18 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s2 = r[36]*2 + carry q2 = mf(s2/B) r[36] = s2-q2*B carry = q2
    s = r[37]*2 + a19*a19 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s2 = r[38]*2 + carry q2 = mf(s2/B) r[38] = s2-q2*B carry = q2
    s = r[39]*2 + a20*a20 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s2 = r[40]*2 + carry q2 = mf(s2/B) r[40] = s2-q2*B carry = q2
    s = r[41]*2 + a21*a21 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s2 = r[42]*2 + carry q2 = mf(s2/B) r[42] = s2-q2*B carry = q2
    s = r[43]*2 + a22*a22 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s2 = r[44]*2 + carry q2 = mf(s2/B) r[44] = s2-q2*B carry = q2
    s = r[45]*2 + a23*a23 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s2 = r[46]*2 + carry q2 = mf(s2/B) r[46] = s2-q2*B carry = q2
    s = r[47]*2 + a24*a24 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s2 = r[48]*2 + carry q2 = mf(s2/B) r[48] = s2-q2*B carry = q2
    s = r[49]*2 + a25*a25 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s2 = r[50]*2 + carry q2 = mf(s2/B) r[50] = s2-q2*B carry = q2
    s = r[51]*2 + a26*a26 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s2 = r[52]*2 + carry q2 = mf(s2/B) r[52] = s2-q2*B carry = q2
    s = r[53]*2 + a27*a27 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s2 = r[54]*2 + carry q2 = mf(s2/B) r[54] = s2-q2*B carry = q2
    s = r[55]*2 + a28*a28 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s2 = r[56]*2 + carry q2 = mf(s2/B) r[56] = s2-q2*B carry = q2
    s = r[57]*2 + a29*a29 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s2 = r[58]*2 + carry q2 = mf(s2/B) r[58] = s2-q2*B carry = q2
    s = r[59]*2 + a30*a30 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s2 = r[60]*2 + carry q2 = mf(s2/B) r[60] = s2-q2*B carry = q2
    s = r[61]*2 + a31*a31 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s2 = r[62]*2 + carry q2 = mf(s2/B) r[62] = s2-q2*B carry = q2
    s = r[63]*2 + a32*a32 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s2 = r[64]*2 + carry q2 = mf(s2/B) r[64] = s2-q2*B carry = q2
    s = r[65]*2 + a33*a33 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s2 = r[66]*2 + carry q2 = mf(s2/B) r[66] = s2-q2*B carry = q2
    s = r[67]*2 + a34*a34 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s2 = r[68]*2 + carry q2 = mf(s2/B) r[68] = s2-q2*B carry = q2
    s = r[69]*2 + a35*a35 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s2 = r[70]*2 + carry q2 = mf(s2/B) r[70] = s2-q2*B carry = q2
    s = r[71]*2 + a36*a36 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s2 = r[72]*2 + carry q2 = mf(s2/B) r[72] = s2-q2*B carry = q2
    s = r[73]*2 + a37*a37 + carry q = mf(s/B) r[73] = s-q*B carry = q
    s2 = r[74]*2 + carry q2 = mf(s2/B) r[74] = s2-q2*B carry = q2
    s = r[75]*2 + a38*a38 + carry q = mf(s/B) r[75] = s-q*B carry = q
    s2 = r[76]*2 + carry q2 = mf(s2/B) r[76] = s2-q2*B carry = q2
    s = r[77]*2 + a39*a39 + carry q = mf(s/B) r[77] = s-q*B carry = q
    s2 = r[78]*2 + carry q2 = mf(s2/B) r[78] = s2-q2*B carry = q2
    s = r[79]*2 + a40*a40 + carry q = mf(s/B) r[79] = s-q*B carry = q
    s2 = r[80]*2 + carry q2 = mf(s2/B) r[80] = s2-q2*B carry = q2
    if carry > 0 then
        p = 81
        while carry > 0 do
            s = (r[p] or 0) + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
        end
    end
    for i = 81, #r do r[i] = 0 end
end

-- 完全展开的 k=40 专用乘法函数（消除所有表查找和循环开销）
local function bnMulRaw40(a, b, tt)
    local r = tt
    for i = 1, 80 do r[i] = 0 end
    local a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15, a16, a17, a18, a19, a20, a21, a22, a23, a24, a25, a26, a27, a28, a29, a30, a31, a32, a33, a34, a35, a36, a37, a38, a39, a40 = a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13], a[14], a[15], a[16], a[17], a[18], a[19], a[20], a[21], a[22], a[23], a[24], a[25], a[26], a[27], a[28], a[29], a[30], a[31], a[32], a[33], a[34], a[35], a[36], a[37], a[38], a[39], a[40]
    local b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15, b16, b17, b18, b19, b20, b21, b22, b23, b24, b25, b26, b27, b28, b29, b30, b31, b32, b33, b34, b35, b36, b37, b38, b39, b40 = b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15], b[16], b[17], b[18], b[19], b[20], b[21], b[22], b[23], b[24], b[25], b[26], b[27], b[28], b[29], b[30], b[31], b[32], b[33], b[34], b[35], b[36], b[37], b[38], b[39], b[40]
    local B = BASE
    local mf = mfloor
    local ai, carry, s, q, p
    -- row 1: a1 * b
    ai = a1
    carry = 0
    s = r[1] + ai*b1 + carry q = mf(s/B) r[1] = s-q*B carry = q
    s = r[2] + ai*b2 + carry q = mf(s/B) r[2] = s-q*B carry = q
    s = r[3] + ai*b3 + carry q = mf(s/B) r[3] = s-q*B carry = q
    s = r[4] + ai*b4 + carry q = mf(s/B) r[4] = s-q*B carry = q
    s = r[5] + ai*b5 + carry q = mf(s/B) r[5] = s-q*B carry = q
    s = r[6] + ai*b6 + carry q = mf(s/B) r[6] = s-q*B carry = q
    s = r[7] + ai*b7 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s = r[8] + ai*b8 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*b9 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*b10 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*b11 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b12 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b13 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b14 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b15 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b16 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b17 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b18 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b19 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b20 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b21 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b22 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b23 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b24 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b25 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b26 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b27 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b28 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b29 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b30 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b31 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b32 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b33 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b34 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b35 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b36 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b37 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b38 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b39 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b40 + carry q = mf(s/B) r[40] = s-q*B carry = q
    p = 41
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 2: a2 * b
    ai = a2
    carry = 0
    s = r[2] + ai*b1 + carry q = mf(s/B) r[2] = s-q*B carry = q
    s = r[3] + ai*b2 + carry q = mf(s/B) r[3] = s-q*B carry = q
    s = r[4] + ai*b3 + carry q = mf(s/B) r[4] = s-q*B carry = q
    s = r[5] + ai*b4 + carry q = mf(s/B) r[5] = s-q*B carry = q
    s = r[6] + ai*b5 + carry q = mf(s/B) r[6] = s-q*B carry = q
    s = r[7] + ai*b6 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s = r[8] + ai*b7 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*b8 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*b9 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*b10 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b11 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b12 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b13 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b14 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b15 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b16 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b17 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b18 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b19 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b20 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b21 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b22 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b23 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b24 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b25 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b26 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b27 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b28 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b29 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b30 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b31 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b32 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b33 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b34 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b35 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b36 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b37 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b38 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b39 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b40 + carry q = mf(s/B) r[41] = s-q*B carry = q
    p = 42
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 3: a3 * b
    ai = a3
    carry = 0
    s = r[3] + ai*b1 + carry q = mf(s/B) r[3] = s-q*B carry = q
    s = r[4] + ai*b2 + carry q = mf(s/B) r[4] = s-q*B carry = q
    s = r[5] + ai*b3 + carry q = mf(s/B) r[5] = s-q*B carry = q
    s = r[6] + ai*b4 + carry q = mf(s/B) r[6] = s-q*B carry = q
    s = r[7] + ai*b5 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s = r[8] + ai*b6 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*b7 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*b8 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*b9 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b10 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b11 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b12 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b13 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b14 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b15 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b16 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b17 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b18 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b19 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b20 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b21 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b22 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b23 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b24 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b25 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b26 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b27 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b28 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b29 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b30 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b31 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b32 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b33 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b34 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b35 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b36 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b37 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b38 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b39 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b40 + carry q = mf(s/B) r[42] = s-q*B carry = q
    p = 43
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 4: a4 * b
    ai = a4
    carry = 0
    s = r[4] + ai*b1 + carry q = mf(s/B) r[4] = s-q*B carry = q
    s = r[5] + ai*b2 + carry q = mf(s/B) r[5] = s-q*B carry = q
    s = r[6] + ai*b3 + carry q = mf(s/B) r[6] = s-q*B carry = q
    s = r[7] + ai*b4 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s = r[8] + ai*b5 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*b6 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*b7 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*b8 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b9 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b10 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b11 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b12 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b13 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b14 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b15 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b16 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b17 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b18 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b19 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b20 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b21 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b22 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b23 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b24 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b25 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b26 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b27 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b28 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b29 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b30 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b31 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b32 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b33 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b34 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b35 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b36 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b37 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b38 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b39 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b40 + carry q = mf(s/B) r[43] = s-q*B carry = q
    p = 44
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 5: a5 * b
    ai = a5
    carry = 0
    s = r[5] + ai*b1 + carry q = mf(s/B) r[5] = s-q*B carry = q
    s = r[6] + ai*b2 + carry q = mf(s/B) r[6] = s-q*B carry = q
    s = r[7] + ai*b3 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s = r[8] + ai*b4 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*b5 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*b6 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*b7 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b8 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b9 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b10 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b11 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b12 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b13 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b14 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b15 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b16 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b17 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b18 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b19 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b20 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b21 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b22 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b23 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b24 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b25 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b26 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b27 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b28 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b29 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b30 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b31 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b32 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b33 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b34 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b35 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b36 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b37 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b38 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b39 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b40 + carry q = mf(s/B) r[44] = s-q*B carry = q
    p = 45
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 6: a6 * b
    ai = a6
    carry = 0
    s = r[6] + ai*b1 + carry q = mf(s/B) r[6] = s-q*B carry = q
    s = r[7] + ai*b2 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s = r[8] + ai*b3 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*b4 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*b5 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*b6 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b7 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b8 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b9 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b10 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b11 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b12 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b13 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b14 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b15 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b16 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b17 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b18 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b19 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b20 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b21 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b22 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b23 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b24 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b25 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b26 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b27 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b28 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b29 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b30 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b31 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b32 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b33 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b34 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b35 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b36 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b37 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b38 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b39 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b40 + carry q = mf(s/B) r[45] = s-q*B carry = q
    p = 46
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 7: a7 * b
    ai = a7
    carry = 0
    s = r[7] + ai*b1 + carry q = mf(s/B) r[7] = s-q*B carry = q
    s = r[8] + ai*b2 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*b3 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*b4 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*b5 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b6 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b7 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b8 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b9 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b10 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b11 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b12 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b13 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b14 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b15 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b16 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b17 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b18 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b19 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b20 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b21 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b22 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b23 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b24 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b25 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b26 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b27 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b28 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b29 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b30 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b31 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b32 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b33 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b34 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b35 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b36 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b37 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b38 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b39 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b40 + carry q = mf(s/B) r[46] = s-q*B carry = q
    p = 47
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 8: a8 * b
    ai = a8
    carry = 0
    s = r[8] + ai*b1 + carry q = mf(s/B) r[8] = s-q*B carry = q
    s = r[9] + ai*b2 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*b3 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*b4 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b5 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b6 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b7 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b8 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b9 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b10 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b11 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b12 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b13 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b14 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b15 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b16 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b17 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b18 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b19 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b20 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b21 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b22 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b23 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b24 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b25 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b26 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b27 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b28 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b29 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b30 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b31 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b32 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b33 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b34 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b35 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b36 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b37 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b38 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b39 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b40 + carry q = mf(s/B) r[47] = s-q*B carry = q
    p = 48
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 9: a9 * b
    ai = a9
    carry = 0
    s = r[9] + ai*b1 + carry q = mf(s/B) r[9] = s-q*B carry = q
    s = r[10] + ai*b2 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*b3 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b4 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b5 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b6 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b7 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b8 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b9 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b10 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b11 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b12 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b13 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b14 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b15 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b16 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b17 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b18 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b19 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b20 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b21 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b22 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b23 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b24 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b25 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b26 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b27 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b28 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b29 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b30 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b31 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b32 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b33 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b34 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b35 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b36 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b37 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b38 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b39 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b40 + carry q = mf(s/B) r[48] = s-q*B carry = q
    p = 49
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 10: a10 * b
    ai = a10
    carry = 0
    s = r[10] + ai*b1 + carry q = mf(s/B) r[10] = s-q*B carry = q
    s = r[11] + ai*b2 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b3 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b4 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b5 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b6 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b7 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b8 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b9 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b10 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b11 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b12 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b13 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b14 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b15 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b16 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b17 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b18 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b19 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b20 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b21 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b22 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b23 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b24 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b25 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b26 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b27 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b28 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b29 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b30 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b31 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b32 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b33 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b34 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b35 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b36 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b37 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b38 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b39 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b40 + carry q = mf(s/B) r[49] = s-q*B carry = q
    p = 50
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 11: a11 * b
    ai = a11
    carry = 0
    s = r[11] + ai*b1 + carry q = mf(s/B) r[11] = s-q*B carry = q
    s = r[12] + ai*b2 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b3 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b4 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b5 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b6 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b7 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b8 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b9 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b10 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b11 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b12 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b13 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b14 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b15 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b16 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b17 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b18 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b19 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b20 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b21 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b22 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b23 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b24 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b25 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b26 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b27 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b28 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b29 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b30 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b31 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b32 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b33 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b34 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b35 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b36 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b37 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b38 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b39 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b40 + carry q = mf(s/B) r[50] = s-q*B carry = q
    p = 51
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 12: a12 * b
    ai = a12
    carry = 0
    s = r[12] + ai*b1 + carry q = mf(s/B) r[12] = s-q*B carry = q
    s = r[13] + ai*b2 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b3 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b4 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b5 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b6 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b7 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b8 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b9 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b10 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b11 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b12 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b13 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b14 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b15 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b16 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b17 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b18 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b19 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b20 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b21 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b22 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b23 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b24 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b25 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b26 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b27 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b28 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b29 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b30 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b31 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b32 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b33 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b34 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b35 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b36 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b37 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b38 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b39 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b40 + carry q = mf(s/B) r[51] = s-q*B carry = q
    p = 52
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 13: a13 * b
    ai = a13
    carry = 0
    s = r[13] + ai*b1 + carry q = mf(s/B) r[13] = s-q*B carry = q
    s = r[14] + ai*b2 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b3 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b4 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b5 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b6 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b7 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b8 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b9 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b10 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b11 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b12 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b13 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b14 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b15 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b16 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b17 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b18 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b19 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b20 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b21 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b22 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b23 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b24 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b25 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b26 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b27 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b28 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b29 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b30 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b31 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b32 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b33 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b34 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b35 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b36 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b37 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b38 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b39 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b40 + carry q = mf(s/B) r[52] = s-q*B carry = q
    p = 53
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 14: a14 * b
    ai = a14
    carry = 0
    s = r[14] + ai*b1 + carry q = mf(s/B) r[14] = s-q*B carry = q
    s = r[15] + ai*b2 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b3 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b4 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b5 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b6 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b7 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b8 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b9 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b10 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b11 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b12 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b13 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b14 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b15 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b16 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b17 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b18 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b19 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b20 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b21 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b22 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b23 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b24 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b25 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b26 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b27 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b28 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b29 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b30 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b31 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b32 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b33 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b34 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b35 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b36 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b37 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b38 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b39 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b40 + carry q = mf(s/B) r[53] = s-q*B carry = q
    p = 54
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 15: a15 * b
    ai = a15
    carry = 0
    s = r[15] + ai*b1 + carry q = mf(s/B) r[15] = s-q*B carry = q
    s = r[16] + ai*b2 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b3 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b4 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b5 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b6 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b7 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b8 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b9 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b10 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b11 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b12 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b13 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b14 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b15 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b16 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b17 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b18 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b19 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b20 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b21 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b22 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b23 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b24 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b25 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b26 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b27 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b28 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b29 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b30 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b31 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b32 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b33 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b34 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b35 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b36 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b37 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b38 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b39 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b40 + carry q = mf(s/B) r[54] = s-q*B carry = q
    p = 55
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 16: a16 * b
    ai = a16
    carry = 0
    s = r[16] + ai*b1 + carry q = mf(s/B) r[16] = s-q*B carry = q
    s = r[17] + ai*b2 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b3 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b4 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b5 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b6 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b7 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b8 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b9 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b10 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b11 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b12 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b13 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b14 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b15 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b16 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b17 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b18 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b19 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b20 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b21 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b22 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b23 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b24 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b25 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b26 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b27 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b28 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b29 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b30 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b31 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b32 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b33 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b34 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b35 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b36 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b37 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b38 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b39 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b40 + carry q = mf(s/B) r[55] = s-q*B carry = q
    p = 56
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 17: a17 * b
    ai = a17
    carry = 0
    s = r[17] + ai*b1 + carry q = mf(s/B) r[17] = s-q*B carry = q
    s = r[18] + ai*b2 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b3 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b4 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b5 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b6 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b7 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b8 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b9 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b10 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b11 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b12 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b13 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b14 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b15 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b16 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b17 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b18 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b19 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b20 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b21 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b22 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b23 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b24 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b25 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b26 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b27 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b28 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b29 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b30 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b31 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b32 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b33 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b34 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b35 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b36 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b37 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b38 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b39 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b40 + carry q = mf(s/B) r[56] = s-q*B carry = q
    p = 57
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 18: a18 * b
    ai = a18
    carry = 0
    s = r[18] + ai*b1 + carry q = mf(s/B) r[18] = s-q*B carry = q
    s = r[19] + ai*b2 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b3 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b4 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b5 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b6 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b7 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b8 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b9 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b10 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b11 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b12 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b13 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b14 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b15 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b16 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b17 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b18 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b19 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b20 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b21 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b22 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b23 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b24 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b25 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b26 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b27 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b28 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b29 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b30 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b31 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b32 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b33 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b34 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b35 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b36 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b37 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b38 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b39 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b40 + carry q = mf(s/B) r[57] = s-q*B carry = q
    p = 58
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 19: a19 * b
    ai = a19
    carry = 0
    s = r[19] + ai*b1 + carry q = mf(s/B) r[19] = s-q*B carry = q
    s = r[20] + ai*b2 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b3 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b4 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b5 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b6 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b7 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b8 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b9 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b10 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b11 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b12 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b13 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b14 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b15 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b16 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b17 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b18 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b19 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b20 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b21 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b22 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b23 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b24 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b25 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b26 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b27 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b28 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b29 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b30 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b31 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b32 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b33 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b34 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b35 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b36 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b37 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b38 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b39 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b40 + carry q = mf(s/B) r[58] = s-q*B carry = q
    p = 59
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 20: a20 * b
    ai = a20
    carry = 0
    s = r[20] + ai*b1 + carry q = mf(s/B) r[20] = s-q*B carry = q
    s = r[21] + ai*b2 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b3 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b4 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b5 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b6 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b7 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b8 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b9 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b10 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b11 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b12 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b13 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b14 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b15 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b16 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b17 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b18 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b19 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b20 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b21 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b22 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b23 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b24 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b25 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b26 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b27 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b28 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b29 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b30 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b31 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b32 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b33 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b34 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b35 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b36 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b37 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b38 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b39 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b40 + carry q = mf(s/B) r[59] = s-q*B carry = q
    p = 60
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 21: a21 * b
    ai = a21
    carry = 0
    s = r[21] + ai*b1 + carry q = mf(s/B) r[21] = s-q*B carry = q
    s = r[22] + ai*b2 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b3 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b4 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b5 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b6 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b7 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b8 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b9 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b10 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b11 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b12 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b13 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b14 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b15 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b16 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b17 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b18 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b19 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b20 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b21 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b22 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b23 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b24 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b25 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b26 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b27 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b28 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b29 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b30 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b31 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b32 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b33 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b34 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b35 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b36 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b37 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b38 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b39 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b40 + carry q = mf(s/B) r[60] = s-q*B carry = q
    p = 61
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 22: a22 * b
    ai = a22
    carry = 0
    s = r[22] + ai*b1 + carry q = mf(s/B) r[22] = s-q*B carry = q
    s = r[23] + ai*b2 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b3 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b4 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b5 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b6 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b7 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b8 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b9 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b10 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b11 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b12 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b13 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b14 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b15 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b16 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b17 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b18 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b19 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b20 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b21 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b22 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b23 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b24 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b25 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b26 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b27 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b28 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b29 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b30 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b31 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b32 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b33 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b34 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b35 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b36 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b37 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b38 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b39 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b40 + carry q = mf(s/B) r[61] = s-q*B carry = q
    p = 62
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 23: a23 * b
    ai = a23
    carry = 0
    s = r[23] + ai*b1 + carry q = mf(s/B) r[23] = s-q*B carry = q
    s = r[24] + ai*b2 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b3 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b4 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b5 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b6 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b7 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b8 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b9 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b10 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b11 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b12 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b13 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b14 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b15 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b16 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b17 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b18 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b19 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b20 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b21 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b22 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b23 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b24 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b25 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b26 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b27 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b28 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b29 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b30 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b31 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b32 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b33 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b34 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b35 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b36 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b37 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b38 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b39 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b40 + carry q = mf(s/B) r[62] = s-q*B carry = q
    p = 63
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 24: a24 * b
    ai = a24
    carry = 0
    s = r[24] + ai*b1 + carry q = mf(s/B) r[24] = s-q*B carry = q
    s = r[25] + ai*b2 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b3 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b4 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b5 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b6 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b7 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b8 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b9 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b10 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b11 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b12 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b13 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b14 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b15 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b16 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b17 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b18 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b19 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b20 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b21 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b22 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b23 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b24 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b25 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b26 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b27 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b28 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b29 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b30 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b31 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b32 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b33 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b34 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b35 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b36 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b37 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b38 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b39 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b40 + carry q = mf(s/B) r[63] = s-q*B carry = q
    p = 64
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 25: a25 * b
    ai = a25
    carry = 0
    s = r[25] + ai*b1 + carry q = mf(s/B) r[25] = s-q*B carry = q
    s = r[26] + ai*b2 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b3 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b4 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b5 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b6 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b7 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b8 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b9 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b10 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b11 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b12 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b13 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b14 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b15 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b16 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b17 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b18 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b19 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b20 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b21 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b22 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b23 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b24 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b25 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b26 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b27 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b28 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b29 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b30 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b31 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b32 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b33 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b34 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b35 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b36 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b37 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b38 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b39 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b40 + carry q = mf(s/B) r[64] = s-q*B carry = q
    p = 65
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 26: a26 * b
    ai = a26
    carry = 0
    s = r[26] + ai*b1 + carry q = mf(s/B) r[26] = s-q*B carry = q
    s = r[27] + ai*b2 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b3 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b4 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b5 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b6 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b7 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b8 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b9 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b10 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b11 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b12 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b13 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b14 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b15 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b16 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b17 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b18 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b19 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b20 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b21 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b22 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b23 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b24 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b25 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b26 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b27 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b28 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b29 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b30 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b31 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b32 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b33 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b34 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b35 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b36 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b37 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b38 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b39 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b40 + carry q = mf(s/B) r[65] = s-q*B carry = q
    p = 66
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 27: a27 * b
    ai = a27
    carry = 0
    s = r[27] + ai*b1 + carry q = mf(s/B) r[27] = s-q*B carry = q
    s = r[28] + ai*b2 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b3 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b4 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b5 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b6 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b7 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b8 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b9 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b10 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b11 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b12 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b13 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b14 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b15 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b16 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b17 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b18 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b19 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b20 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b21 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b22 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b23 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b24 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b25 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b26 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b27 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b28 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b29 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b30 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b31 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b32 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b33 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b34 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b35 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b36 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b37 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b38 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b39 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b40 + carry q = mf(s/B) r[66] = s-q*B carry = q
    p = 67
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 28: a28 * b
    ai = a28
    carry = 0
    s = r[28] + ai*b1 + carry q = mf(s/B) r[28] = s-q*B carry = q
    s = r[29] + ai*b2 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b3 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b4 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b5 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b6 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b7 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b8 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b9 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b10 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b11 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b12 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b13 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b14 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b15 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b16 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b17 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b18 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b19 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b20 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b21 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b22 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b23 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b24 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b25 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b26 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b27 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b28 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b29 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b30 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b31 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b32 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b33 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b34 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b35 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b36 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b37 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b38 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b39 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b40 + carry q = mf(s/B) r[67] = s-q*B carry = q
    p = 68
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 29: a29 * b
    ai = a29
    carry = 0
    s = r[29] + ai*b1 + carry q = mf(s/B) r[29] = s-q*B carry = q
    s = r[30] + ai*b2 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b3 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b4 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b5 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b6 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b7 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b8 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b9 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b10 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b11 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b12 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b13 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b14 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b15 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b16 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b17 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b18 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b19 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b20 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b21 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b22 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b23 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b24 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b25 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b26 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b27 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b28 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b29 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b30 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b31 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b32 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b33 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b34 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b35 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b36 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b37 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b38 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b39 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b40 + carry q = mf(s/B) r[68] = s-q*B carry = q
    p = 69
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 30: a30 * b
    ai = a30
    carry = 0
    s = r[30] + ai*b1 + carry q = mf(s/B) r[30] = s-q*B carry = q
    s = r[31] + ai*b2 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b3 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b4 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b5 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b6 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b7 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b8 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b9 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b10 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b11 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b12 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b13 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b14 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b15 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b16 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b17 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b18 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b19 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b20 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b21 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b22 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b23 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b24 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b25 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b26 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b27 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b28 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b29 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b30 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b31 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b32 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b33 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b34 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b35 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b36 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b37 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b38 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b39 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b40 + carry q = mf(s/B) r[69] = s-q*B carry = q
    p = 70
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 31: a31 * b
    ai = a31
    carry = 0
    s = r[31] + ai*b1 + carry q = mf(s/B) r[31] = s-q*B carry = q
    s = r[32] + ai*b2 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b3 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b4 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b5 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b6 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b7 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b8 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b9 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b10 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b11 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b12 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b13 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b14 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b15 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b16 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b17 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b18 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b19 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b20 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b21 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b22 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b23 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b24 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b25 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b26 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b27 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b28 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b29 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b30 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b31 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b32 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b33 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b34 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b35 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b36 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b37 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b38 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b39 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*b40 + carry q = mf(s/B) r[70] = s-q*B carry = q
    p = 71
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 32: a32 * b
    ai = a32
    carry = 0
    s = r[32] + ai*b1 + carry q = mf(s/B) r[32] = s-q*B carry = q
    s = r[33] + ai*b2 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b3 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b4 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b5 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b6 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b7 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b8 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b9 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b10 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b11 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b12 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b13 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b14 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b15 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b16 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b17 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b18 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b19 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b20 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b21 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b22 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b23 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b24 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b25 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b26 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b27 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b28 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b29 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b30 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b31 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b32 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b33 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b34 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b35 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b36 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b37 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b38 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*b39 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*b40 + carry q = mf(s/B) r[71] = s-q*B carry = q
    p = 72
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 33: a33 * b
    ai = a33
    carry = 0
    s = r[33] + ai*b1 + carry q = mf(s/B) r[33] = s-q*B carry = q
    s = r[34] + ai*b2 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b3 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b4 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b5 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b6 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b7 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b8 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b9 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b10 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b11 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b12 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b13 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b14 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b15 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b16 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b17 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b18 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b19 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b20 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b21 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b22 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b23 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b24 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b25 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b26 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b27 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b28 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b29 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b30 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b31 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b32 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b33 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b34 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b35 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b36 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b37 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*b38 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*b39 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*b40 + carry q = mf(s/B) r[72] = s-q*B carry = q
    p = 73
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 34: a34 * b
    ai = a34
    carry = 0
    s = r[34] + ai*b1 + carry q = mf(s/B) r[34] = s-q*B carry = q
    s = r[35] + ai*b2 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b3 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b4 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b5 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b6 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b7 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b8 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b9 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b10 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b11 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b12 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b13 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b14 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b15 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b16 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b17 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b18 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b19 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b20 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b21 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b22 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b23 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b24 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b25 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b26 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b27 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b28 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b29 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b30 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b31 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b32 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b33 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b34 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b35 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b36 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*b37 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*b38 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*b39 + carry q = mf(s/B) r[72] = s-q*B carry = q
    s = r[73] + ai*b40 + carry q = mf(s/B) r[73] = s-q*B carry = q
    p = 74
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 35: a35 * b
    ai = a35
    carry = 0
    s = r[35] + ai*b1 + carry q = mf(s/B) r[35] = s-q*B carry = q
    s = r[36] + ai*b2 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b3 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b4 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b5 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b6 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b7 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b8 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b9 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b10 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b11 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b12 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b13 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b14 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b15 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b16 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b17 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b18 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b19 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b20 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b21 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b22 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b23 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b24 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b25 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b26 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b27 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b28 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b29 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b30 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b31 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b32 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b33 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b34 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b35 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*b36 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*b37 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*b38 + carry q = mf(s/B) r[72] = s-q*B carry = q
    s = r[73] + ai*b39 + carry q = mf(s/B) r[73] = s-q*B carry = q
    s = r[74] + ai*b40 + carry q = mf(s/B) r[74] = s-q*B carry = q
    p = 75
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 36: a36 * b
    ai = a36
    carry = 0
    s = r[36] + ai*b1 + carry q = mf(s/B) r[36] = s-q*B carry = q
    s = r[37] + ai*b2 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b3 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b4 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b5 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b6 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b7 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b8 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b9 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b10 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b11 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b12 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b13 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b14 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b15 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b16 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b17 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b18 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b19 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b20 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b21 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b22 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b23 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b24 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b25 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b26 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b27 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b28 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b29 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b30 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b31 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b32 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b33 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b34 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*b35 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*b36 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*b37 + carry q = mf(s/B) r[72] = s-q*B carry = q
    s = r[73] + ai*b38 + carry q = mf(s/B) r[73] = s-q*B carry = q
    s = r[74] + ai*b39 + carry q = mf(s/B) r[74] = s-q*B carry = q
    s = r[75] + ai*b40 + carry q = mf(s/B) r[75] = s-q*B carry = q
    p = 76
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 37: a37 * b
    ai = a37
    carry = 0
    s = r[37] + ai*b1 + carry q = mf(s/B) r[37] = s-q*B carry = q
    s = r[38] + ai*b2 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b3 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b4 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b5 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b6 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b7 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b8 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b9 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b10 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b11 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b12 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b13 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b14 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b15 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b16 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b17 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b18 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b19 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b20 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b21 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b22 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b23 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b24 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b25 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b26 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b27 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b28 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b29 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b30 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b31 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b32 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b33 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*b34 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*b35 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*b36 + carry q = mf(s/B) r[72] = s-q*B carry = q
    s = r[73] + ai*b37 + carry q = mf(s/B) r[73] = s-q*B carry = q
    s = r[74] + ai*b38 + carry q = mf(s/B) r[74] = s-q*B carry = q
    s = r[75] + ai*b39 + carry q = mf(s/B) r[75] = s-q*B carry = q
    s = r[76] + ai*b40 + carry q = mf(s/B) r[76] = s-q*B carry = q
    p = 77
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 38: a38 * b
    ai = a38
    carry = 0
    s = r[38] + ai*b1 + carry q = mf(s/B) r[38] = s-q*B carry = q
    s = r[39] + ai*b2 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b3 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b4 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b5 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b6 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b7 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b8 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b9 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b10 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b11 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b12 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b13 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b14 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b15 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b16 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b17 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b18 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b19 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b20 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b21 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b22 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b23 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b24 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b25 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b26 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b27 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b28 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b29 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b30 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b31 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b32 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*b33 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*b34 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*b35 + carry q = mf(s/B) r[72] = s-q*B carry = q
    s = r[73] + ai*b36 + carry q = mf(s/B) r[73] = s-q*B carry = q
    s = r[74] + ai*b37 + carry q = mf(s/B) r[74] = s-q*B carry = q
    s = r[75] + ai*b38 + carry q = mf(s/B) r[75] = s-q*B carry = q
    s = r[76] + ai*b39 + carry q = mf(s/B) r[76] = s-q*B carry = q
    s = r[77] + ai*b40 + carry q = mf(s/B) r[77] = s-q*B carry = q
    p = 78
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 39: a39 * b
    ai = a39
    carry = 0
    s = r[39] + ai*b1 + carry q = mf(s/B) r[39] = s-q*B carry = q
    s = r[40] + ai*b2 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b3 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b4 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b5 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b6 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b7 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b8 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b9 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b10 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b11 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b12 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b13 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b14 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b15 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b16 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b17 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b18 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b19 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b20 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b21 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b22 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b23 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b24 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b25 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b26 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b27 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b28 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b29 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b30 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b31 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*b32 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*b33 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*b34 + carry q = mf(s/B) r[72] = s-q*B carry = q
    s = r[73] + ai*b35 + carry q = mf(s/B) r[73] = s-q*B carry = q
    s = r[74] + ai*b36 + carry q = mf(s/B) r[74] = s-q*B carry = q
    s = r[75] + ai*b37 + carry q = mf(s/B) r[75] = s-q*B carry = q
    s = r[76] + ai*b38 + carry q = mf(s/B) r[76] = s-q*B carry = q
    s = r[77] + ai*b39 + carry q = mf(s/B) r[77] = s-q*B carry = q
    s = r[78] + ai*b40 + carry q = mf(s/B) r[78] = s-q*B carry = q
    p = 79
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    -- row 40: a40 * b
    ai = a40
    carry = 0
    s = r[40] + ai*b1 + carry q = mf(s/B) r[40] = s-q*B carry = q
    s = r[41] + ai*b2 + carry q = mf(s/B) r[41] = s-q*B carry = q
    s = r[42] + ai*b3 + carry q = mf(s/B) r[42] = s-q*B carry = q
    s = r[43] + ai*b4 + carry q = mf(s/B) r[43] = s-q*B carry = q
    s = r[44] + ai*b5 + carry q = mf(s/B) r[44] = s-q*B carry = q
    s = r[45] + ai*b6 + carry q = mf(s/B) r[45] = s-q*B carry = q
    s = r[46] + ai*b7 + carry q = mf(s/B) r[46] = s-q*B carry = q
    s = r[47] + ai*b8 + carry q = mf(s/B) r[47] = s-q*B carry = q
    s = r[48] + ai*b9 + carry q = mf(s/B) r[48] = s-q*B carry = q
    s = r[49] + ai*b10 + carry q = mf(s/B) r[49] = s-q*B carry = q
    s = r[50] + ai*b11 + carry q = mf(s/B) r[50] = s-q*B carry = q
    s = r[51] + ai*b12 + carry q = mf(s/B) r[51] = s-q*B carry = q
    s = r[52] + ai*b13 + carry q = mf(s/B) r[52] = s-q*B carry = q
    s = r[53] + ai*b14 + carry q = mf(s/B) r[53] = s-q*B carry = q
    s = r[54] + ai*b15 + carry q = mf(s/B) r[54] = s-q*B carry = q
    s = r[55] + ai*b16 + carry q = mf(s/B) r[55] = s-q*B carry = q
    s = r[56] + ai*b17 + carry q = mf(s/B) r[56] = s-q*B carry = q
    s = r[57] + ai*b18 + carry q = mf(s/B) r[57] = s-q*B carry = q
    s = r[58] + ai*b19 + carry q = mf(s/B) r[58] = s-q*B carry = q
    s = r[59] + ai*b20 + carry q = mf(s/B) r[59] = s-q*B carry = q
    s = r[60] + ai*b21 + carry q = mf(s/B) r[60] = s-q*B carry = q
    s = r[61] + ai*b22 + carry q = mf(s/B) r[61] = s-q*B carry = q
    s = r[62] + ai*b23 + carry q = mf(s/B) r[62] = s-q*B carry = q
    s = r[63] + ai*b24 + carry q = mf(s/B) r[63] = s-q*B carry = q
    s = r[64] + ai*b25 + carry q = mf(s/B) r[64] = s-q*B carry = q
    s = r[65] + ai*b26 + carry q = mf(s/B) r[65] = s-q*B carry = q
    s = r[66] + ai*b27 + carry q = mf(s/B) r[66] = s-q*B carry = q
    s = r[67] + ai*b28 + carry q = mf(s/B) r[67] = s-q*B carry = q
    s = r[68] + ai*b29 + carry q = mf(s/B) r[68] = s-q*B carry = q
    s = r[69] + ai*b30 + carry q = mf(s/B) r[69] = s-q*B carry = q
    s = r[70] + ai*b31 + carry q = mf(s/B) r[70] = s-q*B carry = q
    s = r[71] + ai*b32 + carry q = mf(s/B) r[71] = s-q*B carry = q
    s = r[72] + ai*b33 + carry q = mf(s/B) r[72] = s-q*B carry = q
    s = r[73] + ai*b34 + carry q = mf(s/B) r[73] = s-q*B carry = q
    s = r[74] + ai*b35 + carry q = mf(s/B) r[74] = s-q*B carry = q
    s = r[75] + ai*b36 + carry q = mf(s/B) r[75] = s-q*B carry = q
    s = r[76] + ai*b37 + carry q = mf(s/B) r[76] = s-q*B carry = q
    s = r[77] + ai*b38 + carry q = mf(s/B) r[77] = s-q*B carry = q
    s = r[78] + ai*b39 + carry q = mf(s/B) r[78] = s-q*B carry = q
    s = r[79] + ai*b40 + carry q = mf(s/B) r[79] = s-q*B carry = q
    p = 80
    while carry > 0 do
        s = r[p] + carry q = mf(s/B) r[p] = s-q*B carry = q p = p + 1
    end
    for i = 81, #r do r[i] = 0 end
end

-- e=65537 专用模幂（超深度优化：展开平方/乘法 + 展开Montgomery + 固定k=40 + 缓冲区交替）
local function bnModpow65537(base, m, Mc)
    local n = Mc.n
    local tt = Mc.tt
    local R2 = Mc.R2          -- already padded to k limbs
    local bufA = Mc.res1
    local bufB = Mc.res2
    local tmp = Mc.tmp
    local baseMBuf = Mc.baseMBuf  -- pre-allocated buffer for baseM
    local montRed = Mc.montRed40

    if bnCmp(base, m) >= 0 then base = bnMod(base, m) end

    -- Pad base to 40 limbs (for unrolled functions)
    local base40 = tmp
    for i = 1, 40 do base40[i] = base[i] or 0 end

    -- 进入Montgomery域: baseM = montMul(base, R2) -> bufA
    bnMulRaw40(base40, R2, tt)
    montRed(tt, bufA)

    -- Save baseM to pre-allocated buffer
    for i = 1, 40 do baseMBuf[i] = bufA[i] end
    local baseM = baseMBuf

    -- 16次平方，交替使用bufA/bufB（无需拷贝！固定k=40，无需#cur）
    local cur = bufA
    for _ = 1, 16 do
        local dst = (cur == bufA) and bufB or bufA
        bnSqrRaw40(cur, tt)
        montRed(tt, dst)
        cur = dst
    end

    -- 最终乘以baseM
    local dst = (cur == bufA) and bufB or bufA
    bnMulRaw40(cur, baseM, tt)
    montRed(tt, dst)
    cur = dst

    -- 退出Montgomery域
    local dst2 = (cur == bufA) and bufB or bufA
    for i = 1, 40 do tt[i] = cur[i] end
    for i = 41, 80 do tt[i] = 0 end
    tt[81] = 0; tt[82] = 0
    montRed(tt, dst2)
    cur = dst2

    -- 返回结果副本（跳过归一化，bnToBytes会处理）
    local result = {}
    for i = 1, 40 do result[i] = cur[i] end
    return result
end

-- 通用 Montgomery 模幂（优化：直接缓冲区操作 + 跳过最终bnMul）
local function bnModpow(base, exp, m)
    -- e=65537 快速路径
    if #exp == 1 and exp[1] == 65537 then
        return bnModpow65537(base, m, getMont(m))
    end
    local Mc = getMont(m)
    if bnCmp(base, m) >= 0 then base = bnMod(base, m) end
    local baseM = montMul(base, Mc.R2, m, Mc)
    local result = baseM
    exp = bnNorm(exp)
    local bits = bnBitLen(exp)
    for i = bits-2, 0, -1 do
        result = montSqr(result, m, Mc)
        local limbIdx = mfloor(i / BASE_BITS) + 1
        local bitIdx = i % BASE_BITS
        local bit = mfloor((exp[limbIdx] or 0) / (2^bitIdx)) % 2
        if bit == 1 then result = montMul(result, baseM, m, Mc) end
    end
    -- 从Montgomery域转回：直接归约result（等价于 montMul(result, {1}) 但跳过bnMul）
    local tt = Mc.tt
    local k = Mc.k
    for i = 1, #result do tt[i] = result[i] end
    for i = #result+1, 2*k+2 do tt[i] = 0 end
    result = montRedBuf(m, Mc)
    return result
end

local function bnToBytes(a, len)
    a = bnNorm(a)
    if #a == 1 and a[1] == 0 then
        return string.rep("\0", len)
    end
    -- 优化：每次提取3字节(24位)，外循环从128次降到43次
    local temp = {}
    for i = 1, #a do temp[i] = a[i] end
    local tn = #temp
    local bytes = {}
    while tn > 1 or (tn == 1 and temp[1] > 0) do
        local r = 0
        for i = tn, 1, -1 do
            local cur = r * BASE + temp[i]
            local q = mfloor(cur / 16777216)
            temp[i] = q
            r = cur - q * 16777216
        end
        while tn > 1 and temp[tn] == 0 do temp[tn] = nil; tn = tn - 1 end
        -- 从24位值提取3字节（LSB在前）
        bytes[#bytes+1] = r % 256
        bytes[#bytes+1] = mfloor(r / 256) % 256
        bytes[#bytes+1] = mfloor(r / 65536)
    end
    -- 补齐到len字节
    while #bytes < len do bytes[#bytes+1] = 0 end
    -- 转为字符串（大端序）
    local s = {}
    for i = len, 1, -1 do s[#s+1] = string.char(bytes[i] or 0) end
    return table.concat(s)
end

local function bnFromBytes(s)
    -- 优化：每次处理3字节(24位)，外循环从128次降到43次
    local a = {0}
    local len = #s
    local i = 1
    while i <= len do
        local carry
        if i + 2 <= len then
            -- 3字节合并为24位值，乘以2^24
            carry = s:byte(i) * 65536 + s:byte(i+1) * 256 + s:byte(i+2)
            for j = 1, #a do
                local val = a[j] * 16777216 + carry
                local q = mfloor(val / BASE)
                a[j] = val - q * BASE
                carry = q
            end
            while carry > 0 do
                local q = mfloor(carry / BASE)
                a[#a+1] = carry - q * BASE
                carry = q
            end
            i = i + 3
        else
            -- 剩余1-2字节，逐字节处理
            carry = s:byte(i)
            for j = 1, #a do
                local val = a[j] * 256 + carry
                local q = mfloor(val / BASE)
                a[j] = val - q * BASE
                carry = q
            end
            while carry > 0 do
                local q = mfloor(carry / BASE)
                a[#a+1] = carry - q * BASE
                carry = q
            end
            i = i + 1
        end
    end
    return bnNorm(a)
end

-- ==================== PEM 公钥解析（Base64 + ASN.1 DER 提取 n/e）====================
local function b64decodeToBytes(str)
    str = str:gsub("[^%w%+%/=]", "")
    local result = {}
    for i = 1, #str, 4 do
        local chunk = str:sub(i, i+3)
        if #chunk == 0 then break end
        local vals = {}
        for j = 1, 4 do
            local c = chunk:sub(j, j)
            if c == '=' or c == '' then vals[j] = nil
            else vals[j] = B64CHARS:find(c) - 1 end
        end
        if vals[1] and vals[2] then
            result[#result+1] = vals[1] * 4 + math.floor(vals[2] / 16)
            if vals[3] then
                result[#result+1] = (vals[2] % 16) * 16 + math.floor(vals[3] / 4)
                if vals[4] then
                    result[#result+1] = (vals[3] % 4) * 64 + vals[4]
                end
            end
        end
    end
    return result
end

local function readDerLength(bytes, pos)
    local b = bytes[pos]; pos = pos + 1
    if b < 0x80 then return b, pos end
    local len = b - 0x80; local val = 0
    for i = 1, len do val = val * 256 + bytes[pos]; pos = pos + 1 end
    return val, pos
end

local function parseDerInteger(bytes, pos)
    assert(bytes[pos] == 0x02, "expected INTEGER tag at pos " .. pos)
    pos = pos + 1
    local len, pos = readDerLength(bytes, pos)
    local dataStart = pos
    if bytes[dataStart] == 0x00 and len > 1 then
        dataStart = dataStart + 1
        len = len - 1
    end
    local hex = ""
    for i = dataStart, dataStart + len - 1 do
        hex = hex .. string.format("%02x", bytes[i])
    end
    return hex, dataStart + len
end

local function parseRsaPublicKey(pem)
    local b64 = pem:gsub("%-%-%-%-%-BEGIN PUBLIC KEY%-%-%-%-%-", "")
                   :gsub("%-%-%-%-%-END PUBLIC KEY%-%-%-%-%-", "")
                   :gsub("%s", "")
    local bytes = b64decodeToBytes(b64)
    local pos = 1
    assert(bytes[pos] == 0x30, "expected outer SEQUENCE")
    pos = pos + 1
    local _, pos = readDerLength(bytes, pos)
    assert(bytes[pos] == 0x30, "expected algo SEQUENCE")
    pos = pos + 1
    local algoLen, pos = readDerLength(bytes, pos)
    pos = pos + algoLen
    assert(bytes[pos] == 0x03, "expected BIT STRING")
    pos = pos + 1
    local _, pos = readDerLength(bytes, pos)
    pos = pos + 1  -- 跳过未使用位数
    assert(bytes[pos] == 0x30, "expected RSAPublicKey SEQUENCE")
    pos = pos + 1
    local _, pos = readDerLength(bytes, pos)
    local nHex, pos = parseDerInteger(bytes, pos)
    local eHex, pos = parseDerInteger(bytes, pos)
    return bnFromHex(nHex), bnFromHex(eHex)
end

-- 解析公钥，计算密钥字节长度
local RSA_N, RSA_E = parseRsaPublicKey(rsaPublicKey)
local RSA_KEY_BYTES = math.floor((bnBitLen(RSA_N) + 7) / 8)
-- 预计算 Montgomery 上下文（加速 RSA 模幂运算）
getMont(RSA_N)


-- ==================== PKCS#1 v1.5 填充 ====================
-- 加密填充 (type 2): 00 02 [PS非零随机] 00 [data]
local function pkcs1Type2Pad(data, keyByteLen)
    local dataLen = #data
    if dataLen > keyByteLen - 11 then
        error("data too long for RSA PKCS#1 v1.5")
    end
    local psLen = keyByteLen - dataLen - 3
    local msg = {}
    msg[1] = 0x00
    msg[2] = 0x02
    for i = 1, psLen do
        msg[2 + i] = math.random(1, 255)
    end
    msg[3 + psLen] = 0x00
    for i = 1, dataLen do
        msg[3 + psLen + i] = data:byte(i)
    end
    return msg
end

-- 去填充 (支持 type 1 和 type 2)
local function pkcs1Unpad(byteArr, keyByteLen)
    if #byteArr < 11 then return nil end
    if byteArr[1] ~= 0x00 then return nil end
    if byteArr[2] ~= 0x01 and byteArr[2] ~= 0x02 then return nil end
    local i = 3
    while i <= #byteArr and byteArr[i] ~= 0 do
        if byteArr[2] == 0x01 and byteArr[i] ~= 0xFF then return nil end
        i = i + 1
    end
    if i > #byteArr or i < 11 then return nil end
    local result = {}
    for j = i + 1, #byteArr do
        result[#result+1] = string.char(byteArr[j])
    end
    return table.concat(result)
end

-- ==================== RSA 加密/解密 ====================
-- RSA公钥加密（分块），返回Base64字符串
local function rsaEncrypt(plaintext)
    local maxBlock = RSA_KEY_BYTES - 11
    local result = {}
    for start = 1, #plaintext, maxBlock do
        local chunk = plaintext:sub(start, math.min(start + maxBlock - 1, #plaintext))
        local padded = pkcs1Type2Pad(chunk, RSA_KEY_BYTES)
        local s = ""
        for i = 1, #padded do s = s .. string.char(padded[i]) end
        local m = bnFromBytes(s)
        local c = bnModpow(m, RSA_E, RSA_N)
        result[#result+1] = bnToBytes(c, RSA_KEY_BYTES)
    end
    return Base64Convert(table.concat(result), true)
end

-- RSA公钥解密（分块），输入Base64字符串，返回明文字符串
local function rsaDecrypt(base64Ciphertext)
    if not base64Ciphertext or base64Ciphertext == "" then
        return ""
    end
    local ciphertext = Base64Convert(base64Ciphertext, false)
    local result = {}
    for start = 1, #ciphertext, RSA_KEY_BYTES do
        local chunk = ciphertext:sub(start, start + RSA_KEY_BYTES - 1)
        local c = bnFromBytes(chunk)
        local m = bnModpow(c, RSA_E, RSA_N)
        local mBytes = bnToBytes(m, RSA_KEY_BYTES)
        local byteArr = {}
        for i = 1, #mBytes do byteArr[i] = mBytes:byte(i) end
        local plain = pkcs1Unpad(byteArr, RSA_KEY_BYTES)
        if plain then result[#result+1] = plain end
    end
    return table.concat(result)
end

-- ==================== SHA256 签名（纯Lua实现，与AES版一致）====================
function SHA256(str)
    str = tostring(str)
    local k = {
        1116352408, 1899447441, 3049323471, 3921009573, 961987163, 1508970993, 2453635748, 2870763221,
        3624381080, 310598401, 607225278, 1426881987, 1925078388, 2162078206, 2614888103, 3248222580,
        3835390401, 4022224774, 264347078, 604807628, 770255983, 1249150122, 1555081692, 1996064986,
        2554220882, 2821834349, 2952996808, 3210313671, 3336571891, 3584528711, 113926993, 338241895,
        666307205, 773529912, 1294757372, 1396182291, 1695183700, 1986661051, 2177026350, 2456956037,
        2730485921, 2820302411, 3259730800, 3345764771, 3516065817, 3600352804, 4094571909, 275423344,
        430227734, 506948616, 659060556, 883997877, 958139571, 1322822218, 1537002063, 1747873779,
        1955562222, 2024104815, 2227730452, 2361852424, 2428436474, 2756734187, 3204031479, 3329325298
    }
    local h = {
        1779033703, 3144134277, 1013904242, 2773480762,
        1359893119, 2600822924, 528734635, 1541459225
    }
    local msg_len = #str
    local bit_len = msg_len * 8
    str = str .. string.char(128)
    while (#str + 8) % 64 ~= 0 do
        str = str .. string.char(0)
    end
    for i = 7, 0, -1 do
        str = str .. string.char(bit32.band(bit32.rshift(bit_len, i * 8), 255))
    end
    for chunk_start = 1, #str, 64 do
        local chunk = str:sub(chunk_start, chunk_start + 63)
        local w = {}
        for i = 0, 15 do
            local word = 0
            for j = 1, 4 do
                word = bit32.lshift(word, 8) + chunk:byte((i * 4) + j)
            end
            w[i] = word
        end
        for i = 16, 63 do
            local s0 = bit32.bxor(bit32.bxor(bit32.rrotate(w[i-15], 7), bit32.rrotate(w[i-15], 18)), bit32.rshift(w[i-15], 3))
            local s1 = bit32.bxor(bit32.bxor(bit32.rrotate(w[i-2], 17), bit32.rrotate(w[i-2], 19)), bit32.rshift(w[i-2], 10))
            w[i] = (w[i-16] + s0 + w[i-7] + s1) % 4294967296
        end
        local a, b, c, d, e, f, g, hh = h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8]
        for i = 0, 63 do
            local S1 = bit32.bxor(bit32.bxor(bit32.rrotate(e, 6), bit32.rrotate(e, 11)), bit32.rrotate(e, 25))
            local ch = bit32.bxor(bit32.band(e, f), bit32.band(bit32.bnot(e), g))
            local temp1 = (hh + S1 + ch + k[i+1] + w[i]) % 4294967296
            local S0 = bit32.bxor(bit32.bxor(bit32.rrotate(a, 2), bit32.rrotate(a, 13)), bit32.rrotate(a, 22))
            local maj = bit32.bxor(bit32.bxor(bit32.band(a, b), bit32.band(a, c)), bit32.band(b, c))
            local temp2 = (S0 + maj) % 4294967296
            hh = g
            g = f
            f = e
            e = (d + temp1) % 4294967296
            d = c
            c = b
            b = a
            a = (temp1 + temp2) % 4294967296
        end
        h[1] = (h[1] + a) % 4294967296
        h[2] = (h[2] + b) % 4294967296
        h[3] = (h[3] + c) % 4294967296
        h[4] = (h[4] + d) % 4294967296
        h[5] = (h[5] + e) % 4294967296
        h[6] = (h[6] + f) % 4294967296
        h[7] = (h[7] + g) % 4294967296
        h[8] = (h[8] + hh) % 4294967296
    end
    local result = ""
    for i = 1, 8 do
        result = result .. string.format("%08x", h[i])
    end
    return result
end

-- ==================== 业务参数处理 ====================
-- 参数排序拼接（按字典序，排除 appId）
function sort_and_concat_params(params)
    local keys = {}
    for k, _ in pairs(params) do
        if k ~= "appId" then
            table.insert(keys, k)
        end
    end
    table.sort(keys)
    local param_str = ""
    for _, k in ipairs(keys) do
        if param_str ~= "" then
            param_str = param_str .. "&"
        end
        param_str = param_str .. k .. "=" .. tostring(params[k])
    end
    return param_str
end

-- 基础参数获取
local function getBaseParams()
    return {
        timestamp = getTimestamp(),
        safeCode = getRandomString()
    }
end

-- 签名计算 + RSA加密请求参数
-- 对应 C++ 的 reqCommonInit: rsa_encrypt(params + "&signature=" + sha256(sortedParams + appSecret))
local function goEncrypt(paramsMap)
    local baseMap = getBaseParams()
    local newTable = {}
    for k, v in pairs(paramsMap) do
        newTable[k] = v
    end
    for k, v in pairs(baseMap) do
        newTable[k] = v
    end
    local sortedParamsStr = sort_and_concat_params(newTable)
    newTable["signature"] = SHA256(sortedParamsStr .. appKey)
    local finalParams = {}
    for k, v in pairs(newTable) do
        if k ~= "appId" then
            finalParams[k] = v
        end
    end
    local paramsStr = sort_and_concat_params(finalParams)
    -- RSA公钥加密 + Base64编码
    paramsStr = rsaEncrypt(paramsStr)
    return "appId=" .. appId .. "&params=" .. paramsStr
end

-- 应用停用检测关键字
local DISABLE_KEYWORDS = {"停用", "关闭", "封禁", "冻结"}

-- 检测字符串是否包含停用关键字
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
    -- 尝试 JSON 解析
    local ok, j = pcall(json.decode, body)
    if ok and type(j) == "table" and j.msg ~= nil then
        return tostring(j.msg)
    end
    -- 尝试纯文本提取（去HTML标签，限长度）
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
    local encrypted = xorCipher(jsonData, encKey)
    local encoded = encodeForStorage(encrypted)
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
    local decoded = decodeFromStorage(fileData)
    local decrypted = xorCipher(decoded, encKey)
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
                    local decoded = decodeFromStorage(data:sub(4))
                    local decrypted = xorCipher(decoded, encKey)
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
    local encrypted = xorCipher(payload, encKey)
    local encoded = "v2:" .. encodeForStorage(encrypted)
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

local PERSIST_ID_FILE = ".persist_id.dat"
local _persistIdCache = nil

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
-- 仅存储与校验，不参与 mac 值生成，保证已绑定设备不失效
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
    for i, domain in ipairs(DOMAINS) do
        local protocolDomains = completeDomainProtocol(domain)
        for _, protoDomain in ipairs(protocolDomains) do
            if isProtocolDomainAvailable(protoDomain) then
                currentDomain = protoDomain
                foundAvailable = true
                isDomainInitialized = true
                break
            end
        end
        if foundAvailable then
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

-- 获取应用状态函数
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

-- 获取单码信息接口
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

-- 解绑逻辑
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

-- 定时器兼容层：
-- 部分 GG 版本/修改器（如部分屠戮、自研修改器）未内置 gg.setTimeout / gg.clearTimeout，
-- 这里用「协程 + gg.sleep」做后台定时器作为兼容替代，接口与原生一致：
-- setTimeout(cb, ms) 返回定时器 id，到点后执行回调；clearTimeout(id) 取消定时器。
-- 若宿主环境已内置原生接口则直接沿用，不冲突。
local _heartTimers = {}
local _heartTimerSeq = 0
local _heartTimerThread = nil

local function _heartTimerPump()
    while true do
        -- 先让出控制权，保证 resume 立即返回、绝不阻塞主流程；
        -- 之后由宿主的协程调度器负责周期性 resume 本线程来驱动定时器。
        coroutine.yield()
        local now = os.time()
        for id, t in pairs(_heartTimers) do
            if t and (now - t.start) * 1000 >= t.ms then
                _heartTimers[id] = nil
                local ok, err = pcall(t.cb)
                if not ok then
                    pcall(function()
                        print("setTimeout callback error: " .. tostring(err))
                    end)
                end
            end
        end
        gg.sleep(100)
    end
end

local function _heartSetTimeout(cb, ms)
    _heartTimerSeq = _heartTimerSeq + 1
    local id = _heartTimerSeq
    _heartTimers[id] = { start = os.time(), ms = ms, cb = cb }
    if not _heartTimerThread then
        _heartTimerThread = coroutine.create(_heartTimerPump)
        coroutine.resume(_heartTimerThread)
    end
    return id
end

local function _heartClearTimeout(id)
    if id then _heartTimers[id] = nil end
end

local _setTimeout = gg.setTimeout or _heartSetTimeout
local _clearTimeout = gg.clearTimeout or _heartClearTimeout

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
    heartTimerId = _setTimeout(delay, function()
        if not heartRunning then return end
        lastHeartResult = heartBeatOnce()
        scheduleHeartbeat()
    end)
end

-- 启动心跳（直接启动定时器，不需要探测）
local function startHeartbeat()
    heartRunning = true
    scheduleHeartbeat()
end

-- 停止心跳
-- 停止心跳（前向声明于 unbind 之前，此处仅赋值，不可再用 local 重声明）
stopHeartbeat = function()
    heartRunning = false
    if heartTimerId then
        _clearTimeout(heartTimerId)
        heartTimerId = nil
    end
end

-- 登录逻辑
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

-- 主流程控制函数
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

-- 店铺地址获取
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
