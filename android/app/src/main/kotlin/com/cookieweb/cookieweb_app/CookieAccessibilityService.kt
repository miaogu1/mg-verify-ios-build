package com.cookieweb.cookieweb_app

import android.accessibilityservice.AccessibilityService
import android.view.accessibility.AccessibilityEvent

/**
 * 无障碍服务：一键对接在操作对端应用（拉起/点击）时依赖无障碍能力。
 * 本服务只承载「无障碍开关」状态——用户在此处开启后即可一键对接。
 * 具体注入逻辑在 Flutter 侧完成，这里不做任何事件处理，保持轻量。
 */
class CookieAccessibilityService : AccessibilityService() {

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // 一键对接的具体操作在 Flutter 侧完成，这里不做事件处理
    }

    override fun onInterrupt() {
        // 无需处理
    }
}