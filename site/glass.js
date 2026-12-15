/*
 * 咕嘎液态玻璃（网页版）
 *
 * 与 App 同一套算法：片元着色器逐行移植自 shaders/guga_glass.frag，
 * 弹簧与形变移植自 lib/glass/dynamics.dart，透镜尺寸、按压与松手逻辑照 lib/glass/glass_bar.dart。
 * 光学部分改编自 Kyant0/AndroidLiquidGlass（Copyright 2025 Kyant，Apache-2.0），
 * 运动方程来自 DayDreamInAReverie/design-systems（MIT）。许可证见 App 仓库 assets/licenses/。
 * 图标是 App 用的 Material Icons 字形（Apache-2.0）。
 *
 * 所有几何量都按 App 的逻辑像素（dp）算；网页上 1dp = 手机框宽度 / 432。
 */
(() => {
  'use strict';

  const ICONS = {
      "ai": "M18.984375 9.0 20.25 6.234375 23.015625 5.015625 20.25 3.75 18.984375 0.984375 17.765625 3.75 15.0 5.015625 17.765625 6.234375 18.984375 9.0ZM18.984375 15.0 17.765625 17.765625 15.0 18.984375 17.765625 20.25 18.984375 23.015625 20.25 20.25 23.015625 18.984375 20.25 17.765625 18.984375 15.0ZM11.484375 9.515625 9.0 3.984375 6.515625 9.515625 0.984375 12.0 6.515625 14.484375 9.0 20.015625 11.484375 14.484375 17.015625 12.0 11.484375 9.515625ZM9.984375 12.984375 9.0 15.1875 8.015625 12.984375 5.8125 12.0 8.015625 11.015625 9.0 8.8125 9.984375 11.015625 12.1875 12.0 9.984375 12.984375Z",
      "edit": "M14.0625 9.0 15.0 9.9375 5.90625 18.984375H5.015625V18.09375L14.0625 9.0ZM17.671875 3.0C17.390625 3.0 17.15625 3.09375 16.96875 3.28125L15.140625 5.109375L18.890625 8.859375L20.71875 7.03125C21.09375 6.65625 21.09375 6.0 20.71875 5.625L18.375 3.28125C18.1875 3.09375 17.90625 3.0 17.671875 3.0ZM14.0625 6.1875 3.0 17.25V21.0H6.75L17.8125 9.9375L14.0625 6.1875Z",
      "dark": "M11.015625 3.046875C6.515625 3.5625 3.0 7.359375 3.0 12.0C3.0 16.96875 7.03125 21.0 12.0 21.0C16.640625 21.0 20.4375 17.484375 20.953125 12.984375C21.046875 12.1875 20.15625 11.578125 19.40625 12.046875C18.5625 12.609375 17.578125 12.890625 16.5 12.890625C13.5 12.890625 11.109375 10.5 11.109375 7.5C11.109375 6.421875 11.390625 5.4375 11.953125 4.59375C12.375 3.9375 11.90625 3.0 11.015625 3.046875Z",
      "light": "M12.0 6.984375C9.234375 6.984375 6.984375 9.234375 6.984375 12.0C6.984375 14.765625 9.234375 17.015625 12.0 17.015625C14.765625 17.015625 17.015625 14.765625 17.015625 12.0C17.015625 9.234375 14.765625 6.984375 12.0 6.984375ZM2.015625 12.984375H3.984375C4.546875 12.984375 5.015625 12.5625 5.015625 12.0C5.015625 11.4375 4.546875 11.015625 3.984375 11.015625H2.015625C1.453125 11.015625 0.984375 11.4375 0.984375 12.0C0.984375 12.5625 1.453125 12.984375 2.015625 12.984375ZM20.015625 12.984375H21.984375C22.546875 12.984375 23.015625 12.5625 23.015625 12.0C23.015625 11.4375 22.546875 11.015625 21.984375 11.015625H20.015625C19.453125 11.015625 18.984375 11.4375 18.984375 12.0C18.984375 12.5625 19.453125 12.984375 20.015625 12.984375ZM11.015625 2.015625V3.984375C11.015625 4.546875 11.4375 5.015625 12.0 5.015625C12.5625 5.015625 12.984375 4.546875 12.984375 3.984375V2.015625C12.984375 1.453125 12.5625 0.984375 12.0 0.984375C11.4375 0.984375 11.015625 1.453125 11.015625 2.015625ZM11.015625 20.015625V21.984375C11.015625 22.546875 11.4375 23.015625 12.0 23.015625C12.5625 23.015625 12.984375 22.546875 12.984375 21.984375V20.015625C12.984375 19.453125 12.5625 18.984375 12.0 18.984375C11.4375 18.984375 11.015625 19.453125 11.015625 20.015625ZM6.0 4.59375C5.578125 4.171875 4.96875 4.171875 4.59375 4.59375C4.171875 4.96875 4.171875 5.625 4.59375 6.0L5.625 7.03125C6.046875 7.453125 6.65625 7.453125 7.03125 7.03125C7.453125 6.65625 7.453125 6.0 7.03125 5.625L6.0 4.59375ZM18.375 16.96875C17.953125 16.546875 17.34375 16.546875 16.96875 16.96875C16.546875 17.34375 16.546875 18.0 16.96875 18.375L18.0 19.40625C18.421875 19.828125 19.03125 19.828125 19.40625 19.40625C19.828125 19.03125 19.828125 18.375 19.40625 18.0L18.375 16.96875ZM19.40625 6.0C19.828125 5.578125 19.828125 4.96875 19.40625 4.59375C19.03125 4.171875 18.375 4.171875 18.0 4.59375L16.96875 5.625C16.546875 6.046875 16.546875 6.65625 16.96875 7.03125C17.34375 7.453125 18.0 7.453125 18.375 7.03125L19.40625 6.0ZM7.03125 18.375C7.453125 17.953125 7.453125 17.34375 7.03125 16.96875C6.65625 16.546875 6.0 16.546875 5.625 16.96875L4.59375 18.0C4.171875 18.421875 4.171875 19.03125 4.59375 19.40625C4.96875 19.78125 5.625 19.828125 6.0 19.40625L7.03125 18.375Z",
      "today": "M18.984375 3.0H18.0V2.015625C18.0 1.453125 17.53125 0.984375 17.015625 0.984375C16.453125 0.984375 15.984375 1.453125 15.984375 2.015625V3.0H8.015625V2.015625C8.015625 1.453125 7.546875 0.984375 6.984375 0.984375C6.46875 0.984375 6.0 1.453125 6.0 2.015625V3.0H5.015625C3.890625 3.0 3.0 3.890625 3.0 5.015625V18.984375C3.0 20.109375 3.890625 21.0 5.015625 21.0H18.984375C20.109375 21.0 21.0 20.109375 21.0 18.984375V5.015625C21.0 3.890625 20.109375 3.0 18.984375 3.0ZM18.0 18.984375H6.0C5.4375 18.984375 5.015625 18.5625 5.015625 18.0V8.015625H18.984375V18.0C18.984375 18.5625 18.5625 18.984375 18.0 18.984375ZM8.015625 9.984375H11.015625C11.53125 9.984375 12.0 10.453125 12.0 11.015625V14.015625C12.0 14.53125 11.53125 15.0 11.015625 15.0H8.015625C7.453125 15.0 6.984375 14.53125 6.984375 14.015625V11.015625C6.984375 10.453125 7.453125 9.984375 8.015625 9.984375Z",
      "week": "M20.015625 3.984375H3.984375C2.90625 3.984375 2.015625 4.921875 2.015625 6.0V18.0C2.015625 19.078125 2.90625 20.015625 3.984375 20.015625H20.015625C21.09375 20.015625 21.984375 19.078125 21.984375 18.0V6.0C21.984375 4.921875 21.09375 3.984375 20.015625 3.984375ZM12.984375 6.0H15.515625V18.0H12.984375V6.0ZM11.015625 18.0H8.484375V6.0H11.015625V18.0ZM3.984375 6.0H6.515625V18.0H3.984375V6.0ZM20.015625 18.0H17.484375V6.0H20.015625V18.0Z",
      "import": "M16.59375 9.0H15.0V3.984375C15.0 3.46875 14.53125 3.0 14.015625 3.0H9.984375C9.46875 3.0 9.0 3.46875 9.0 3.984375V9.0H7.40625C6.515625 9.0 6.046875 10.078125 6.703125 10.6875L11.296875 15.28125C11.671875 15.703125 12.328125 15.703125 12.703125 15.28125L17.296875 10.6875C17.90625 10.078125 17.484375 9.0 16.59375 9.0ZM5.015625 18.984375C5.015625 19.546875 5.4375 20.015625 6.0 20.015625H18.0C18.5625 20.015625 18.984375 19.546875 18.984375 18.984375C18.984375 18.46875 18.5625 18.0 18.0 18.0H6.0C5.4375 18.0 5.015625 18.46875 5.015625 18.984375Z",
      "settings": "M19.453125 12.984375C19.453125 12.65625 19.5 12.328125 19.5 12.0C19.5 11.671875 19.453125 11.34375 19.453125 11.015625L21.5625 9.375C21.75 9.234375 21.796875 8.953125 21.65625 8.71875L19.640625 5.25C19.546875 5.109375 19.40625 5.015625 19.21875 5.015625C19.171875 5.015625 19.078125 5.015625 19.03125 5.0625L16.546875 6.046875C16.03125 5.671875 15.46875 5.296875 14.859375 5.0625L14.484375 2.4375C14.4375 2.203125 14.25 2.015625 14.015625 2.015625H9.984375C9.75 2.015625 9.5625 2.203125 9.515625 2.4375L9.140625 5.0625C8.53125 5.296875 7.96875 5.671875 7.453125 6.046875L4.96875 5.0625C4.875 5.015625 4.828125 5.015625 4.78125 5.015625C4.59375 5.015625 4.453125 5.109375 4.359375 5.25L2.34375 8.71875C2.203125 8.953125 2.25 9.234375 2.4375 9.375L4.546875 11.015625C4.546875 11.34375 4.5 11.671875 4.5 12.0C4.5 12.328125 4.546875 12.65625 4.546875 12.984375L2.4375 14.625C2.25 14.765625 2.203125 15.046875 2.34375 15.28125L4.359375 18.75C4.453125 18.890625 4.59375 18.984375 4.78125 18.984375C4.828125 18.984375 4.921875 18.984375 4.96875 18.9375L7.453125 17.953125C7.96875 18.328125 8.53125 18.703125 9.140625 18.9375L9.515625 21.5625C9.5625 21.796875 9.75 21.984375 9.984375 21.984375H14.015625C14.25 21.984375 14.4375 21.796875 14.484375 21.5625L14.859375 18.9375C15.46875 18.703125 16.03125 18.328125 16.546875 17.953125L19.03125 18.9375C19.125 18.984375 19.171875 18.984375 19.21875 18.984375C19.40625 18.984375 19.546875 18.890625 19.640625 18.75L21.65625 15.28125C21.796875 15.046875 21.75 14.765625 21.5625 14.625L19.453125 12.984375ZM17.4375 11.25C17.484375 11.578125 17.484375 11.8125 17.484375 12.0C17.484375 12.1875 17.484375 12.421875 17.4375 12.75L17.296875 13.875L18.1875 14.578125L19.265625 15.421875L18.5625 16.59375L17.296875 16.078125L16.265625 15.703125L15.375 16.359375C14.953125 16.6875 14.53125 16.921875 14.109375 17.109375L13.078125 17.53125L12.890625 18.65625L12.703125 20.015625H11.296875L11.109375 18.65625L10.96875 17.53125L9.890625 17.109375C9.46875 16.921875 9.046875 16.6875 8.671875 16.359375L7.734375 15.703125L6.703125 16.125L5.4375 16.640625L4.734375 15.421875L5.8125 14.578125L6.703125 13.875L6.5625 12.75C6.515625 12.421875 6.515625 12.1875 6.515625 12.0C6.515625 11.8125 6.515625 11.578125 6.5625 11.25L6.703125 10.125L5.8125 9.421875L4.734375 8.578125L5.4375 7.40625L6.703125 7.921875L7.734375 8.296875L8.625 7.640625C9.046875 7.3125 9.46875 7.078125 9.890625 6.890625L10.921875 6.46875L11.109375 5.34375L11.296875 3.984375H12.703125L12.890625 5.34375L13.03125 6.46875L14.109375 6.890625C14.53125 7.078125 14.953125 7.3125 15.328125 7.640625L16.21875 8.296875L17.296875 7.875L18.5625 7.359375L19.265625 8.578125L18.1875 9.421875L17.296875 10.125L17.4375 11.25ZM12.0 8.015625C9.796875 8.015625 8.015625 9.796875 8.015625 12.0C8.015625 14.203125 9.796875 15.984375 12.0 15.984375C14.203125 15.984375 15.984375 14.203125 15.984375 12.0C15.984375 9.796875 14.203125 8.015625 12.0 8.015625ZM12.0 14.015625C10.921875 14.015625 9.984375 13.078125 9.984375 12.0C9.984375 10.921875 10.921875 9.984375 12.0 9.984375C13.078125 9.984375 14.015625 10.921875 14.015625 12.0C14.015625 13.078125 13.078125 14.015625 12.0 14.015625Z",
      "add": "M18.0 12.984375H12.984375V18.0C12.984375 18.5625 12.5625 18.984375 12.0 18.984375C11.4375 18.984375 11.015625 18.5625 11.015625 18.0V12.984375H6.0C5.4375 12.984375 5.015625 12.5625 5.015625 12.0C5.015625 11.4375 5.4375 11.015625 6.0 11.015625H11.015625V6.0C11.015625 5.4375 11.4375 5.015625 12.0 5.015625C12.5625 5.015625 12.984375 5.4375 12.984375 6.0V11.015625H18.0C18.5625 11.015625 18.984375 11.4375 18.984375 12.0C18.984375 12.5625 18.5625 12.984375 18.0 12.984375Z"
  };

  const FRAG = `#version 300 es
precision highp float;
uniform vec2 uSize;
uniform vec4 uCapture;
uniform vec4 uLens;
uniform vec2 uPointer;
uniform float uPress;
uniform float uDark;
uniform float uDockAmount;
uniform float uDockHeight;
uniform float uLensAmount;
uniform float uLensHeight;
uniform float uDispersion;
uniform float uTint;
uniform float uCompare;
uniform float uDpr;
uniform vec2 uBend;
uniform vec4 uInverse;
uniform float uEnergy;
uniform float uVertical;
uniform vec3 uNavBackground;
uniform float uCount;
uniform sampler2D uScene;
uniform sampler2D uTabs;
uniform sampler2D uLensScene;
// 网页额外：画布外扩量（dp）和画布高度（设备像素），用来把 gl_FragCoord 换成玻璃本地 dp 坐标。
uniform float uInflate;
uniform float uCanvasHeight;
out vec4 fragColor;

float sdCapsule(vec2 p, vec2 halfSize) {
  float r = min(halfSize.x, halfSize.y);
  vec2 q = abs(p) - halfSize + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
vec2 normalAt(vec2 p, vec2 halfSize) {
  vec2 q = abs(p) - halfSize + min(halfSize.x, halfSize.y);
  vec2 n = max(q, 0.0);
  if (dot(n, n) > 0.00001) return sign(p) * normalize(n);
  return sign(p) * (q.x > q.y ? vec2(1, 0) : vec2(0, 1));
}
float coverage(float d) {
  return 1.0 - smoothstep(-0.65 / uDpr, 0.65 / uDpr, d);
}
float lensDistance(vec2 p, vec2 h) {
  p = mat2(uInverse.xy, uInverse.zw) * p;
  vec2 uv = clamp(p / max(h, vec2(1.0)), vec2(-1.3), vec2(1.3));
  p -= uBend * vec2(1.0-uv.y*uv.y, 1.0-uv.x*uv.x) * .7;
  return sdCapsule(p, h);
}
vec2 lensNormal(vec2 p, vec2 h) {
  const float e = .35;
  vec2 n = vec2(
    lensDistance(p + vec2(e, 0), h) - lensDistance(p - vec2(e, 0), h),
    lensDistance(p + vec2(0, e), h) - lensDistance(p - vec2(0, e), h));
  return n / max(length(n), .0001);
}
vec2 bend(vec2 p, vec2 halfSize, float height, float amount, float depth) {
  float d = sdCapsule(p, halfSize);
  float band = clamp(1.0 + d / max(height, .001), 0.0, 1.0);
  float circle = 1.0 - sqrt(max(0.0, 1.0 - band * band));
  vec2 n = normalAt(p, halfSize);
  vec2 radial = p / max(length(p), .0001);
  n = n + radial * depth;
  n /= max(length(n), .0001);
  return -n * circle * amount * (1.0 - uCompare);
}
vec3 scene(vec2 p) {
  vec2 uv = (p - uCapture.xy) / uCapture.zw;
  return texture(uScene, clamp(uv, vec2(.001), vec2(.999))).rgb;
}
vec3 clearScene(vec2 p) {
  vec2 uv = (p - uCapture.xy) / uCapture.zw;
  return texture(uLensScene, clamp(uv, vec2(.001), vec2(.999))).rgb;
}
float gaussian(float x) {
  return exp(-x * x);
}
float surfaceLight(float d, vec2 n, vec2 center, float strength, vec2 pointer) {
  vec2 l = normalize(vec2(-.65, -1.) + (pointer - center) / max(max(uSize.x, uSize.y), 1.) * .8);
  float a = pow(max(dot(n, l), 0.0), 7.0);
  float b = pow(max(dot(n, -l), 0.0), 7.0) * .52;
  float edge = clamp(1.0 + d / 8.0, 0.0, 1.0);
  float slope = pow(edge, 1.65) * .94;
  float nz = sqrt(max(1.0 - slope * slope, .001));
  float fresnel = .04 + .96 * pow(1.0 - nz, 5.0);
  float outline = gaussian((d + .7) / .65);
  float bloom = gaussian((d + 1.4) / 2.0);
  float caustic = gaussian((d + 3.0) / 1.65);
  return (outline * (.14 + a * .62 + b * .32) + bloom * (.025 + a + b) * .12
    + caustic * b * .07 + fresnel * .045) * strength * (1.0 - uCompare);
}
vec4 tabs(vec2 p, float accent) {
  float itemWidth = (mix(uSize.x, uSize.y, uVertical) - 8.0) / uCount;
  float index = clamp(floor((mix(p.x, p.y, uVertical) - 4.0) / itemWidth), 0.0, uCount - 1.0);
  float position = 4.0 + (index + .5) * itemWidth;
  vec2 center = mix(vec2(position, uSize.y * .5), vec2(uSize.x * .5, position), uVertical);
  p = center + (p - center) / (1.0 + .20 * uPress * accent);
  if (p.x < 0.0 || p.x > uSize.x || p.y < 0.0 || p.y > uSize.y) return vec4(0);
  vec2 uv = vec2(p.x / uSize.x, (p.y + uSize.y * accent) / (uSize.y * 2.0));
  return texture(uTabs, uv);
}
vec3 lensSample(vec2 p) {
  vec4 ink = tabs(p, 1.0);
  return ink.rgb + clearScene(p) * (1.0 - ink.a);
}
vec3 dock(vec2 p, float accent) {
  vec2 halfSize = uSize * .5;
  vec2 q = p - halfSize;
  float d = sdCapsule(q, halfSize);
  vec2 at = p + bend(q, halfSize, uDockHeight, uDockAmount, 0.0);
  vec3 c = scene(at);
  float luma = dot(c, vec3(.2126, .7152, .0722));
  c = mix(vec3(luma), c, 1.12);
  c = mix(c, uNavBackground, uTint);
  c += surfaceLight(d, normalAt(q, halfSize), halfSize, .75, vec2(40, 0));
  c = mix(scene(p), c, coverage(d));
  vec4 ink = tabs(p, accent);
  return ink.rgb + c * (1.0 - ink.a);
}
void main() {
  vec2 p = vec2(gl_FragCoord.x, uCanvasHeight - gl_FragCoord.y) / uDpr - vec2(uInflate);
  float activation = clamp(uPress, 0.0, 1.0);
  vec2 dockHalf = uSize * .5;
  float dd = sdCapsule(p - uSize * .5, dockHalf);
  vec2 lc = uLens.xy + uLens.zw * .5;
  vec2 halfSize = uLens.zw * .5;
  vec2 q = p - lc;
  float ld = lensDistance(q, halfSize);
  float lm = coverage(ld);
  float mask = max(coverage(dd), lm);
  if (mask <= .0001) { fragColor = vec4(0); return; }
  vec3 c = dock(p, 0.0);
  if (lm > .0001) {
    vec3 selected = mix(dock(p, 1.0), vec3(uDark), mix(.08, .12, uDark));
    if (activation > .0001) {
      vec2 n = lensNormal(q, halfSize);
      float height = min(16.0, min(uLens.z, uLens.w) * .30) * activation;
      float band = clamp(1.0 + ld / max(height, .001), 0.0, 1.0);
      float circle = 1.0 - sqrt(max(0.0, 1.0 - band * band));
      vec2 radial = q / max(length(q), .0001);
      vec2 refractionNormal = n + radial;
      refractionNormal /= max(length(refractionNormal), .0001);
      vec2 offset = -refractionNormal * circle * uLensAmount * activation
        * (1.0+uEnergy*.12) * (1.0-uCompare);
      vec2 at = p + offset;
      float dispersion = uDispersion * q.x * q.y / max(halfSize.x * halfSize.y, 1.0);
      vec2 split = offset * dispersion;
      split *= min(1.0, 2.5 / max(length(split), .0001));
      vec3 r = lensSample(at + split);
      vec3 o = lensSample(at + split * (2.0/3.0));
      vec3 y = lensSample(at + split * (1.0/3.0));
      vec3 g = lensSample(at);
      vec3 cyan = lensSample(at - split * (1.0/3.0));
      vec3 b = lensSample(at - split * (2.0/3.0));
      vec3 v = lensSample(at - split);
      vec3 lens = vec3((r.r+o.r+y.r)/3.5+v.r/7.0,
        o.g/7.0+(y.g+g.g+cyan.g)/3.5, (cyan.b+b.b+v.b)/3.0);
      lens += surfaceLight(ld, n, lc, .85 * activation, uPointer);
      selected = mix(selected, lens, activation);
    }
    c = mix(c, selected, lm);
  }
  fragColor = vec4(clamp(c, 0.0, 1.0) * mask, mask);
}`;

  const VERT = `#version 300 es
in vec2 aPos;
void main() { gl_Position = vec4(aPos, 0.0, 1.0); }`;

  /* ---------- lib/glass/dynamics.dart ---------- */
  class Spring {
    constructor() { this.value = 0; this.velocity = 0; this.target = 0; }
    get moving() { return Math.abs(this.velocity) > 0.025 || Math.abs(this.target - this.value) > 0.005; }
    step(dt, stiffness, damping) {
      this.velocity += ((this.target - this.value) * stiffness - this.velocity * damping) * dt;
      this.value += this.velocity * dt;
      if (!this.moving) this.snap(this.target);
    }
    snap(to) { this.value = this.target = to; this.velocity = 0; }
  }

  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));

  class Dynamics {
    constructor({ maxIndex = 4, index = 0, shapeElasticity = 1, onChange }) {
      this.maxIndex = maxIndex;
      this.shapeElasticity = shapeElasticity;
      this.onChange = onChange;
      this._x = new Spring(); this._y = new Spring(); this._press = new Spring();
      this._stretch = new Spring(); this._bendX = new Spring(); this._bendY = new Spring();
      this._itemWidth = 1;
      this._angle = 0;
      this._held = false;
      this._tapActive = false; this._tapPosition = false; this._tapInterrupted = false;
      this._heldSeconds = 0; this._tapSeconds = 0; this._tapLift = 0; this._tapFrom = 0; this._tapTo = 0;
      this.reduced = false;
      this.intensity = 1;
      this._raf = null; this._last = null;
      this._x.snap(index);
    }
    get _springs() { return [this._x, this._y, this._press, this._stretch, this._bendX, this._bendY]; }
    get isMoving() { return this._tapActive || this._springs.some((s) => s.moving); }
    get position() { return this._x.value / this._itemWidth; }
    get pressure() { return this.reduced ? 0 : clamp(this._press.value, 0, 1.16) * this.intensity; }
    get stretch() { return this.reduced ? 0 : clamp(this._stretch.value, -0.2, 0.34) * this.intensity; }
    get angle() { return this.reduced ? 0 : this._angle; }
    get bend() {
      return this.reduced ? [0, 0] : [this._bendX.value * this.intensity, this._bendY.value * this.intensity];
    }
    get energy() { const [bx, by] = this.bend; return Math.abs(this.stretch) + Math.hypot(bx, by) * 0.015; }
    get vertical() { return this.reduced ? 0 : this._y.value * this.intensity; }
    get speed() { return Math.hypot(this._x.velocity, this._y.velocity); }

    configure(itemWidth) {
      if (this._itemWidth === itemWidth) return;
      const ratio = itemWidth / this._itemWidth;
      this._x.value *= ratio; this._x.target *= ratio; this._x.velocity *= ratio;
      this._tapFrom *= ratio; this._tapTo *= ratio;
      this._itemWidth = itemWidth;
    }
    grab(pressure = 1) {
      this._tapInterrupted = this.isMoving;
      this._heldSeconds = 0;
      this._held = true;
      this._tapActive = this._tapPosition = false;
      this._x.target = this._x.value;
      this._press.target = pressure;
      this._wake();
    }
    dragTo(index, pullY = 0, pressure = 1) {
      this._tapActive = this._tapPosition = false;
      this._held = true;
      this._x.target = clamp(index, 0, this.maxIndex) * this._itemWidth;
      this._y.target = clamp(pullY, -10, 10);
      this._press.target = pressure;
      this._wake();
    }
    releaseTo(index) {
      this._tapActive = this._tapPosition = false;
      this._held = false;
      this._x.target = index * this._itemWidth;
      this._y.target = 0;
      this._press.target = 0;
      this._wake();
    }
    snapTo(index) {
      this._tapActive = this._tapPosition = false;
      this._held = false;
      this._x.snap(index * this._itemWidth);
      for (const s of [this._y, this._press, this._stretch, this._bendX, this._bendY]) s.snap(0);
      this._stop();
      this.onChange();
    }
    _wake() {
      if (this.reduced) { this.snapTo(this._x.target / this._itemWidth); return; }
      if (this._raf == null) { this._last = null; this._raf = requestAnimationFrame((t) => this._tick(t)); }
    }
    _stop() { if (this._raf != null) cancelAnimationFrame(this._raf); this._raf = null; this._last = null; }
    _tick(ts) {
      const dt = this._last == null ? 1 / 60 : (ts - this._last) / 1000;
      this._last = ts;
      this.advance(clamp(dt, 0, 0.08));
      this.onChange();
      if (this.isMoving) this._raf = requestAnimationFrame((t) => this._tick(t));
      else { this._raf = null; this._last = null; }
    }
    advance(dt) {
      let remaining = dt;
      const e = this.shapeElasticity;
      while (remaining > 1e-9) {
        const realStep = Math.min(remaining, 1 / 180);
        const h = realStep * (this._tapPosition ? 1.15 : 1);
        if (this._held) this._heldSeconds += realStep;
        if (this._tapActive) {
          this._tapSeconds += h;
          const t = clamp((this._tapSeconds - this._tapLift) / 0.28, 0, 1);
          this._x.target = this._tapFrom + (this._tapTo - this._tapFrom) * t * t * (3 - 2 * t);
          if (t === 1 && Math.abs(this._tapTo - this._x.value) < 0.4 && Math.abs(this._x.velocity) < 12) {
            this._tapActive = false;
            if (!this._held) this._press.target = 0;
          }
        }
        const damping = this._held ? 22 : 17;
        this._x.step(h, this._tapPosition ? 700 : 260, this._tapPosition ? 54 : damping);
        this._y.step(h, 260, damping);
        this._press.step(h, 310, this._tapPosition && !this._tapActive ? 24 : 18);
        if (this.speed > 16) this._angle = Math.atan2(this._y.velocity, this._x.velocity);
        this._stretch.target = Math.min(this.speed / 2400, 0.25) * e;
        this._stretch.step(h, this._tapPosition ? 300 : 230 / e, this._tapPosition ? 24 : 15 / e);
        this._bendX.target = clamp((this._x.target - this._x.value) * 0.12, -11, 11) * e;
        this._bendY.target = clamp((this._y.target - this._y.value) * 0.12, -11, 11) * e;
        this._bendX.step(h, this._tapPosition ? 300 : 190 / e, this._tapPosition ? 24 : 14 / e);
        this._bendY.step(h, 190 / e, 14 / e);
        remaining -= realStep;
      }
    }
  }

  /* ---------- lib/ios.dart IosSpring（Flutter SpringDescription.withDurationAndBounce） ---------- */
  class IosSpringValue {
    constructor(value, onChange) { this.value = value; this.velocity = 0; this.target = value; this.onChange = onChange; this._raf = null; }
    to(target, durationMs, bounce) {
      const d = durationMs / 1000;
      this.k = Math.pow((2 * Math.PI) / d, 2);
      this.c = (4 * Math.PI * (1 - bounce)) / d;
      this.target = target;
      if (this._raf == null) { this._last = null; this._raf = requestAnimationFrame((t) => this._tick(t)); }
    }
    _tick(ts) {
      const dt = this._last == null ? 1 / 60 : Math.min(0.05, (ts - this._last) / 1000);
      this._last = ts;
      for (let left = dt; left > 1e-9; left -= 1 / 240) {
        const h = Math.min(left, 1 / 240);
        this.velocity += ((this.target - this.value) * this.k - this.velocity * this.c) * h;
        this.value += this.velocity * h;
      }
      const done = Math.abs(this.velocity) < 0.002 && Math.abs(this.target - this.value) < 0.0005;
      if (done) { this.value = this.target; this.velocity = 0; }
      this.onChange(this.value);
      this._raf = done ? null : requestAnimationFrame((t) => this._tick(t));
    }
  }

  /* ---------- 线性/缓动补间：GlassBar 的 _show 控制器 ---------- */
  const easeInCubic = (t) => t * t * t;
  class Tween {
    constructor(value, onChange) { this.value = value; this.onChange = onChange; this._raf = null; }
    /** proportional 为真时像 Flutter 的 forward()：时长按剩余距离等比缩短；animateTo 给定时长则走满。 */
    animateTo(to, ms, curve = (t) => t, proportional = false) {
      if (this._raf != null) cancelAnimationFrame(this._raf);
      const from = this.value;
      if (ms <= 0 || from === to) { this.value = to; this.onChange(); this._raf = null; return; }
      const span = proportional ? ms * Math.abs(to - from) : ms;
      const start = performance.now();
      const frame = (now) => {
        const t = clamp((now - start) / span, 0, 1);
        this.value = from + (to - from) * curve(t);
        this.onChange();
        this._raf = t < 1 ? requestAnimationFrame(frame) : null;
      };
      this._raf = requestAnimationFrame(frame);
    }
  }

  /* ---------- 着色器程序 ---------- */
  function compile(gl) {
    const make = (type, src) => {
      const s = gl.createShader(type);
      gl.shaderSource(s, src);
      gl.compileShader(s);
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s) || 'shader');
      return s;
    };
    const prog = gl.createProgram();
    gl.attachShader(prog, make(gl.VERTEX_SHADER, VERT));
    gl.attachShader(prog, make(gl.FRAGMENT_SHADER, FRAG));
    gl.bindAttribLocation(prog, 0, 'aPos');
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(prog) || 'link');
    return prog;
  }

  function makeTexture(gl) {
    const t = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, t);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    return t;
  }

  const CTX_FILTER = (() => {
    try { const c = document.createElement('canvas').getContext('2d'); return c && 'filter' in c; } catch (_) { return false; }
  })();

  /** 一颗玻璃（底栏胶囊或圆钮）：host 是点按区域，画布向外多出 48dp 给透镜鼓出来。 */
  class GlassBar {
    constructor(opts) {
      Object.assign(this, opts);
      // host, items[{icon,label}], selected(null 表示只在按住时出现透镜), alwaysAccent, iconSize,
      // onTap(i), env: {dp(), theme(), scene(), dpr()}
      this.count = this.items.length;
      // 图标层透明度（App 的 contentOpacity）：收展时按 0.05 一档变，图集不用每帧重画。
      if (this.contentOpacity == null) this.contentOpacity = 1;
      this.fluid = new Dynamics({
        maxIndex: this.count - 1,
        index: this.selected ?? 0,
        shapeElasticity: 1.35,
        onChange: () => this.invalidate(),
      });
      this.show = new Tween(this.selected == null ? 0 : 1, () => this.invalidate());
      this.light = [40, 0];
      this.pointer = null;
      this.canvas = document.createElement('canvas');
      this.canvas.className = 'glass-canvas';
      this.canvas.setAttribute('aria-hidden', 'true');
      this.host.prepend(this.canvas);
      const gl = this.canvas.getContext('webgl2', { premultipliedAlpha: true, alpha: true, antialias: false, preserveDrawingBuffer: true });
      if (!gl) throw new Error('webgl2');
      this.gl = gl;
      this.prog = compile(gl);
      const buf = gl.createBuffer();
      gl.bindBuffer(gl.ARRAY_BUFFER, buf);
      gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
      gl.enableVertexAttribArray(0);
      gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
      this.tex = { scene: makeTexture(gl), tabs: makeTexture(gl), lens: makeTexture(gl) };
      this.loc = {};
      const n = gl.getProgramParameter(this.prog, gl.ACTIVE_UNIFORMS);
      for (let i = 0; i < n; i++) {
        const name = gl.getActiveUniform(this.prog, i).name;
        this.loc[name] = gl.getUniformLocation(this.prog, name);
      }
      this.atlasKey = null;
      this.sceneKey = null;
      this._raf = null;
      this._bind();
    }

    get w() { return this.host.offsetWidth / this.env.dp(); }
    get h() { return this.host.offsetHeight / this.env.dp(); }
    get itemWidth() { return (this.w - 8) / this.count; }

    setSelected(i) {
      const old = this.selected;
      this.selected = i;
      if (old === i || this.pointer != null) return;
      if (i == null) {
        this.show.animateTo(0, 160, easeInCubic, true);
      } else {
        if (this.show.value < 0.05) this.fluid.snapTo(i);
        this.fluid.releaseTo(i);
        this.show.animateTo(1, 160, undefined, true);
      }
    }

    sceneChanged() { this.sceneKey = null; this.invalidate(); }

    setContentOpacity(v) {
      const q = Math.round(clamp(v, 0, 1) * 20) / 20;
      if (q === this.contentOpacity) return;
      this.contentOpacity = q;
      this.invalidate();
    }

    /** 换图标（圆钮跟着标签换事做）；图集按新图标重画。 */
    setItems(items) {
      this.items = items;
      this.atlasKey = null;
      this.invalidate();
    }

    invalidate() {
      if (this._raf != null) return;
      this._raf = requestAnimationFrame(() => { this._raf = null; this.draw(); });
    }

    _local(e) {
      const r = this.host.getBoundingClientRect();
      const k = this.host.offsetWidth / Math.max(r.width, 1);
      const dp = this.env.dp();
      return [((e.clientX - r.left) * k) / dp, ((e.clientY - r.top) * k) / dp];
    }
    _position(x) { return (x - 4) / this.itemWidth - 0.5; }
    _index(x) { return clamp(Math.floor((x - 4) / this.itemWidth), 0, this.count - 1); }

    _bind() {
      const el = this.host;
      el.addEventListener('pointerdown', (e) => {
        if (this.pointer != null || (e.pointerType === 'mouse' && e.button !== 0)) return;
        this.fluid.configure(this.itemWidth);
        const p = this._local(e);
        this.pointer = e.pointerId;
        try { el.setPointerCapture(e.pointerId); } catch (_) { /* 合成事件没有真实指针 */ }
        this.start = p;
        this.startY = p[1];
        this.swiped = false;
        this.light = p;
        if (this.show.value < 0.05) this.fluid.snapTo(clamp(this._position(p[0]), 0, this.count - 1));
        this.show.animateTo(1, 160, undefined, true);
        this.fluid.grab();
        this.fluid.dragTo(this._position(p[0]));
        this.onPress?.(true);
      });
      el.addEventListener('pointermove', (e) => {
        if (e.pointerId !== this.pointer) return;
        const p = this._local(e);
        this.light = p;
        const dx = p[0] - this.start[0], dy = p[1] - this.start[1];
        if (Math.abs(dy) > 18 && Math.abs(dy) > Math.abs(dx)) this.swiped = true;
        this.fluid.dragTo(this._position(p[0]), (p[1] - this.startY) * 0.25);
      });
      const up = (e, cancelled) => {
        if (e.pointerId !== this.pointer) return;
        this.pointer = null;
        try { if (el.hasPointerCapture(e.pointerId)) el.releasePointerCapture(e.pointerId); } catch (_) { /* 同上 */ }
        this.onPress?.(false);
        if (cancelled) { this._settle(Math.round(clamp(this.fluid.position, 0, this.count - 1))); return; }
        const p = this._local(e);
        const target = this._index(p[0]);
        const inside = p[0] >= -24 && p[1] >= -24 && p[0] <= this.w + 24 && p[1] <= this.h + 24;
        this._settle(target);
        if (inside && !this.swiped) this.onTap(target);
      };
      el.addEventListener('pointerup', (e) => up(e, false));
      el.addEventListener('pointercancel', (e) => up(e, true));
    }

    _settle(target) {
      this.fluid.releaseTo(this.selected ?? target);
      if (this.selected == null) this.show.animateTo(0, 360, easeInCubic);
    }

    /* 普通态一行、选中态一行，和 App 的 _ensureAtlas 一样。 */
    _atlas(scale, theme) {
      const w = this.w, h = this.h;
      const key = [w, h, scale, theme.dark, this.alwaysAccent, this.contentOpacity, this.items.map((e) => e.icon + e.label).join()].join();
      if (this.atlasKey === key) return;
      this.atlasKey = key;
      const c = document.createElement('canvas');
      c.width = Math.ceil(w * scale);
      c.height = Math.ceil(h * 2 * scale);
      const ctx = c.getContext('2d');
      ctx.scale(scale, scale);
      ctx.globalAlpha = clamp(this.contentOpacity, 0, 1);
      const row = (accent) => {
        const color = accent || this.alwaysAccent ? theme.accent : theme.ink;
        const item = (w - 8) / this.count;
        ctx.fillStyle = color;
        this.items.forEach((entry, i) => {
          const center = 4 + (i + 0.5) * item;
          const size = this.iconSize;
          const top = entry.label ? h / 2 - 20 : (h - size) / 2;
          ctx.save();
          ctx.translate(center - size / 2, top);
          ctx.scale(size / 24, size / 24);
          ctx.fill(new Path2D(ICONS[entry.icon]));
          ctx.restore();
          if (!entry.label) return;
          ctx.font = `600 10.5px ${theme.font}`;
          ctx.textAlign = 'center';
          ctx.textBaseline = 'middle';
          ctx.fillText(entry.label, center, h / 2 + 7 + 10.5 * 1.1 / 2);
        });
      };
      row(false);
      ctx.translate(0, h);
      row(true);
      this._upload(this.tex.tabs, c);
    }

    /* 截下玻璃后面（外扩 48dp、裁到屏幕内）的画面：清晰一份给透镜，σ=6dp 模糊一份给底座。 */
    _scene(scale) {
      const src = this.env.scene();
      const dp = this.env.dp();
      const phone = this.env.phoneSize();
      const gx = this.env.offsetOf(this.host);
      const left = Math.max(-48, -gx[0] / dp), top = Math.max(-48, -gx[1] / dp);
      const right = Math.min(this.w + 48, phone[0] / dp - gx[0] / dp);
      const bottom = Math.min(this.h + 48, phone[1] / dp - gx[1] / dp);
      const rect = [left, top, right - left, bottom - top];
      const key = [src.key, scale, rect.map((v) => v.toFixed(2)).join()].join('|');
      if (this.sceneKey === key) return;
      this.sceneKey = key;
      this.capture = rect;
      const pw = Math.max(1, Math.round(rect[2] * scale)), ph = Math.max(1, Math.round(rect[3] * scale));
      const sharp = document.createElement('canvas');
      sharp.width = pw; sharp.height = ph;
      const sx = sharp.getContext('2d');
      const paint = (ctx, ox, oy, w, hgt) => {
        if (src.image) {
          // 截图按 object-fit: cover、顶端对齐铺满手机宽度；src.top 是取样条在整张截图里的起始行。
          const img = src.image;
          const k = (src.width || img.naturalWidth) / phone[0];
          const x0 = (gx[0] + rect[0] * dp) * k, y0 = (gx[1] + rect[1] * dp) * k - (src.top || 0);
          ctx.drawImage(img, x0, y0, rect[2] * dp * k, rect[3] * dp * k, ox, oy, w, hgt);
        } else {
          ctx.fillStyle = src.color;
          ctx.fillRect(ox, oy, w, hgt);
        }
      };
      paint(sx, 0, 0, pw, ph);
      this._upload(this.tex.lens, sharp);
      const sigma = 6 * scale;
      const pad = Math.ceil(sigma * 3);
      const blur = document.createElement('canvas');
      blur.width = pw; blur.height = ph;
      const bx = blur.getContext('2d');
      if (CTX_FILTER) {
        // 边缘按 TileMode.clamp 延伸，避免模糊把透明的外圈吸进来。
        const ext = document.createElement('canvas');
        ext.width = pw + pad * 2; ext.height = ph + pad * 2;
        const ex = ext.getContext('2d');
        ex.drawImage(sharp, pad, pad);
        ex.drawImage(sharp, 0, 0, pw, 1, pad, 0, pw, pad);
        ex.drawImage(sharp, 0, ph - 1, pw, 1, pad, ph + pad, pw, pad);
        ex.drawImage(ext, pad, 0, 1, ph + pad * 2, 0, 0, pad, ph + pad * 2);
        ex.drawImage(ext, pw + pad - 1, 0, 1, ph + pad * 2, pw + pad, 0, pad, ph + pad * 2);
        bx.filter = `blur(${sigma}px)`;
        bx.drawImage(ext, -pad, -pad);
      } else {
        // 不支持 ctx.filter（旧 Safari）：先缩小再放大近似高斯。
        const f = Math.max(1, sigma / 1.5);
        const tiny = document.createElement('canvas');
        tiny.width = Math.max(1, Math.round(pw / f)); tiny.height = Math.max(1, Math.round(ph / f));
        const tx = tiny.getContext('2d');
        tx.imageSmoothingQuality = 'high';
        tx.drawImage(sharp, 0, 0, tiny.width, tiny.height);
        bx.imageSmoothingQuality = 'high';
        bx.drawImage(tiny, 0, 0, pw, ph);
      }
      this._upload(this.tex.scene, blur);
    }

    _upload(tex, canvas) {
      const gl = this.gl;
      gl.bindTexture(gl.TEXTURE_2D, tex);
      gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, canvas);
    }

    draw() {
      const gl = this.gl;
      const dp = this.env.dp();
      const w = this.w, h = this.h;
      if (!(w > 0 && h > 0)) return;
      const devPerDp = (window.devicePixelRatio || 1) * dp;
      const inflate = 48;
      const cw = Math.round((w + inflate * 2) * devPerDp), ch = Math.round((h + inflate * 2) * devPerDp);
      if (this.canvas.width !== cw || this.canvas.height !== ch) {
        this.canvas.width = cw;
        this.canvas.height = ch;
      }
      const theme = this.env.theme();
      const texScale = clamp(devPerDp, 1, 2);
      this.fluid.configure(this.itemWidth);
      this.fluid.reduced = this.env.reduced;
      this._atlas(clamp(devPerDp, 1, 3), theme);
      this._scene(texScale);

      const item = this.itemWidth;
      const press = this.fluid.pressure, visible = this.show.value;
      const cx = 4 + (clamp(this.fluid.position, -0.12, this.count - 1 + 0.12) + 0.5) * item;
      const cy = h / 2 + this.fluid.vertical;
      const lw = item * (1 + 0.3 * press) * visible;
      const lh = (h - 8) * (1 + 0.39 * press) * visible;
      const along = 1 + this.fluid.stretch, across = 1 / along;
      const c = Math.cos(this.fluid.angle), s = Math.sin(this.fluid.angle);
      const a = along * c * c + across * s * s;
      const b = (along - across) * c * s;
      const d = along * s * s + across * c * c;
      const [bx, by] = this.fluid.bend;

      gl.viewport(0, 0, cw, ch);
      gl.clearColor(0, 0, 0, 0);
      gl.clear(gl.COLOR_BUFFER_BIT);
      gl.useProgram(this.prog);
      const L = this.loc;
      gl.uniform2f(L.uSize, w, h);
      gl.uniform4f(L.uCapture, ...this.capture);
      gl.uniform4f(L.uLens, cx - lw / 2, cy - lh / 2, lw, lh);
      gl.uniform2f(L.uPointer, this.light[0], this.light[1]);
      gl.uniform1f(L.uPress, press);
      gl.uniform1f(L.uDark, theme.dark ? 1 : 0);
      gl.uniform1f(L.uDockAmount, 24);
      gl.uniform1f(L.uDockHeight, 24);
      gl.uniform1f(L.uLensAmount, 14);
      gl.uniform1f(L.uLensHeight, 10);
      gl.uniform1f(L.uDispersion, 0.5);
      gl.uniform1f(L.uTint, theme.dark ? 0.52 : 0.6);
      gl.uniform1f(L.uCompare, 0);
      gl.uniform1f(L.uDpr, devPerDp);
      gl.uniform2f(L.uBend, bx, by);
      gl.uniform4f(L.uInverse, d, -b, -b, a);
      gl.uniform1f(L.uEnergy, this.fluid.energy);
      gl.uniform1f(L.uVertical, 0);
      gl.uniform3f(L.uNavBackground, ...theme.nav);
      gl.uniform1f(L.uCount, this.count);
      gl.uniform1f(L.uInflate, inflate);
      gl.uniform1f(L.uCanvasHeight, ch);
      [['uScene', this.tex.scene], ['uTabs', this.tex.tabs], ['uLensScene', this.tex.lens]].forEach(([name, t], i) => {
        gl.activeTexture(gl.TEXTURE0 + i);
        gl.bindTexture(gl.TEXTURE_2D, t);
        gl.uniform1i(L[name], i);
      });
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    }
  }

  window.GugaGlass = { GlassBar, IosSpringValue, ICONS, supported: () => {
    try { return !!document.createElement('canvas').getContext('webgl2'); } catch (_) { return false; }
  } };
})();
