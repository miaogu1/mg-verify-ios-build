import 'package:flutter/material.dart';

import '../../widgets/glass.dart';

/// 液态玻璃真·折射效果演示页
///
/// 底层放一圈明显的文字/条纹/色块，上面盖 GPU 折射玻璃，
/// 让「玻璃下面的内容被放大扭曲」的效果一眼可见。
/// 对比三档折射强度 + 色散彩边，方便真机判断效果强弱。
class LiquidGlassDemoPage extends StatelessWidget {
  const LiquidGlassDemoPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF101426),
      appBar: AppBar(
        title: const Text('液态玻璃 · 折射演示'),
        backgroundColor: const Color(0xFF101426),
        foregroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            '下面的文字 / 条纹是"背景"，玻璃盖在它们上方。\n'
            '真机上看：玻璃区域里的背景会被放大、边缘被弯曲，还有彩色散边。',
            style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.6),
          ),
          const SizedBox(height: 16),

          // ===== 演示 1：强折射 + 色散，背景是大字 + 条纹 =====
          _DemoStage(
            height: 220,
            child: Stack(
              children: [
                // 底层背景：会被折射的内容
                Positioned.fill(
                  child: _Backdrop(),
                ),
                // 上层：折射玻璃（盖在背景之上），内部留空透出被扭曲的背景
                Center(
                  child: LiquidGlassRefraction(
                    refraction: 0.9,
                    dispersion: 0.7,
                    highlight: 0.8,
                    radius: 24,
                    width: 220,
                    height: 120,
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const Center(
            child: Text('① 强折射 + 彩边（refraction 0.9 / dispersion 0.7）',
                style: TextStyle(color: Colors.white54, fontSize: 12)),
          ),

          const SizedBox(height: 20),

          // ===== 演示 2：中等折射，背景是网格 =====
          _DemoStage(
            height: 180,
            child: Stack(
              children: [
                Positioned.fill(child: _GridBackdrop()),
                Center(
                  child: LiquidGlassRefraction(
                    refraction: 0.5,
                    dispersion: 0.3,
                    highlight: 0.7,
                    radius: 40,
                    width: 260,
                    height: 110,
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const Center(
            child: Text('② 中等折射（圆形透镜感，refraction 0.5）',
                style: TextStyle(color: Colors.white54, fontSize: 12)),
          ),

          const SizedBox(height: 20),

          // ===== 演示 3：无折射对照（普通磨砂），方便对比 =====
          _DemoStage(
            height: 150,
            child: Stack(
              children: [
                Positioned.fill(child: _Backdrop()),
                Center(
                  child: LiquidGlassRefraction(
                    refraction: 0.0,
                    dispersion: 0.0,
                    highlight: 0.5,
                    radius: 18,
                    width: 220,
                    height: 90,
                    animate: false,
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const Center(
            child: Text('③ 对照组：折射关掉 = 普通磨砂（refraction 0）',
                style: TextStyle(color: Colors.white54, fontSize: 12)),
          ),

          const SizedBox(height: 28),
          const Center(
            child: Text(
              '若 ①② 看不出扭曲、只有 ③ 一样：说明该机未启用 Impeller，\n'
              '已自动降级为磨砂玻璃（不会崩）。可反馈机型给我。',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.orangeAccent, fontSize: 12, height: 1.6),
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}

/// 演示舞台外框
class _DemoStage extends StatelessWidget {
  final double height;
  final Widget child;
  const _DemoStage({required this.height, required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(height: height, width: double.infinity, child: child),
    );
  }
}

/// 背景1：大字 + 横条纹（折射后文字会明显变形）
class _Backdrop extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF2B3A67), Color(0xFF5A2A6B), Color(0xFF1E5A5A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          // 横条纹
          for (int i = 0; i < 12; i++)
            Positioned(
              top: i * 20.0,
              left: 0,
              right: 0,
              height: 8,
              child: Container(
                color: i.isEven
                    ? Colors.white.withOpacity(0.12)
                    : Colors.cyanAccent.withOpacity(0.08),
              ),
            ),
          // 大字
          const Center(
            child: Text(
              'LIQUID',
              style: TextStyle(
                color: Colors.white,
                fontSize: 46,
                fontWeight: FontWeight.w900,
                letterSpacing: 6,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 背景2：网格（折射后直线会弯曲）
class _GridBackdrop extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0E1B2A),
      child: Stack(
        children: [
          for (int i = 0; i < 20; i++)
            Positioned(
              left: i * 22.0,
              top: 0,
              bottom: 0,
              width: 1,
              child: Container(color: Colors.cyanAccent.withOpacity(0.35)),
            ),
          for (int i = 0; i < 12; i++)
            Positioned(
              top: i * 18.0,
              left: 0,
              right: 0,
              height: 1,
              child: Container(color: Colors.pinkAccent.withOpacity(0.30)),
            ),
        ],
      ),
    );
  }
}
