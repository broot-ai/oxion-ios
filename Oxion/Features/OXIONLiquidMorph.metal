#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// OXIONLiquidMorphShader — слияние аватарки с Dynamic Island.
// Обе формы описаны полями расстояний (SDF): капсула островка и круг аватарки.
// Их объединяет smooth-min — между ними вырастает гладкий «мост» без шва (метаболы).
// Внутри общей формы: фото аватарки с преломлением у краёв, тёмное стекло у островка,
// блики по нормали поверхности, затемнение кромки и тонкий лаймовый свет снизу островка.

// расстояние до скруглённого прямоугольника (c — центр, b — полуразмеры, r — радиус)
static float oxSdRoundBox(float2 p, float2 c, float2 b, float r) {
    float2 q = abs(p - c) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

static float oxSdCircle(float2 p, float2 c, float r) {
    return length(p - c) - r;
}

// полиномиальный smooth-min: k — ширина «перемычки»; h — кому принадлежит точка (0 — круг, 1 — островок)
static float2 oxSmin(float a, float b, float k) {
    if (k < 0.0001) { return float2(min(a, b), a < b ? 0.0 : 1.0); }
    float h = clamp(0.5 + 0.5 * (a - b) / k, 0.0, 1.0);
    return float2(mix(a, b, h) - k * h * (1.0 - h), h);
}

static float2 oxField(float2 p, float4 island, float3 avatar, float k) {
    float di = oxSdRoundBox(p, island.xy, island.zw, island.w);
    float da = oxSdCircle(p, avatar.xy, avatar.z);
    return oxSmin(da, di, k);
}

// island: центр (xy) и полуразмеры (zw); avatar: центр (xy) и радиус (z)
// progress: 0 — две отдельные формы, 1 — одна; k — гладкость слияния; darkness — насколько фото «уходит» в стекло
[[ stitchable ]] half4 oxLiquidMorph(float2 pos, SwiftUI::Layer layer,
                                    float4 island, float3 avatar, float k, float progress, float darkness) {
    float2 f = oxField(pos, island, avatar, k);
    float d = f.x;
    float own = f.y;            // 0 — ближе к аватарке, 1 — к островку
    // мягкий край в 1 точку — без «лесенки»
    float alpha = clamp(0.5 - d, 0.0, 1.0);
    if (alpha <= 0.0) { return half4(0.0); }

    // нормаль поверхности по градиенту поля
    float e = 0.75;
    float dx = oxField(pos + float2(e, 0), island, avatar, k).x - oxField(pos - float2(e, 0), island, avatar, k).x;
    float dy = oxField(pos + float2(0, e), island, avatar, k).x - oxField(pos - float2(0, e), island, avatar, k).x;
    float2 n = normalize(float2(dx, dy) + 1e-5);

    // толщина стекла: у кромки стекло «загибается» — там сильнее преломление и блики
    float depth = clamp(-d / 10.0, 0.0, 1.0);
    float rim = 1.0 - smoothstep(0.0, 1.0, depth);

    // преломление: фото у края тянется внутрь, как сквозь линзу; в «мосте» — сильнее
    float refr = (3.0 + 9.0 * progress) * rim * rim;
    float2 src = pos - n * refr;
    // мост между формами: берём фото с ближайшей точки круга — фото «перетекает» в островок
    float2 toA = src - avatar.xy;
    float la = length(toA);
    if (la > avatar.z - 0.5) { src = avatar.xy + toA / max(la, 1e-4) * max(avatar.z - 1.5, 0.0); }
    half4 photo = layer.sample(src);

    // цвет стекла: почти чёрный, как настоящий островок
    half3 glass = half3(0.012, 0.013, 0.014);
    // доля фото: внутри аватарки и пока не слились; у островка — стекло
    float photoW = (1.0 - own) * (1.0 - darkness) * float(photo.a);
    half3 col = mix(glass, photo.rgb / max(photo.a, half(0.001)), half(photoW));
    // фото темнеет и теряет насыщенность по мере погружения в стекло
    float lum = dot(float3(col), float3(0.299, 0.587, 0.114));
    col = mix(col, half3(lum), half(0.35 * darkness));
    col *= half(1.0 - 0.55 * darkness * (1.0 - own));

    // мягкое затемнение кромки (объём)
    col *= half(1.0 - 0.28 * rim * (0.4 + 0.6 * progress));

    // блики: свет сверху-слева по нормали, узкая полоса на кромке
    float2 L = normalize(float2(-0.55, -0.85));
    float spec = pow(max(dot(n, L), 0.0), 6.0) * rim;
    float spec2 = pow(max(dot(n, -L), 0.0), 10.0) * rim * 0.35;
    col += half3(spec * (0.42 + 0.25 * progress) + spec2 * 0.5);

    // тонкий лаймовый свет снизу островка — фирменный акцент, только во время слияния
    float bridge = smoothstep(0.15, 0.6, progress) * (1.0 - smoothstep(0.9, 1.0, progress));
    float under = max(dot(n, float2(0.0, 1.0)), 0.0) * rim * own;
    col += half3(0.698, 0.933, 0.216) * half(0.45 * under * under * bridge);

    return half4(col * half(alpha), half(alpha));
}
