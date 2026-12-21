#include <flutter/runtime_effect.glsl>

// 液态玻璃折射 shader
// u_size 由引擎注入：filter input 纹理尺寸
uniform vec2 u_size;
// 折射强度（0~1）：越大背后内容被扭曲越明显
uniform float u_refraction;
// 色散强度（0~1）：RGB 三通道分离形成彩边
uniform float u_dispersion;
// 圆角半径（像素）
uniform float u_radius;
// 高光强度
uniform float u_highlight;
// 动画相位
uniform float u_time;

// 引擎注入：背后已渲染的整页内容
uniform sampler2D u_texture_input;

out vec4 frag_color;

void main() {
  vec2 frag = FlutterFragCoord().xy;

  // GLES 后端 y 轴朝下，需翻转以对齐纹理坐标
#ifdef IMPELLER_TARGET_OPENGLES
  frag.y = u_size.y - frag.y;
#endif

  vec2 uv = frag / u_size;

  // 相对中心的归一化坐标 [-1, 1]
  vec2 p = uv * 2.0 - 1.0;

  // 距中心距离（按短边归一化，避免宽卡片失真）
  float aspect = u_size.x / max(u_size.y, 1.0);
  vec2 pc = vec2(p.x * aspect, p.y);
  float dist = length(pc);

  // 透镜折射：模拟凸透镜——越靠边缘，采样点向中心收缩越明显（放大 + 边缘弯曲）
  // 用 smoothstep 让中心区域几乎不扭曲，边缘急剧弯曲，像真实玻璃边缘
  float edge = smoothstep(0.35, 1.15, dist);
  vec2 dir = normalize(pc + vec2(0.0001));
  // 折射位移：沿半径方向把采样点往外推，形成放大；乘强度
  vec2 refractOffset = dir * edge * edge * u_refraction * 0.14;
  // 换算回 uv 步长（考虑宽高比）
  vec2 uvOffset = vec2(refractOffset.x / aspect, refractOffset.y) * 0.5;

  // 色散：R/G/B 三通道用略微不同的位移，形成彩色边缘
  float d = u_dispersion * edge * 0.030;
  vec2 uvR = uv + uvOffset * (1.0 + d) + vec2(d, 0.0);
  vec2 uvG = uv + uvOffset;
  vec2 uvB = uv + uvOffset * (1.0 - d) - vec2(d, 0.0);

  // 轻微呼吸波动，让玻璃像有生命一样（很弱，避免眩晕）
  float wobble = sin(u_time * 2.0 + dist * 4.0) * 0.0015 * edge;
  uvR += wobble;
  uvB -= wobble;

  vec4 cr = texture(u_texture_input, clamp(uvR, 0.0, 1.0));
  vec4 cg = texture(u_texture_input, clamp(uvG, 0.0, 1.0));
  vec4 cb = texture(u_texture_input, clamp(uvB, 0.0, 1.0));
  vec3 col = vec3(cr.r, cg.g, cb.b);

  // 顶部高光：玻璃上缘的一道柔亮反光
  float topGloss = smoothstep(-0.2, -1.0, p.y) * u_highlight * 0.22;
  // 边缘高光环：靠近边缘变亮，模拟玻璃厚度
  float rim = smoothstep(0.75, 1.1, dist) * u_highlight * 0.12;
  col += vec3(topGloss + rim);

  // 圆角裁剪：圆角外区域透明（让容器圆角生效）
  float alpha = 1.0;
  if (u_radius > 0.5) {
    vec2 halfSize = u_size * 0.5;
    vec2 q = abs(frag - halfSize) - (halfSize - vec2(u_radius));
    float outside = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - u_radius;
    if (outside > 0.0) alpha = 0.0;
  }

  frag_color = vec4(col, alpha);
}
