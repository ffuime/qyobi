#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// 壁かけカレンダーの紙を、下から丸めながらリングの上へめくる。
/// page: 紙の位置と大きさ（x, y, 幅, 高さ）。progress: 0で閉じたまま、1でめくり終わり。dark: ダークモードなら1。
/// 折り目（line）が紙の下から上へ動き、折り目より下の紙は半径rの筒に巻きついてから、上へ平らに伸びる。
[[ stitchable ]] half4 sutionPageCurl(float2 position, SwiftUI::Layer layer,
                                      float4 page, float progress, float dark) {
    float x = position.x - page.x;
    float y = position.y - page.y;
    float w = page.z;
    float h = page.w;
    float p = clamp(progress, 0.0, 1.0);

    // めくり終わりに近づくと、裏返った紙はリングの向こうへ倒れて見えなくなる
    float leaving = smoothstep(0.62, 1.0, p);
    float r = max(0.16 * h * (1.0 - leaving), 0.5);
    float flap = max(0.55 * (1.0 - leaving), 0.001);

    float line = h * (1.0 - clamp(p / 0.62, 0.0, 1.0)) - 0.09 * sin(M_PI_F * p) * (x - w * 0.5);
    float rest = h - line;
    float d = y - line;
    float t = clamp(d / r, 0.0, 1.0);
    float angle = asin(t);
    bool insideX = x >= 0.0 && x <= w;

    // 下にある紙：まだめくれていない面と、筒の下側に見えている面
    half4 under = half4(0.0h);
    bool front = false;
    if (d <= 0.0 && y >= 0.0) {
        front = true;
        // 上端はリングが重なるので、下の紙（同じ白）に任せる
        if (y >= 12.0) { under = layer.sample(position); }
    } else if (d > 0.0 && d < r) {
        float s = r * angle;
        if (s <= rest) {
            front = true;
            under = layer.sample(float2(position.x, page.y + line + s));
            under.rgb *= half(1.0 - 0.3 * t * t);
        }
    }

    // 影：めくった紙の下と、裏返った紙の上端のまわり
    float bulge = rest >= r * M_PI_2_F ? r : r * sin(max(rest, 0.0) / r);
    float back = max(rest - M_PI_F * r, 0.0) * flap;
    float strength = smoothstep(0.0, 0.12, p) * (1.0 - smoothstep(0.85, 1.0, p));
    float shade = 0.0;
    if (insideX && y <= h) {
        if (d > 0.0 && !front) {
            shade = 0.28 * exp(-max(d - bulge, 0.0) / 22.0);
        } else if (d <= 0.0 && back > 0.0) {
            shade = 0.12 * exp(-max(-d - back, 0.0) / 8.0);
        }
    }
    half shadow = half(shade * strength);
    // 黒を重ねる（乗算済みアルファ）
    under = half4(under.rgb * (1.0h - shadow), under.a + shadow * (1.0h - under.a));

    // 裏の白い面：筒の上側と、上へ伸びた平らなところ
    float s = -1.0;
    float light = 1.0;
    if (d <= 0.0) {
        s = M_PI_F * r - d / flap;
        light = 1.0 - 0.10 * clamp(-d / max(back, 1.0), 0.0, 1.0);
    } else if (d <= r) {
        s = r * (M_PI_F - angle);
        light = 1.0 - 0.26 * t * t;
    }
    if (s >= 0.0 && s <= rest + 1.0) {
        // 手前に浮いているぶん、少し広がって見える
        float lift = 1.0 + 0.05 * (1.0 - leaving) * clamp(rest / h, 0.0, 1.0);
        float sx = page.x + w * 0.5 + (x - w * 0.5) / lift;
        half alpha = layer.sample(float2(sx, page.y + line + s)).a;
        half base = dark > 0.5 ? 0.25h : 0.985h;
        half value = base * half(light * (1.0 - 0.12 * leaving));
        under = half4(half3(value) * alpha + under.rgb * (1.0h - alpha), alpha + under.a * (1.0h - alpha));
    }
    return under;
}
