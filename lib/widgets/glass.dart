import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/constants.dart';

/// 液态玻璃（Liquid Glass）视觉系统 v2
///
/// 在原有磨砂玻璃基础上升级为「会流动、会折射」的液态质感：
///   1. [GlassBackground] —— 彩色光晕缓慢漂浮的背景，透出通透水感
///   2. [GlassCard]        —— 真实背景模糊 + 高光描边 + 彩色反射 + 按下弹簧
///   3. [GlassButton]      —— 渐变玻璃按钮 + 按下弹簧 + 顶部高光扫过
///   4. [GlassNavBar]      —— 半透明磨砂导航栏
///
/// 所有组件跟随 [AppColors] 主题色联动，切配色板时自动换色。
/// 只改本文件即可全局生效，不触碰任何业务页面逻辑。

/// 玻璃背景：柔和渐变底 + 缓慢漂浮的彩色光晕 + 斜向高光，营造"会流动"的液态层次。
/// 用法：`Stack(children: [GlassBackground(), content])` 或 `GlassBackground(child:)`。
class GlassBackground extends StatefulWidget {
  final Widget? child;

  const GlassBackground({super.key, this.child});

  @override
  State<GlassBackground> createState() => _GlassBackgroundState();
}

class _GlassBackgroundState extends State<GlassBackground>
    with TickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    // 慢速循环：让光晕像液体一样缓慢漂移，静止时也不显死板。
    // 只重建极轻的光斑层，配合 RepaintBoundary 不影响页面流畅度。
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = _ctrl.value * 2 * math.pi;
    final dxA = 0.10 * (0.5 + 0.5 * math.sin(t));
    final dyA = 0.12 * (0.5 + 0.5 * math.cos(t * 0.8));
    final dxB = 0.12 * (0.5 + 0.5 * math.sin(t * 0.7 + 1.2));
    final dyB = 0.10 * (0.5 + 0.5 * math.cos(t * 0.9 + 0.6));
    final dxC = 0.09 * (0.5 + 0.5 * math.sin(t * 0.6 + 2.4));
    final dyC = 0.11 * (0.5 + 0.5 * math.cos(t + 1.8));

    return Positioned.fill(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            return DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.pageBg2,
                    AppColors.pageBg,
                    const Color(0xFFF7F9FF),
                  ],
                ),
              ),
              child: Stack(
                children: [
                  Align(
                    alignment: Alignment(-0.9 + dxA, -1.0 + dyA),
                    child: _Blob(
                      size: 340,
                      color: AppColors.primaryEnd.withOpacity(0.28),
                    ),
                  ),
                  Align(
                    alignment: Alignment(1.0 - dxB, 1.1 - dyB),
                    child: _Blob(
                      size: 360,
                      color: AppColors.vipStart.withOpacity(0.22),
                    ),
                  ),
                  Align(
                    alignment: Alignment(-1.15 + dxC, 0.35 + dyC),
                    child: _Blob(
                      size: 280,
                      color: AppColors.primaryStart.withOpacity(0.18),
                    ),
                  ),
                  Align(
                    alignment: Alignment(1.2 - dxA, -0.3 - dyC),
                    child: _Blob(
                      size: 250,
                      color: AppColors.gold.withOpacity(0.16),
                    ),
                  ),
                  // 斜向柔光扫过：模拟玻璃表面的大范围反光
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          stops: [0.0, 0.35, 0.5, 0.65, 1.0],
                          colors: [
                            Color(0x00000000),
                            Color(0x0AFFFFFF),
                            Color(0x14FFFFFF),
                            Color(0x0AFFFFFF),
                            Color(0x00000000),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (widget.child != null)
                    Positioned.fill(child: widget.child!),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 圆形柔和光斑（用径向渐变模拟模糊光球，无边框）
class _Blob extends StatelessWidget {
  final double size;
  final Color color;

  const _Blob({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withOpacity(0.0)],
            stops: const [0.0, 0.72],
          ),
        ),
      ),
    );
  }
}

/// 磨砂玻璃卡片：真实背景模糊 + 半透明渐变 + 顶部高光 + 底部彩色反射 + 按下弹簧。
/// 用来替代白卡片（InfoCard / 宫格 / 列表项），统一液态玻璃质感。
class GlassCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? tint;
  final double blur;
  final bool shadow;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Gradient? gradient;
  /// 是否启用真实背景模糊。默认开启（液态玻璃核心质感）；性能敏感场景可传 false。
  final bool blurred;
  /// 是否显示描边。宫格等希望"无框纯透明"时传 false。
  final bool showBorder;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 18,
    this.tint,
    this.blur = 12,
    this.shadow = true,
    this.margin,
    this.onTap,
    this.gradient,
    this.blurred = true,
    this.showBorder = true,
  });

  @override
  State<GlassCard> createState() => _GlassCardState();
}

class _GlassCardState extends State<GlassCard> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (!mounted || widget.onTap == null) return;
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final tint = widget.tint ?? AppColors.primaryStart;

    Widget card = Container(
      padding: widget.padding,
      decoration: BoxDecoration(
        gradient: widget.gradient ??
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withOpacity(0.68),
                Colors.white.withOpacity(0.26),
              ],
            ),
        borderRadius: BorderRadius.circular(widget.radius),
        border: widget.showBorder
            ? Border.all(width: 1, color: Colors.white.withOpacity(0.78))
            : Border.all(color: Colors.transparent),
      ),
      child: widget.child,
    );

    Widget inner = ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: widget.blurred
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: widget.blur, sigmaY: widget.blur),
              child: card,
            )
          : card,
    );

    final scaled = AnimatedScale(
      scale: _pressed ? 0.975 : 1.0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutBack,
      child: inner,
    );

    final tappable = widget.onTap == null
        ? scaled
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _setPressed(true),
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            onTap: widget.onTap,
            child: scaled,
          );

    return Container(
      margin: widget.margin,
      child: Stack(
        children: [
          if (widget.shadow)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.radius),
                  boxShadow: [
                    BoxShadow(
                      color: tint.withOpacity(0.10),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
                    ),
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
              ),
            ),
          tappable,
          // 顶部高光：液态玻璃标志性的柔亮上缘
          Positioned(
            top: 0,
            left: widget.radius,
            right: widget.radius,
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.white.withOpacity(0.0),
                    Colors.white.withOpacity(0.95),
                    Colors.white.withOpacity(0.0),
                  ],
                ),
              ),
            ),
          ),
          // 底部彩色反射：主色的一抹冷光，增加"玻璃厚度"
          if (widget.showBorder)
            Positioned(
              bottom: 0,
              left: widget.radius * 1.5,
              right: widget.radius * 1.5,
              child: Container(
                height: 1,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      tint.withOpacity(0.35),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 玻璃按钮：渐变玻璃质感 + 按下弹簧 + 顶部高光扫过 + 可选图标。
class GlassButton extends StatefulWidget {
  final String text;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Gradient? gradient;
  final double height;
  final double radius;
  final bool enabled;

  const GlassButton({
    super.key,
    required this.text,
    this.onPressed,
    this.icon,
    this.gradient,
    this.height = 48,
    this.radius = 16,
    this.enabled = true,
  });

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final canTap = widget.enabled && widget.onPressed != null;
    return AnimatedScale(
      scale: _pressed ? 0.94 : 1.0,
      duration: const Duration(milliseconds: 170),
      curve: Curves.easeOutBack,
      child: GestureDetector(
        onTapDown: canTap ? (_) => setState(() => _pressed = true) : null,
        onTapUp: canTap ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: canTap ? () => setState(() => _pressed = false) : null,
        onTap: canTap ? widget.onPressed : null,
        child: Container(
          height: widget.height,
          decoration: BoxDecoration(
            gradient: widget.gradient ?? AppColors.primaryGradient,
            borderRadius: BorderRadius.circular(widget.radius),
            border: Border.all(color: Colors.white.withOpacity(0.55), width: 1),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withOpacity(widget.enabled ? 0.28 : 0.08),
                blurRadius: 16,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.radius),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: widget.height / 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withOpacity(0.30),
                          Colors.white.withOpacity(0.0),
                        ],
                      ),
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.icon != null) ...[
                      Icon(widget.icon, color: Colors.white, size: 19),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      widget.text,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 玻璃导航栏：半透明磨砂 AppBar 条，标题居中、可选返回键。
class GlassNavBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final bool automaticallyImplyLeading;
  final List<Widget>? actions;
  final Widget? leading;

  const GlassNavBar({
    super.key,
    required this.title,
    this.automaticallyImplyLeading = true,
    this.actions,
    this.leading,
  });

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.55),
            border: Border(
              bottom: BorderSide(
                color: Colors.white.withOpacity(0.6),
                width: 0.6,
              ),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 56,
              child: Stack(
                children: [
                  if (leading != null || automaticallyImplyLeading)
                    Positioned(
                      left: 4,
                      top: 0,
                      bottom: 0,
                      child: leading ??
                          BackButton(
                            color: AppColors.textMain,
                            onPressed: () => Navigator.maybePop(context),
                          ),
                    ),
                  Center(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textMain,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (actions != null && actions!.isNotEmpty)
                    Positioned(
                      right: 8,
                      top: 0,
                      bottom: 0,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: actions!,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ============================================================================
/// 液态玻璃【真·折射】组件（Impeller runtime shader，Flutter 3.10+）
///
/// 与上面的磨砂玻璃不同，这里用 GPU shader 直接对「组件背后已渲染的整页内容」
/// 做透镜放大 + 边缘色散 + 高光，效果对齐 liquidglass.onemorethink.dev：
/// 玻璃下面的文字/图片会被真实地放大扭曲。
///
/// 依赖：pubspec.yaml 已声明 shaders/liquid_glass.frag；需 Impeller 渲染引擎
/// （Flutter 3.27+ Android/iOS 默认开启）。不支持时自动降级为磨砂玻璃，绝不崩。
/// ============================================================================

/// shader 程序进程级缓存：只异步加载一次，后续所有实例复用
Future<FragmentProgram?>? _liquidGlassProgramFuture;

Future<FragmentProgram?> _loadLiquidGlassProgram() {
  final future = _liquidGlassProgramFuture ??= () async {
    try {
      return await FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } catch (e) {
      return null; // 加载失败走降级
    }
  }();
  return future;
}

/// 真·折射玻璃容器：把 [child] 盖在一层 GPU 折射滤镜之上，
/// 使 child 背后（同一 Stack 中更底层）的内容被透镜放大扭曲。
///
/// 用法：
/// ```
/// Stack(children: [
///   // 底层：要被折射的内容（文字/图片/渐变都能被扭曲）
///   Positioned.fill(child: ...),
///   // 上层：折射玻璃（放你想透出的区域）
///   Positioned(
///     left: 20, top: 120, width: 200, height: 120,
///     child: LiquidGlassRefraction(child: SizedBox.expand()),
///   ),
/// ])
/// ```
class LiquidGlassRefraction extends StatefulWidget {
  final Widget child;
  /// 折射强度 0~1，默认 0.7（明显但不夸张）
  final double refraction;
  /// 色散强度 0~1，默认 0.5（彩边）
  final double dispersion;
  /// 高光强度 0~1，默认 0.7
  final double highlight;
  /// 圆角半径
  final double radius;
  /// 是否随时间轻微呼吸流动
  final bool animate;
  final EdgeInsetsGeometry? margin;
  /// 可选固定尺寸（不传则由 child / 父级约束决定）
  final double? width;
  final double? height;

  const LiquidGlassRefraction({
    super.key,
    required this.child,
    this.refraction = 0.7,
    this.dispersion = 0.5,
    this.highlight = 0.7,
    this.radius = 20,
    this.animate = true,
    this.margin,
    this.width,
    this.height,
  });

  @override
  State<LiquidGlassRefraction> createState() => _LiquidGlassRefractionState();
}

class _LiquidGlassRefractionState extends State<LiquidGlassRefraction>
    with TickerProviderStateMixin {
  FragmentProgram? _program;
  bool _loaded = false;
  bool _supported = ui.ImageFilter.isShaderFilterSupported;
  Ticker? _ticker;
  double _phase = 0.0;

  @override
  void initState() {
    super.initState();
    _loadLiquidGlassProgram().then((p) {
      if (!mounted) return;
      setState(() {
        _program = p;
        _loaded = true;
        if (p == null) _supported = false;
      });
    });
    if (widget.animate && _supported) {
      _ticker = Ticker((elapsed) {
        if (!mounted) return;
        setState(() => _phase = elapsed.inSeconds.toDouble());
      })..start();
    }
  }

  @override
  void didUpdateWidget(LiquidGlassRefraction old) {
    super.didUpdateWidget(old);
    if (widget.animate != old.animate) {
      if (widget.animate && _supported) {
        _ticker ??= Ticker((elapsed) {
          if (!mounted) return;
          setState(() => _phase = elapsed.inSeconds.toDouble());
        })..start();
      } else {
        _ticker?.stop();
      }
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (!_loaded) {
      // 加载中：先显示磨砂占位，避免空白
      body = ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(color: Colors.white.withOpacity(0.12)),
        ),
      );
    } else if (_supported && _program != null) {
      final shader = _program!.fragmentShader();
      // 注意：uniform 顺序必须匹配 shader 声明，前两个 float 为 vec2(u_size)
      // 引擎会自动把第1个 vec2 设为纹理尺寸、第1个 sampler 设为输入，无需手动 set
      shader.setFloat(2, widget.refraction);
      shader.setFloat(3, widget.dispersion);
      shader.setFloat(4, widget.radius);
      shader.setFloat(5, widget.highlight);
      shader.setFloat(6, _phase);
      body = ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.shader(shader),
          child: widget.child,
        ),
      );
    } else {
      // 降级：不支持 shader 时用磨砂玻璃，保证功能与视觉不垮
      body = ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            color: Colors.white.withOpacity(0.16),
            child: widget.child,
          ),
        ),
      );
    }

    // 玻璃描边 + 顶部高光，叠加在折射层之上
    final framed = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius),
        border: Border.all(color: Colors.white.withOpacity(0.55), width: 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: Stack(
          children: [
            body,
            Positioned(
              top: 0,
              left: widget.radius,
              right: widget.radius,
              child: Container(
                height: 1,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      Colors.white.withOpacity(0.9),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Container(
      margin: widget.margin,
      width: widget.width,
      height: widget.height,
      child: framed,
    );
  }
}
