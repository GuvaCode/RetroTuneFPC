unit shaders;

{$mode objfpc}{$H+}

interface

const
  SHADER_CUBE =
  '#version 330' + #10 +
  '' + #10 +
  '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
  '' + #10 +
  '// Входные переменные от raylib' + #10 +
  'in vec2 fragCoord;' + #10 +
  'out vec4 fragColor;' + #10 +
  '' + #10 +
  '// Uniform-переменные ShaderToy' + #10 +
  'uniform float iTime;        // shader playback time (s)' + #10 +
  'uniform sampler2D iChannel0;' + #10 +
  'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
  'uniform vec4 iMouse;        // mouse pixel coords' + #10 +
  '' + #10 +
  '#define T iTime' + #10 +
  '#define PI 3.1415926' + #10 +
  '#define TAU 6.283185' + #10 +
  '#define S smoothstep' + #10 +
  '#define s1(v) (sin(v)*.5+.5)' + #10 +
  'const float EPSILON = 1e-3;' + #10 +
  '' + #10 +
  'float freqs[16];' + #10 +
  'float freq = 0.;' + #10 +
  '' + #10 +
  'mat2 rotate(float a){' + #10 +
  '  float s = sin(a);' + #10 +
  '  float c = cos(a);' + #10 +
  '  return mat2(c,-s,s,c);' + #10 +
  '}' + #10 +
  'float sdBoxFrame( vec3 p, vec3 b, float e )' + #10 +
  '{' + #10 +
  '       p = abs(p  )-b;' + #10 +
  '  vec3 q = abs(p+e)-e;' + #10 +
  '  return min(min(' + #10 +
  '      length(max(vec3(p.x,q.y,q.z),0.0))+min(max(p.x,max(q.y,q.z)),0.0),' + #10 +
  '      length(max(vec3(q.x,p.y,q.z),0.0))+min(max(q.x,max(p.y,q.z)),0.0)),' + #10 +
  '      length(max(vec3(q.x,q.y,p.z),0.0))+min(max(q.x,max(q.y,p.z)),0.0));' + #10 +
  '}' + #10 +
  '' + #10 +
  'void mainImage(out vec4 O, in vec2 I){' + #10 +
  '  vec2 R = iResolution.xy;' + #10 +
  '  vec2 uv = (I*2.-R)/R.y;' + #10 +
  '  vec2 m = (iMouse.xy*2.-R)/R * PI * 2.;' + #10 +
  '' + #10 +
  '  O.rgb *= 0.;' + #10 +
  '  O.a = 1.;' + #10 +
  '' + #10 +
  '  // https://www.shadertoy.com/view/4slGz4' + #10 +
  '  // pow -- 加强局部特征区分' + #10 +
  '  // s*  -- 增强整体特征' + #10 +
  '  // .3* -- 获取低频部分,.3是大概的范围' + #10 +
  '  for( int i=0; i<16; i++ ){' + #10 +
  '    freqs[i] = //clamp(' + #10 +
  '                    2.*pow(' + #10 +
  '                            texture(' + #10 +
  '                                    iChannel0,' + #10 +
  '                                    vec2( 0.05 + 0.3*float(i)/16.0, 0.25 ) ).x,' + #10 +
  '                            3.0 );' + #10 +
  '                    //,0.0, 1.0 );' + #10 +
  '    freq += freqs[i]/16.;' + #10 +
  '  }' + #10 +
  '' + #10 +
  '  vec3 ro = vec3(0.,0.,-10.);' + #10 +
  '  vec3 rd = normalize(vec3(uv, 1.));' + #10 +
  '' + #10 +
  '  float z = .1;' + #10 +
  '' + #10 +
  '' + #10 +
  ' // float f = freqs[3];' + #10 +
  '  float f = freq;' + #10 +
  '' + #10 +
  '  float ang = mix(T, T+f*2., .6);' + #10 +
  '  //float ang = T+f*10.;' + #10 +
  '  mat2 mx = rotate(ang);' + #10 +
  '  mat2 my = rotate(ang);' + #10 +
  '' + #10 +
  '' + #10 +
  '  vec3 col = vec3(0);' + #10 +
  '  float i=0.;' + #10 +
  '  while(i++<80.){' + #10 +
  '    vec3 p = ro + rd * z;' + #10 +
  '' + #10 +
  '    p.xz *= mx;' + #10 +
  '    p.yz *= my;' + #10 +
  '' + #10 +
  '    p /= (.8+f*1.);' + #10 +
  '' + #10 +
  '' + #10 +
  '    float d = sdBoxFrame(p, vec3(4.), .5);' + #10 +
  '    d = abs(d)*.3 + .01;' + #10 +
  '' + #10 +
  '    float range = 4.*freq+.0;' + #10 +
  '    float glow = S(range,0.,abs(p.y)) + S(range,0.,abs(p.x)) + S(range,0.,abs(p.z));' + #10 +
  '    glow = glow*50.+1.;' + #10 +
  '    col += s1(vec3(3,2,1)+freq*1.+dot(abs(p), vec3(.2)))*glow/d;' + #10 +
  '' + #10 +
  '    z += d;' + #10 +
  '  }' + #10 +
  '' + #10 +
  '  col = tanh(col / 5e2);' + #10 +
  '' + #10 +
  '  O.rgb = col;' + #10 +
  '}' + #10 +
  '' + #10 +
  '' + #10 +
  '// Главная функция, которую вызывает raylib' + #10 +
  'void main()' + #10 +
  '{' + #10 +
  '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
  '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
  '}'
  ;

  SHADER_MAZUTA =
  '#version 330' + #10 +
  '' + #10 +
  '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
  '' + #10 +
  '// Входные переменные от raylib' + #10 +
  'in vec2 fragCoord;' + #10 +
  'out vec4 fragColor;' + #10 +
  '' + #10 +
  '// Uniform-переменные ShaderToy' + #10 +
  'uniform float iTime;        // shader playback time (s)' + #10 +
  'uniform sampler2D iChannel0;' + #10 +
  'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
  '' + #10 +
  '#define time iTime' + #10 +
  '#define saturate(x) clamp(x, 0., 1.)' + #10 +
  '#define PI acos(-1.)' + #10 +
  '#define TAU (2. * PI)' + #10 +
  '#define beat (time * 114. / 60.)' + #10 +
  '#define VOL 0.' + #10 +
  '#define SOL 1.' + #10 +
  '#define beatTau (beat * TAU)' + #10 +
  '' + #10 +
  'float fft(float d) { return texture(iChannel0, vec2(fract(d), 0)).r * 0.4; }' + #10 +
  '' + #10 +
  'float ffts(float d) { return texture(iChannel0, vec2(fract(d), 1)).r * 0.4; }' + #10 +
  '' + #10 +
  'float sdBox(vec3 p, vec3 b) {' + #10 +
  '    vec3 q = abs(p) - b;' + #10 +
  '    return length(max(q, vec3(0))) + min(0., max(q.x, max(q.y, q.z)));' + #10 +
  '}' + #10 +
  '' + #10 +
  'void U(inout vec4 m, float d, float a, float b, float c) {' + #10 +
  '    if (d < m.x) m = vec4(d, a, b, c);' + #10 +
  '}' + #10 +
  '' + #10 +
  'vec3 pal(float a) { return vec3(0.5) + vec3(0.5) * cos(TAU * (a + vec3(0, 1, 2) / 3.)); }' + #10 +
  '' + #10 +
  'void rot(inout vec2 p, float a) { p *= mat2(cos(a), sin(a), sin(-a), cos(a)); }' + #10 +
  '' + #10 +
  'vec4 map(vec3 p) {' + #10 +
  '    vec4 m = vec4(1, VOL, 0, 0);' + #10 +
  '    vec3 pos = p;' + #10 +
  '    vec3 id = abs(pos);' + #10 +
  '' + #10 +
  '    float a = 1. + 5. * ffts(0.01);' + #10 +
  '    p = mod(p, a) - 0.5 * a;' + #10 +
  '' + #10 +
  '    float b = 1.4;' + #10 +
  '    float s = 1.;' + #10 +
  '' + #10 +
  '    for (int i = 0; i < 5; i++) {' + #10 +
  '        p = abs(p) - 0.5;' + #10 +
  '        rot(p.xz, -0.5);' + #10 +
  '        p = abs(p) - 0.4;' + #10 +
  '        rot(p.zy, -0.2);' + #10 +
  '' + #10 +
  '        s *= b;' + #10 +
  '        p *= b;' + #10 +
  '    }' + #10 +
  '' + #10 +
  '    float d = pow(fract(id.x * 5.), 0.5);' + #10 +
  '' + #10 +
  '    U(m, sdBox(p, vec3(2, 0.1, 0.1)) / s, SOL, 1., pos.x * 10.);' + #10 +
  '    U(m, sdBox(p, vec3(2, 0.2, 0.1)) / s, VOL, 10. * fft(d), d);' + #10 +
  '    U(m, sdBox(p, vec3(0.3, 5, 0.1)) / s, VOL, 50. * fft(d), d);' + #10 +
  '' + #10 +
  '    return m;' + #10 +
  '}' + #10 +
  '' + #10 +
  'void mainImage( out vec4 fragColor, in vec2 fragCoord ) {' + #10 +
  '    vec2 uv = vec2(fragCoord.x / iResolution.x, fragCoord.y / iResolution.y);' + #10 +
  '    uv -= 0.5;' + #10 +
  '    uv /= vec2(iResolution.y / iResolution.x, 1);' + #10 +
  '' + #10 +
  '    vec3 col = vec3(0);' + #10 +
  '' + #10 +
  '    vec3 ro = vec3(0, 0, time);' + #10 +
  '    vec3 ray = vec3(uv, 1);' + #10 +
  '    rot(ray.xy, TAU * 2.313 * floor(beat));' + #10 +
  '    ray = normalize(ray);' + #10 +
  '' + #10 +
  '    float t = 0.;' + #10 +
  '    for (int i = 0; i < 100; i++) {' + #10 +
  '        vec3 p = ro + ray * t;' + #10 +
  '        vec4 m = map(p);' + #10 +
  '        float d = m.x;' + #10 +
  '' + #10 +
  '        if (m.y == SOL) {' + #10 +
  '            t += d;' + #10 +
  '            if (d < 0.01) {' + #10 +
  '                col += 0.01 * float(i);' + #10 +
  '                break;' + #10 +
  '            }' + #10 +
  '        } else {' + #10 +
  '            t += abs(d) * 0.5 + 0.01;' + #10 +
  '            col += saturate(0.0002 * pal(m.w) * m.z / abs(d));' + #10 +
  '        }' + #10 +
  '    }' + #10 +
  '' + #10 +
  '    vec2 uv2 = saturate(abs(uv));' + #10 +
  '' + #10 +
  '    float wave = fft(uv2.x * 1.) - uv2.y;' + #10 +
  '' + #10 +
  '    col = mix(vec3(0), col, exp(-1. * t));' + #10 +
  '' + #10 +
  '    float b = mod(beat, 4.);' + #10 +
  '' + #10 +
  '    if (b < 1.) {' + #10 +
  '        col += 5. * wave;' + #10 +
  '    } else if (b < 2.) {' + #10 +
  '        col += -100. * wave;' + #10 +
  '    } else if (b < 3.) {' + #10 +
  '        rot(uv, TAU * exp(-8. * mod(beat, 1.)) / 4.);' + #10 +
  '        float d = abs(uv.x) + abs(uv.y);' + #10 +
  '' + #10 +
  '        d = mod(d * 4., 0.5);' + #10 +
  '' + #10 +
  '        float th = exp(-4. * mod(beat, 1.));' + #10 +
  '' + #10 +
  '        if (d < th - 0.1 && d < th) {' + #10 +
  '            col += -100. * wave;' + #10 +
  '        } else {' + #10 +
  '            col += 5. * wave;' + #10 +
  '        }' + #10 +
  '    } else {' + #10 +
  '        col += 10. * wave;' + #10 +
  '    }' + #10 +
  '' + #10 +
  '    fragColor = vec4(col, 1);' + #10 +
  '}' + #10 +
  '' + #10 +
  '' + #10 +
  '// Главная функция, которую вызывает raylib' + #10 +
  'void main()' + #10 +
  '{' + #10 +
  '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
  '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
  '}'
  ;

  SHADER_UV =
  '#version 330' + #10 +
  '' + #10 +
  '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
  '' + #10 +
  '// Входные переменные от raylib' + #10 +
  'in vec2 fragCoord;' + #10 +
  'out vec4 fragColor;' + #10 +
  '' + #10 +
  '// Uniform-переменные ShaderToy' + #10 +
  'uniform float iTime;        // shader playback time (s)' + #10 +
  'uniform sampler2D iChannel0;' + #10 +
  'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
  '' + #10 +
  'vec3 B2_spline(vec3 x) { // returns 3 B-spline functions of degree 2' + #10 +
  '    vec3 t = 3.0 * x;' + #10 +
  '    vec3 b0 = step(0.0, t)     * step(0.0, 1.0-t);' + #10 +
  '	vec3 b1 = step(0.0, t-1.0) * step(0.0, 2.0-t);' + #10 +
  '	vec3 b2 = step(0.0, t-2.0) * step(0.0, 3.0-t);' + #10 +
  '	return 0.5 * (' + #10 +
  '    	b0 * pow(t, vec3(2.0)) +' + #10 +
  '    	b1 * (-2.0*pow(t, vec3(2.0)) + 6.0*t - 3.0) +' + #10 +
  '    	b2 * pow(3.0-t,vec3(2.0))' + #10 +
  '    );' + #10 +
  '}' + #10 +
  '' + #10 +
  'void mainImage( out vec4 fragColor, in vec2 fragCoord )' + #10 +
  '{' + #10 +
  '    // create pixel coordinates' + #10 +
  '	vec2 uv = fragCoord.xy / iResolution.xy;' + #10 +
  '' + #10 +
  '    float fVBars = 100.;' + #10 +
  '    float fHSpacing = 1.00;' + #10 +
  '' + #10 +
  '' + #10 +
  '    float x = floor(uv.x * fVBars)/fVBars;' + #10 +
  '    float fSample = texture( iChannel0, vec2(abs(2.0 * x - 1.0), 0.25)).x;' + #10 +
  '' + #10 +
  '    float squarewave = sign(mod(uv.x, 1.0/fVBars)-0.004);' + #10 +
  '	float fft = squarewave * fSample* 0.5;' + #10 +
  '' + #10 +
  '    float fHBars = 100.0;' + #10 +
  '    float fVSpacing = 0.180;' + #10 +
  '    float fVFreq = (uv.y * 3.14);' + #10 +
  '	fVFreq = sign(sin(fVFreq * fHBars)+1.0-fVSpacing);' + #10 +
  '' + #10 +
  '    vec2 centered = vec2(1.0) * uv - vec2(1.0);' + #10 +
  '    float t = iTime / 100.0;' + #10 +
  '    float polychrome = 1.0;' + #10 +
  '    vec3 spline_args = fract(vec3(polychrome*uv.x-t) + vec3(0.0, -1.0/3.0, -2.0/3.0));' + #10 +
  '    vec3 spline = B2_spline(spline_args);' + #10 +
  '' + #10 +
  '    float f = abs(centered.y);' + #10 +
  '    vec3 base_color  = vec3(1.0, 1.0, 1.0) - f*spline;' + #10 +
  '    vec3 flame_color = pow(base_color, vec3(3.0));' + #10 +
  '' + #10 +
  '    float tt = 0.3 - uv.y;' + #10 +
  '    float df = sign(tt);' + #10 +
  '    df = (df + 1.0)/0.5;' + #10 +
  '    vec3 col = flame_color * vec3(1.0 - step(fft, abs(0.3-uv.y))) * vec3(fVFreq);' + #10 +
  '    col -= col * df * 0.180;' + #10 +
  '' + #10 +
  '	// output final color' + #10 +
  '	fragColor = vec4(col,1.0);' + #10 +
  '}' + #10 +
  '' + #10 +
  '' + #10 +
  '// Главная функция, которую вызывает raylib' + #10 +
  'void main()' + #10 +
  '{' + #10 +
  '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
  '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
  '}'
  ;

  SHADER_CIRCLE =
  '#version 330' + #10 +
  '' + #10 +
  '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
  '' + #10 +
  '// Входные переменные от raylib' + #10 +
  'in vec2 fragCoord;' + #10 +
  'out vec4 fragColor;' + #10 +
  '' + #10 +
  '// Uniform-переменные ShaderToy' + #10 +
  'uniform float iTime;        // shader playback time (s)' + #10 +
  'uniform sampler2D iChannel0;' + #10 +
  'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
  '' + #10 +
  'float rand(float co) { return fract(sin(co*(91.3458)) * 47453.5453); }' + #10 +
  'float rand(vec2 co){ return fract(sin(dot(co.xy ,vec2(12.9898,78.233))) * 43758.5453); }' + #10 +
  'float rand(vec3 co){ return rand(co.xy+rand(co.z)); }' + #10 +
  '' + #10 +
  'vec3 palette(float t) {' + #10 +
  '    vec3 a = vec3(0.500, 0.500, 0.500);' + #10 +
  '    vec3 b = vec3(0.500, 0.500, 0.500);' + #10 +
  '    vec3 c = vec3(1.000, 1.000, 1.000);' + #10 +
  '    vec3 d = vec3(0.000, 0.333, 0.667);' + #10 +
  '    return a + b * cos(6.28318 * (c * t + d));' + #10 +
  '}' + #10 +
  '' + #10 +
  'void mainImage( out vec4 fragColor, in vec2 fragCoord )' + #10 +
  '{' + #10 +
  '    // Normalized pixel coordinates (from 0 to 1)' + #10 +
  '    vec2 uv = (fragCoord * 2.0 - iResolution.xy) / iResolution.y;' + #10 +
  '    vec2 uv0 = uv;' + #10 +
  '' + #10 +
  '    uv0 += vec2(sin(iTime * 0.6) * 0.5, cos(iTime * 0.5) * 0.5);' + #10 +
  '    uv += vec2(cos(iTime * 0.3) * 0.1, sin(iTime * 0.2) * 0.1);' + #10 +
  '    uv *= (sin(iTime * 0.1) + 1.0) / 20.0 + 0.1;' + #10 +
  '' + #10 +
  '    float sum = 0.0;' + #10 +
  '    int count = 0;' + #10 +
  '    for(float i = 0.001; i < 0.02; i += 1.0/1024.0) {' + #10 +
  '        sum += texture(iChannel0, vec2(i, 0.25)).x;' + #10 +
  '        count++;' + #10 +
  '    }' + #10 +
  '    float average = sum/float(count);' + #10 +
  '    float hit = max(average - 0.8, 0.0);' + #10 +
  '' + #10 +
  '    float d = length(uv);' + #10 +
  '    d -= average * 0.04;' + #10 +
  '' + #10 +
  '    vec3 col = palette(length(uv0) * 0.2 - iTime * 0.1);' + #10 +
  '    col += rand(uv0) * 4.0 * hit;' + #10 +
  '' + #10 +
  '    d = sin(d * 8.0 + iTime + cos(iTime * d)) / 8.0;' + #10 +
  '    d = abs(d);' + #10 +
  '' + #10 +
  '    d = (0.02 + hit * 0.02) / d;' + #10 +
  '' + #10 +
  '    col *= d;' + #10 +
  '' + #10 +
  '    // Output to screen' + #10 +
  '    fragColor = vec4(col, 1.0);' + #10 +
  '}' + #10 +
  '' + #10 +
  '' + #10 +
  '// Главная функция, которую вызывает raylib' + #10 +
  'void main()' + #10 +
  '{' + #10 +
  '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
  '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
  '}'
  ;

  SHADER_ECLIPSE =
  '#version 330' + #10 +
  '' + #10 +
  '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
  '' + #10 +
  '// Входные переменные от raylib' + #10 +
  'in vec2 fragCoord;' + #10 +
  'out vec4 fragColor;' + #10 +
  '' + #10 +
  '// Uniform-переменные ShaderToy' + #10 +
  'uniform float iTime;        // shader playback time (s)' + #10 +
  'uniform sampler2D iChannel0;' + #10 +
  'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
  '' + #10 +
  '// credit: https://www.shadertoy.com/view/4tGXzt' + #10 +
  '// and: https://www.shadertoy.com/view/MfjSWm' + #10 +
  '// Modified by ArthurTent for ShaderAmp' + #10 +
  '// Created by DuckMonster and ivaniceberg' + #10 +
  '// License Creative Commons Attribution-NonCommercial-ShareAlike 3.0 Unported License.' + #10 +
  '// https://creativecommons.org/licenses/by-nc-sa/3.0/' + #10 +
  '// You can run this visualization with ANY music soon with ShaderAmp' + #10 +
  '// ShaderAmp on Github: https://github.com/ArthurTent/ShaderAmp' + #10 +
  '// ShaderAmp on Chrome Web Store: https://chromewebstore.google.com/detail/shaderamp/pbgkhemojiabmajgkcgjelgpnpoddcgl' + #10 +
  '' + #10 +
  '#define BEATMOVE 1' + #10 +
  '' + #10 +
  'const float FREQ_RANGE = 64.0;' + #10 +
  'const float PI = 3.1415;' + #10 +
  'const float RADIUS = 0.9;' + #10 +
  'const float BRIGHTNESS = 0.2;' + #10 +
  'const float SPEED = 0.5;' + #10 +
  '' + #10 +
  '//convert HSV to RGB' + #10 +
  'vec3 hsv2rgb(vec3 c){' + #10 +
  '    vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);' + #10 +
  '    vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);' + #10 +
  '    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);' + #10 +
  '}' + #10 +
  '' + #10 +
  'float luma(vec3 color) {' + #10 +
  '  return dot(color, vec3(0.299, 0.587, 0.114));' + #10 +
  '}' + #10 +
  '' + #10 +
  'float getfrequency(float x) {' + #10 +
  '	return texture(iChannel0, vec2(floor(x * FREQ_RANGE + 1.0) / FREQ_RANGE, 0.25)).x + 0.06;' + #10 +
  '}' + #10 +
  '' + #10 +
  'float getfrequency_smooth(float x) {' + #10 +
  '	float index = floor(x * FREQ_RANGE) / FREQ_RANGE;' + #10 +
  '    float next = floor(x * FREQ_RANGE + 1.0) / FREQ_RANGE;' + #10 +
  '	return mix(getfrequency(index), getfrequency(next), smoothstep(0.0, 1.0, fract(x * FREQ_RANGE)));' + #10 +
  '}' + #10 +
  '' + #10 +
  'float getfrequency_blend(float x) {' + #10 +
  '    return mix(getfrequency(x), getfrequency_smooth(x), 0.5);' + #10 +
  '}' + #10 +
  '' + #10 +
  'vec3 doHalo(vec2 fragment, float radius) {' + #10 +
  '	float dist = length(fragment);' + #10 +
  '	float ring = 1.0 / abs(dist - radius);' + #10 +
  '' + #10 +
  '	float b = dist < radius ? BRIGHTNESS * 0.3 : BRIGHTNESS;' + #10 +
  '' + #10 +
  '	vec3 col = vec3(0.0);' + #10 +
  '' + #10 +
  '	float angle = atan(fragment.x, fragment.y);' + #10 +
  '	col += hsv2rgb( vec3( ( angle + iTime * 0.25 ) / (PI * 2.0), 1.0, 1.0 ) ) * ring * b;' + #10 +
  '' + #10 +
  '	float frequency = max(getfrequency_blend(abs(angle / PI)) - 0.02, 0.0);' + #10 +
  '	col *= frequency;' + #10 +
  '' + #10 +
  '	// Black halo' + #10 +
  '	col *= smoothstep(radius * 0.5, radius, dist);' + #10 +
  '' + #10 +
  '	return col;' + #10 +
  '}' + #10 +
  '' + #10 +
  'vec3 doLine(vec2 fragment, float radius, float x) {' + #10 +
  '	vec3 col = hsv2rgb(vec3(x * 0.23 + iTime * 0.12, 1.0, 1.0));' + #10 +
  '' + #10 +
  '	float freq = abs(fragment.x * 0.5);' + #10 +
  '' + #10 +
  '	col *= (1.0 / abs(fragment.y)) * BRIGHTNESS * getfrequency(freq);' + #10 +
  '    float aTime = sin(iTime*getfrequency_blend(0.1)*50.);' + #10 +
  '    col = col * smoothstep(radius, radius * (.95*(3.5*getfrequency_blend(.5))), abs(fragment.x));' + #10 +
  '' + #10 +
  '    /*if (aTime>0.8){' + #10 +
  '        col = col * smoothstep(radius, radius * (1.8*(5.*getfrequency_blend(.5))), abs(fragment.x));' + #10 +
  '    }else{' + #10 +
  '        //col=vec3(1.);' + #10 +
  '        col = col * smoothstep(radius, radius * (.1+(5.*getfrequency_blend(.5))), abs(fragment.x));' + #10 +
  '    }' + #10 +
  '    */' + #10 +
  '' + #10 +
  '' + #10 +
  '	return col;' + #10 +
  '}' + #10 +
  '' + #10 +
  '' + #10 +
  'void mainImage( out vec4 fragColor, in vec2 fragCoord ) {' + #10 +
  '    vec2 fragPos = fragCoord / iResolution.xy;' + #10 +
  '	fragPos = (fragPos - 0.5) * 2.0;' + #10 +
  '    fragPos.x *= iResolution.x / iResolution.y;' + #10 +
  '    fragPos *=1.5;' + #10 +
  '    //fragPos *=1.5+getfrequency(fragPos.x*fragPos.y/2.);' + #10 +
  '    //fragPos*= (.6 + 5.*getfrequency(2.));' + #10 +
  '    fragPos *= (0.2+(.6 + 5.*getfrequency(2.)) * smoothstep(0.1,0.9,.54));' + #10 +
  '' + #10 +
  '' + #10 +
  '	vec3 color = vec3(0.0134, 0.052, 0.1);' + #10 +
  '	color += doHalo(fragPos, RADIUS);' + #10 +
  '' + #10 +
  '    float c = cos(iTime * SPEED);' + #10 +
  '    float s = sin(iTime * SPEED);' + #10 +
  '    vec2 rot = mat2(c,s,-s,c) * fragPos;' + #10 +
  '	color += doLine(rot, RADIUS, rot.x);' + #10 +
  '' + #10 +
  '	color += max(luma(color) - 1.0, 0.0);' + #10 +
  '' + #10 +
  '	fragColor = vec4(color, 1.0);' + #10 +
  '}' + #10 +
  '' + #10 +
  '' + #10 +
  '// Главная функция, которую вызывает raylib' + #10 +
  'void main()' + #10 +
  '{' + #10 +
  '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
  '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
  '}'
  ;

  SHADER_GRID =
  '#version 330' + #10 +
  '' + #10 +
  '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
  '' + #10 +
  '// Входные переменные от raylib' + #10 +
  'in vec2 fragCoord;' + #10 +
  'out vec4 fragColor;' + #10 +
  '' + #10 +
  '// Uniform-переменные ShaderToy' + #10 +
  'uniform float iTime;        // shader playback time (s)' + #10 +
  'uniform sampler2D iChannel0;' + #10 +
  'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
  '' + #10 +
  '' + #10 +
  '#define preset1' + #10 +
  '' + #10 +
  '#ifdef preset1' + #10 +
  '	#define cells vec2(14.,14.)' + #10 +
  '	#define persp 1.5' + #10 +
  '	#define height 1.' + #10 +
  '	#define linewidth .5' + #10 +
  '	#define lineexp 4.' + #10 +
  '	#define brightness .7' + #10 +
  '#endif' + #10 +
  '' + #10 +
  '' + #10 +
  '#ifdef preset2' + #10 +
  '	#define cells vec2(10.,5.)' + #10 +
  '	#define persp 2.5' + #10 +
  '	#define height 1.' + #10 +
  '	#define linewidth 3.' + #10 +
  '	#define lineexp 6.' + #10 +
  '	#define brightness .4' + #10 +
  '#endif' + #10 +
  '' + #10 +
  '' + #10 +
  '#ifdef preset3' + #10 +
  '	#define OPAQUE_MODE' + #10 +
  '	#define INVERSE' + #10 +
  '	#define cells vec2(16.,16.)' + #10 +
  '	#define persp 1.' + #10 +
  '	#define height 1.5' + #10 +
  '	#define linewidth .1' + #10 +
  '	#define lineexp .5' + #10 +
  '	#define brightness .8' + #10 +
  '#endif' + #10 +
  '' + #10 +
  '#ifdef preset4' + #10 +
  '	#define OPAQUE_MODE' + #10 +
  '	#define cells vec2(10.,10.)' + #10 +
  '	#define persp 2.' + #10 +
  '	#define height .75' + #10 +
  '	#define linewidth .2' + #10 +
  '	#define lineexp 1.' + #10 +
  '	#define brightness 1.5' + #10 +
  '#endif' + #10 +
  '' + #10 +
  '#ifdef preset5' + #10 +
  '	#define INVERSE' + #10 +
  '	#define cells vec2(6.,25.)' + #10 +
  '	#define persp 1.' + #10 +
  '	#define height 2.' + #10 +
  '	#define linewidth .07' + #10 +
  '	#define lineexp .3' + #10 +
  '	#define brightness .35' + #10 +
  '#endif' + #10 +
  '' + #10 +
  '' + #10 +
  '#ifdef preset6' + #10 +
  '	#define INVERSE' + #10 +
  '	#define OPAQUE_MODE' + #10 +
  '	#define cells vec2(15.,15.)' + #10 +
  '	#define persp 2.5' + #10 +
  '	#define height 1.' + #10 +
  '	#define linewidth .05' + #10 +
  '	#define lineexp .5' + #10 +
  '	#define brightness 1.' + #10 +
  '#endif' + #10 +
  '' + #10 +
  '' + #10 +
  '' + #10 +
  '' + #10 +
  '#define hcells (cells*.5)' + #10 +
  '' + #10 +
  '' + #10 +
  'vec3 segment(vec2 p, vec3 from, vec3 to, float width, float dist) {' + #10 +
  'width=1./width;' + #10 +
  'vec2 seg=from.xy-to.xy;' + #10 +
  'float halfdist=distance(from.xy,to.xy)*.5;' + #10 +
  'float ang=atan(seg.y,seg.x);' + #10 +
  'float sine=sin(ang);' + #10 +
  'float cose=cos(ang);' + #10 +
  'p-=from.xy;' + #10 +
  'p*=mat2(cose,sine,-sine,cose);' + #10 +
  'float dx=abs(p.x+halfdist)-halfdist;' + #10 +
  'float dy=abs(p.y);' + #10 +
  'float h=1.-abs(p.x+halfdist*2.)/halfdist/2.;' + #10 +
  'float pz=-from.z-(to.z-from.z)*h;' + #10 +
  'float l=1.-clamp(max(dx,dy)*width/(pz+dist)*dist*dist,0.,.1)/.1;' + #10 +
  'l=pow(abs(l),lineexp)*(1.-pow(clamp(abs(dist-pz)*.45,0.,1.),.5))*4.;' + #10 +
  'return normalize(.25+abs(mix(from,to,h)))*l;' + #10 +
  '}' + #10 +
  '' + #10 +
  'mat3 rotmat(vec3 v, float angle)' + #10 +
  '{' + #10 +
  '	angle=radians(angle);' + #10 +
  '	float c = cos(angle);' + #10 +
  '	float s = sin(angle);' + #10 +
  '' + #10 +
  '	return mat3(c + (1.0 - c) * v.x * v.x, (1.0 - c) * v.x * v.y - s * v.z, (1.0 - c) * v.x * v.z + s * v.y,' + #10 +
  '		(1.0 - c) * v.x * v.y + s * v.z, c + (1.0 - c) * v.y * v.y, (1.0 - c) * v.y * v.z - s * v.x,' + #10 +
  '		(1.0 - c) * v.x * v.z - s * v.y, (1.0 - c) * v.y * v.z + s * v.x, c + (1.0 - c) * v.z * v.z' + #10 +
  '		);' + #10 +
  '}' + #10 +
  '' + #10 +
  'float getz(vec2 xy) {' + #10 +
  'xy=xy*10.+hcells;' + #10 +
  '//float pos=length(pow(abs(xy/cells),vec2(3.)))*8.;' + #10 +
  'float pos=(xy.y*cells.x+xy.x)/(cells.x*cells.y);' + #10 +
  'float s=texture(iChannel0,vec2(.5+pos*.5,.1)).x;' + #10 +
  'return .25-pow(s,1.5)*height;' + #10 +
  '}' + #10 +
  '' + #10 +
  'void mainImage( out vec4 fragColor, in vec2 fragCoord )' + #10 +
  '{' + #10 +
  '	vec2 uv = (gl_FragCoord.xy / iResolution.xy-.5)*2.;' + #10 +
  '	uv.y*=iResolution.y/iResolution.x;' + #10 +
  '	mat3 camrot=rotmat(normalize(vec3(0.,0.,1.)),iTime*25.)*rotmat(normalize(vec3(1.,0.*sin(iTime*.5),0.)),60.+30.*sin(iTime*.5));' + #10 +
  '	float s=.1,maxc=0.;' + #10 +
  '	vec3 p1,p2,p3;' + #10 +
  '	vec3 rotv=vec3(0.,0.,1.);' + #10 +
  '	float h;' + #10 +
  '	vec3 col=vec3(0.);' + #10 +
  '	float dist=1.2+pow(abs(sin(iTime*.3)),5.)*.5;' + #10 +
  '	vec3 c=vec3(0.);' + #10 +
  '	for (float y=0.; y<cells.y; y++) {' + #10 +
  '		for (float x=0.; x<cells.x; x++) {' + #10 +
  '			p1=vec3(x-hcells.x,y-hcells.y,0.)*.1; p1.z=getz(p1.xy);' + #10 +
  '			p2=vec3(p1.x+.1,p1.y   ,0.); p2.z=getz(p2.xy);' + #10 +
  '			p3=vec3(p1.x   ,p1.y+.1,0.); p3.z=getz(p3.xy);' + #10 +
  '			p1*=camrot; p2*=camrot; p3*=camrot;' + #10 +
  '			p1.xy*=persp/max(0.1,p1.z+dist);' + #10 +
  '			p2.xy*=persp/max(0.1,p2.z+dist);' + #10 +
  '			p3.xy*=persp/max(0.1,p3.z+dist);' + #10 +
  '			if (max(p1.x,p2.x)>uv.x-linewidth/4. && min(p1.x,p2.x)<uv.x+linewidth/4. && x<cells.x-1.) {' + #10 +
  '				if (max(p1.y,p2.y)>uv.y-linewidth/4. && min(p1.y,p2.y)<uv.y+linewidth/4.) {' + #10 +
  '					#ifdef OPAQUE_MODE' + #10 +
  '						c=max(c,segment(uv,p1,p2,linewidth,dist)*1.5);' + #10 +
  '					#else' + #10 +
  '						c+=segment(uv,p1,p2,linewidth,dist);' + #10 +
  '					#endif' + #10 +
  '				}' + #10 +
  '			}' + #10 +
  '			if (max(p1.x,p3.x)>uv.x-linewidth/4. && min(p1.x,p3.x)<uv.x+linewidth/4. && y<cells.y-1.) {' + #10 +
  '				if (max(p1.y,p3.y)>uv.y-linewidth/4. && min(p1.y,p3.y)<uv.y+linewidth/4.) {' + #10 +
  '					#ifdef OPAQUE_MODE' + #10 +
  '						c=max(c,segment(uv,p1,p3,linewidth,dist)*1.5);' + #10 +
  '					#else' + #10 +
  '						c+=segment(uv,p1,p3,linewidth,dist);' + #10 +
  '					#endif' + #10 +
  '				}' + #10 +
  '			}' + #10 +
  '		}' + #10 +
  '	}' + #10 +
  '	c*=brightness;' + #10 +
  '#ifdef INVERSE' + #10 +
  '	fragColor = vec4(1.-c,1.);' + #10 +
  '#else' + #10 +
  '	fragColor = vec4(c,1.);' + #10 +
  '#endif' + #10 +
  '}' + #10 +
  '' + #10 +
  '' + #10 +
  '// Главная функция, которую вызывает raylib' + #10 +
  'void main()' + #10 +
  '{' + #10 +
  '    // Вызываем оригинальную функцию из ShaderToy' + #10 +
  '    mainImage(fragColor, fragCoord);' + #10 +
  '}'
  ;

  SHADER_BLINK =
  '#version 330' + #10 +
  '' + #10 +
  '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
  '' + #10 +
  '// Входные переменные от raylib' + #10 +
  'in vec2 fragCoord;' + #10 +
  'out vec4 fragColor;' + #10 +
  '' + #10 +
  '// Uniform-переменные ShaderToy' + #10 +
  'uniform float iTime;        // shader playback time (s)' + #10 +
  'uniform sampler2D iChannel0;' + #10 +
  'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
  '' + #10 +
  'vec3 palette( float t ){' + #10 +
  '' + #10 +
  '' + #10 +
  '    vec3 a = vec3(0.5, 0.5, 0.5);' + #10 +
  '    vec3 b = vec3(0.5, 0.5, 0.5);' + #10 +
  '    vec3 c = vec3(1.0, 1.0, 1.0);' + #10 +
  '    vec3 d = vec3(0.263, 0.416, 0.557);' + #10 +
  '' + #10 +
  '    return a + b*cos( 6.28318*(c*t+d) );' + #10 +
  '}' + #10 +
  '' + #10 +
  'float sample_at(float f)' + #10 +
  '{' + #10 +
  '    return texture(iChannel0, vec2(f / 10.0, 0.25)).x;' + #10 +
  '}' + #10 +
  '' + #10 +
  'float sm(float f)' + #10 +
  '{' + #10 +
  '    float delta = .1;' + #10 +
  '    return 0.2 * (sample_at(f - 2. * delta) + sample_at(f - delta) + sample_at(f) + sample_at(f + delta) + sample_at(f + 2. * delta));' + #10 +
  '}' + #10 +
  '' + #10 +
  'void mainImage( out vec4 fragColor, in vec2 fragCoord )' + #10 +
  '{' + #10 +
  '    vec2 uv = (fragCoord *2.0 - iResolution.xy) / iResolution.y; //Centering and coord scaling' + #10 +
  '' + #10 +
  '    vec2 uv0 = uv;//Temp storage' + #10 +
  '' + #10 +
  '    vec3 finalColor = vec3(0.0, 0.0, 0.0);// backcolour' + #10 +
  '' + #10 +
  '    for (float i = 0.0; i <2.0; i++){' + #10 +
  '' + #10 +
  '        uv = fract(uv *sm(1.5)) - 0.5;//amount of fractals' + #10 +
  '' + #10 +
  '        float d = length(uv) * sm(exp(-length(uv0))); //circle placement' + #10 +
  '' + #10 +
  '        vec3 col = palette(length(uv0) + i*.4 + iTime*.4);//changing colour scheme' + #10 +
  '' + #10 +
  '        d = sin(d*8. +iTime)/8.;//circle movement direction and speed' + #10 +
  '        d = abs(d); //ring brightness' + #10 +
  '' + #10 +
  '        d = pow(0.01/ d, 1.2); //colour glow' + #10 +
  '' + #10 +
  '' + #10 +
  '        finalColor += col * d;// Applying the colour to the algorithm' + #10 +
  '    }' + #10 +
  '' + #10 +
  '    fragColor =  vec4(finalColor, 1.0);//setting the output' + #10 +
  '' + #10 +
  '}' + #10 +
  '' + #10 +
  '' + #10 +
  '// Главная функция, которую вызывает raylib' + #10 +
  'void main()' + #10 +
  '{' + #10 +
  '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
  '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
  '}'
  ;
    SHADER_SPARKING =
  '#version 330' + #10 +
  '' + #10 +
  '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
  '' + #10 +
  '// Входные переменные от raylib' + #10 +
  'in vec2 fragCoord;' + #10 +
  'out vec4 fragColor;' + #10 +
  '' + #10 +
  '// Uniform-переменные ShaderToy' + #10 +
  'uniform float iTime;        // shader playback time (s)' + #10 +
  'uniform sampler2D iChannel0;' + #10 +
  'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
  '' + #10 +
  'void mainImage( out vec4 fragColor, in vec2 fragCoord )' + #10 +
  '{' + #10 +
  '    vec2 uv = fragCoord/iResolution.xy;' + #10 +
  '    uv -= .5;' + #10 +
  '    uv.x *= iResolution.x / iResolution.y;' + #10 +
  '' + #10 +
  '    float d = length(uv);' + #10 +
  '' + #10 +
  '    float fft1 = texture(iChannel0, vec2(.1, 0.)).x * .8;' + #10 +
  '    float fft2 = texture(iChannel0, vec2(.4, 0.)).x;' + #10 +
  '' + #10 +
  '    vec3 col = vec3(smoothstep(.01, .9, d)) + vec3(.1, .3, .8);' + #10 +
  '    col += d * 1.2;' + #10 +
  '' + #10 +
  '    col += smoothstep(.5 + cos(iTime + fract(fft2)) * .02 + .04,' + #10 +
  '                      .25,' + #10 +
  '                      d - (fft1 * abs(uv.x))) * 1.2 - vec3(.1, d, fft1) -' + #10 +
  '        smoothstep(.3  * sin(iTime * .5) * .002 + .003,' + #10 +
  '                   .25,' + #10 +
  '                   d - (fft1 * abs(uv.x * 1.5))) * .8 - vec3(fft2, d, .1);' + #10 +
  '' + #10 +
  '    col.rb += fft1 * .2 /  d;' + #10 +
  '    col.gr += fft2 * cos(iTime * .2) * uv;' + #10 +
  '    col -= abs(uv.y) * 1.5;' + #10 +
  '    col -= abs(uv.x) * 1.5;' + #10 +
  '' + #10 +
  '    fragColor = vec4(col,1.0);' + #10 +
  '}' + #10 +
  '' + #10 +
  '' + #10 +
  '// Главная функция, которую вызывает raylib' + #10 +
  'void main()' + #10 +
  '{' + #10 +
  '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
  '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
  '}'
  ;

    SHADER_SPIRAL =
    '#version 330' + #10 +
    '' + #10 +
    '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
    '' + #10 +
    '// Входные переменные от raylib' + #10 +
    'in vec2 fragCoord;' + #10 +
    'out vec4 fragColor;' + #10 +
    '' + #10 +
    '// Uniform-переменные ShaderToy' + #10 +
    'uniform float iTime;        // shader playback time (s)' + #10 +
    'uniform sampler2D iChannel0;' + #10 +
    'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
    '' + #10 +
    'void mainImage( out vec4 fragColor, in vec2 fragCoord )' + #10 +
    '{' + #10 +
    '    vec2 spiralCenter = iResolution.xy / 2.0;' + #10 +
    '    float abstandSpiralCenter = distance(fragCoord, spiralCenter);' + #10 +
    '    float abstandSpiralCenterNorm = abstandSpiralCenter / length(iResolution.xy / 2.0);' + #10 +
    '' + #10 +
    '    float winkel = sqrt(abstandSpiralCenterNorm) * 10.0 * sin(iTime * .17)   + iTime * .61;' + #10 +
    '    vec2 vergleichspunkt = spiralCenter + abstandSpiralCenter * vec2(sin(winkel), cos(winkel));' + #10 +
    '    float abstandVergleichspunkt = distance(fragCoord, vergleichspunkt);' + #10 +
    '    float abstandVergleichspunktNorm = abstandVergleichspunkt / length(iResolution.xy / 2.0);' + #10 +
    '    float subtrahend = abstandVergleichspunktNorm / abstandSpiralCenterNorm;' + #10 +
    '' + #10 +
    '    float winkel2 = sqrt(abstandSpiralCenterNorm) * 10.0 * sin(iTime * .23 + .1)   + iTime * .31;' + #10 +
    '    vec2 vergleichspunkt2 = spiralCenter + abstandSpiralCenter * vec2(sin(winkel2), cos(winkel2));' + #10 +
    '    float abstandVergleichspunkt2 = distance(fragCoord, vergleichspunkt2);' + #10 +
    '    float abstandVergleichspunktNorm2 = abstandVergleichspunkt2 / length(iResolution.xy / 2.0);' + #10 +
    '    float subtrahend2 = abstandVergleichspunktNorm2 / abstandSpiralCenterNorm;' + #10 +
    '' + #10 +
    '    float winkel3 = sqrt(abstandSpiralCenterNorm) * 10.0 * sin(iTime * .41 + .62)   + iTime * .47;' + #10 +
    '    vec2 vergleichspunkt3 = spiralCenter + abstandSpiralCenter * vec2(sin(winkel3), cos(winkel3));' + #10 +
    '    float abstandVergleichspunkt3 = distance(fragCoord, vergleichspunkt3);' + #10 +
    '    float abstandVergleichspunktNorm3 = abstandVergleichspunkt3 / length(iResolution.xy / 2.0);' + #10 +
    '    float subtrahend3 = abstandVergleichspunktNorm3 / abstandSpiralCenterNorm;' + #10 +
    '' + #10 +
    '    float winkel4 = sqrt(abstandSpiralCenterNorm) * 10.0 * sin(iTime * .38 + .17)   + iTime * .85;' + #10 +
    '    vec2 vergleichspunkt4 = spiralCenter + abstandSpiralCenter * vec2(sin(winkel4), cos(winkel4));' + #10 +
    '    float abstandVergleichspunkt4 = distance(fragCoord, vergleichspunkt4);' + #10 +
    '    float abstandVergleichspunktNorm4 = abstandVergleichspunkt4 / length(iResolution.xy / 2.0);' + #10 +
    '    float subtrahend4 = abstandVergleichspunktNorm4 / abstandSpiralCenterNorm;' + #10 +
    '' + #10 +
    '    float winkel5 = sqrt(abstandSpiralCenterNorm) * 10.0 * sin(iTime * .48 + .95)   + iTime * .57;' + #10 +
    '    vec2 vergleichspunkt5 = spiralCenter + abstandSpiralCenter * vec2(sin(winkel5), cos(winkel5));' + #10 +
    '    float abstandVergleichspunkt5 = distance(fragCoord, vergleichspunkt5);' + #10 +
    '    float abstandVergleichspunktNorm5 = abstandVergleichspunkt5 / length(iResolution.xy / 2.0);' + #10 +
    '    float subtrahend5 = abstandVergleichspunktNorm5 / abstandSpiralCenterNorm;' + #10 +
    '' + #10 +
    '    float winkel6 = sqrt(abstandSpiralCenterNorm) * 10.0 * sin(iTime * .29 + .27)   + iTime * .54;' + #10 +
    '    vec2 vergleichspunkt6 = spiralCenter + abstandSpiralCenter * vec2(sin(winkel6), cos(winkel6));' + #10 +
    '    float abstandVergleichspunkt6 = distance(fragCoord, vergleichspunkt6);' + #10 +
    '    float abstandVergleichspunktNorm6 = abstandVergleichspunkt6 / length(iResolution.xy / 2.0);' + #10 +
    '    float subtrahend6 = abstandVergleichspunktNorm6 / abstandSpiralCenterNorm;' + #10 +
    '' + #10 +
    '    vec3 fragColor1 = vec3(2.0 - abstandVergleichspunktNorm - abstandVergleichspunktNorm4 - abstandVergleichspunktNorm6, 2.0 - abstandVergleichspunktNorm2 - abstandVergleichspunktNorm5 - abstandVergleichspunktNorm4, 2.0 - abstandVergleichspunktNorm3 - abstandVergleichspunktNorm6 - abstandVergleichspunktNorm5);' + #10 +
    '    vec3 fragColor2 = vec3(4.0 - subtrahend - subtrahend4 - subtrahend6, 4.0 - subtrahend2 - subtrahend5 - subtrahend4, 4.0 - subtrahend3 - subtrahend6 - subtrahend5);' + #10 +
    '    float faktor = texture(iChannel0,vec2(0,0)).x;' + #10 +
    '    faktor = pow(faktor, 5.0);' + #10 +
    '' + #10 +
    '    // Output to screen' + #10 +
    '    fragColor = vec4(mix(fragColor1, fragColor2, faktor), 1.0);' + #10 +
    '}' + #10 +
    '' + #10 +
    '' + #10 +
    '' + #10 +
    '// Главная функция, которую вызывает raylib' + #10 +
    'void main()' + #10 +
    '{' + #10 +
    '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
    '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
    '}'
    ;

    SHADER_SURF =
    '#version 330' + #10 +
    '' + #10 +
    '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
    '' + #10 +
    '// Входные переменные от raylib' + #10 +
    'in vec2 fragCoord;' + #10 +
    'out vec4 fragColor;' + #10 +
    '' + #10 +
    '// Uniform-переменные ShaderToy' + #10 +
    'uniform float iTime;        // shader playback time (s)' + #10 +
    'uniform sampler2D iChannel0;' + #10 +
    'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
    '' + #10 +
    ' // by nikos papadopoulos, 4rknova / 2013' + #10 +
    '// Creative Commons Attribution-NonCommercial-ShareAlike 3.0 Unported License.' + #10 +
    '' + #10 +
    '#define P 3.14159' + #10 +
    '#define E .001' + #10 +
    '' + #10 +
    '#define T .03 // Thickness' + #10 +
    '#define W 2.  // Width' + #10 +
    '#define A .09 // Amplitude' + #10 +
    '#define V 1.  // Velocity' + #10 +
    '' + #10 +
    'void mainImage(out vec4 fragColor, in vec2 fragCoord)' + #10 +
    '{' + #10 +
    '	vec2 c = fragCoord.xy / iResolution.xy;' + #10 +
    '	float s = texture(iChannel0, c * .5).r;' + #10 +
    '	c = vec2(0, A*s*sin((c.x*W+iTime*V)* 2.5)) + (c*2.-1.);' + #10 +
    '	float g = max(abs(s/(pow(c.y, 2.1*sin(s*P))))*T,' + #10 +
    '				  abs(.1/(c.y+E)));' + #10 +
    '	fragColor = vec4(g*g*s*.6, g*s*.44, g*g*.7, 1);' + #10 +
    '}' + #10 +
    '' + #10 +
    '// Главная функция, которую вызывает raylib' + #10 +
    'void main()' + #10 +
    '{' + #10 +
    '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
    '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
    '}'
    ;

    SHADER_LINES =
    '#version 330' + #10 +
    '' + #10 +
    '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
    '' + #10 +
    '// Входные переменные от raylib' + #10 +
    'in vec2 fragCoord;' + #10 +
    'out vec4 fragColor;' + #10 +
    '' + #10 +
    '// Uniform-переменные ShaderToy' + #10 +
    'uniform float iTime;        // shader playback time (s)' + #10 +
    'uniform sampler2D iChannel0;' + #10 +
    'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
    '' + #10 +
    '#define StepSize .07' + #10 +
    '#define LineCount 14' + #10 +
    '' + #10 +
    '//Function to draw a line, taken from the watch shader' + #10 +
    'float line(vec2 p, vec2 a, vec2 b, float thickness )' + #10 +
    '{' + #10 +
    '	vec2 pa = p - a;' + #10 +
    '	vec2 ba = b - a;' + #10 +
    '	float h = clamp(dot(pa, ba) / dot(ba, ba),0.0,1.0);' + #10 +
    '    thickness *= 1.0+abs(texture(iChannel0, vec2(h, 1)).x);//floor(iTime * 20.0) * StepSize;' + #10 +
    '	return 1.0 - smoothstep(thickness * 0.001, thickness * 1.5, length(pa - ba * h));' + #10 +
    '}' + #10 +
    '' + #10 +
    'void mainImage( out vec4 fragColor, in vec2 fragCoord )' + #10 +
    '{' + #10 +
    '	vec2 uv = (fragCoord.xy / iResolution.xy);' + #10 +
    '' + #10 +
    '	// vec2 wav = vec2(length(texture(iChannel0, vec2(uv.x, 0)).xyz),' + #10 +
    '	// 				length(texture(iChannel0, vec2(uv.y, 0)).xyz));' + #10 +
    '    // wav *= 0.2;' + #10 +
    '    //vec4 spec = texture(iChannel0, vec2(uv.y, 0));' + #10 +
    '' + #10 +
    '	uv = uv * 2.0 - 1.0;' + #10 +
    '    // float extend  = wav.y;' + #10 +
    '' + #10 +
    '	// convert the input coordinates by a cosinus' + #10 +
    '	// warpMultiplier is the frequency' + #10 +
    '	// float warpMultiplier = (1.0 + 1.5 * sin(iTime * 0.125));' + #10 +
    '	// vec2 warped = cos(uv * 6.28318530718 * warpMultiplier * sin(wav.yx) + 2.7* cos(iTime*0.9))-cos(uv.yx*7.77*sin(wav.xy)+2.0*sin(iTime));' + #10 +
    '' + #10 +
    '' + #10 +
    '	float gt = iTime * 1.5;' + #10 +
    '' + #10 +
    '' + #10 +
    '	// blend between the warpeffect and no effect' + #10 +
    '	// don''t go all the way to the warp effect' + #10 +
    '	// float warpornot = smoothstep(.5, 18.0, 2.0*sin(iTime * .25)+warped.x+warped.y)*0.125;' + #10 +
    '' + #10 +
    '	// Variate the thickness of the lines' + #10 +
    '	float thickness = 0.0001 + 0.002 * pow(1.5- 1.45 * cos(iTime), 2.0) / iResolution.x;// - wav.x*0.003 + wav.y*0.003;' + #10 +
    '	// thickness *= .1 + (warpMultiplier * warpornot)  + wav.x + wav.y;' + #10 +
    '' + #10 +
    '    float brighness = 0.9;///pow(thickness,.5);' + #10 +
    '	// Add 10 lines to the pixel' + #10 +
    '	vec4 color = vec4(0.0, 0.0, 0.0, 1.0);' + #10 +
    '	for (int i = 0; i < LineCount; i++)' + #10 +
    '	{' + #10 +
    '		gt -= StepSize;' + #10 +
    '' + #10 +
    '		thickness *= 1.3;' + #10 +
    '        brighness *= 0.9;' + #10 +
    '		// uv = mix(uv, warped * float(i), warpornot);' + #10 +
    '' + #10 +
    '		//Calculate the next two points' + #10 +
    '		vec2 point1 = vec2(sin(gt * 0.93), cos(gt * 0.33) );' + #10 +
    '		vec2 point2 = vec2(cos(gt * 0.59), sin(gt * 0.92) );' + #10 +
    '' + #10 +
    '        vec2 ctr = (point1 + point2) * 0.5;' + #10 +
    '        float len = float(LineCount - i)*0.1+2.5*texture(iChannel0, vec2(float(i)/float(LineCount-1), 0.0)).r;' + #10 +
    '        point1 -= ctr;' + #10 +
    '        point2 -= ctr;' + #10 +
    '        mat2 rot = mat2(cos(gt * 1.93), -sin(gt * 1.92), sin(gt * 1.97), -cos(gt * 1.95));' + #10 +
    '        point1 *= rot;' + #10 +
    '        point2 *= rot;' + #10 +
    '' + #10 +
    '		// Add new line' + #10 +
    '		color.rgb += line(	uv,' + #10 +
    '							point1 * len + ctr,' + #10 +
    '                            point2 * len + ctr,' + #10 +
    '							thickness * (0.1+40.0*len))' + #10 +
    '					//With color' + #10 +
    '					* ( brighness +' + #10 +
    '						brighness * vec3(	sin(gt * 4.3),' + #10 +
    '									cos(gt * 2.7),' + #10 +
    '									sin(gt * 8.9)));' + #10 +
    '    }' + #10 +
    '' + #10 +
    '	// Clamp oversaturation' + #10 +
    '	fragColor = clamp(color, 0.0, 1.0);' + #10 +
    '}' + #10 +
    '' + #10 +
    '' + #10 +
    '// Главная функция, которую вызывает raylib' + #10 +
    'void main()' + #10 +
    '{' + #10 +
    '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
    '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
    '}'
    ;


    SHADER_SABER =
    '#version 330' + #10 +
    '' + #10 +
    '// Автоматически сконвертировано из ShaderToy в raylib формат.' + #10 +
    '' + #10 +
    '// Входные переменные от raylib' + #10 +
    'in vec2 fragCoord;' + #10 +
    'out vec4 fragColor;' + #10 +
    '' + #10 +
    '// Uniform-переменные ShaderToy' + #10 +
    'uniform float iTime;        // shader playback time (s)' + #10 +
    'uniform sampler2D iChannel0;' + #10 +
    'uniform vec3 iResolution;   // viewport resolution (pixels)' + #10 +
    '' + #10 +
    'float distFromMiddle(float n){' + #10 +
    '    return abs(.5-n);' + #10 +
    '}' + #10 +
    '' + #10 +
    'void mainImage( out vec4 fragColor, in vec2 fragCoord )' + #10 +
    '{' + #10 +
    '    // Normalized pixel coordinates (from 0 to 1)' + #10 +
    '    vec2 uv = fragCoord/iResolution.xy;' + #10 +
    '' + #10 +
    '    // move image right, flip left horizontally' + #10 +
    '    if (uv.x < .5){' + #10 +
    '    	uv.x = -uv.x+.5;' + #10 +
    '    }else{' + #10 +
    '     	uv.x = uv.x-.5;' + #10 +
    '    }' + #10 +
    '' + #10 +
    '    // Time varying pixel color' + #10 +
    '    float t = iTime/5.;' + #10 +
    '    vec3 col = vec3(' + #10 +
    '        .2+.2*sin(t),' + #10 +
    '        .02,' + #10 +
    '        .2+.3*cos(t));' + #10 +
    '' + #10 +
    '    //Apply FFT' + #10 +
    '	float s = texture(iChannel0, (uv.xy*.333)).r;' + #10 +
    '    col *= s/distFromMiddle(uv.y);' + #10 +
    '    col *= .22;' + #10 +
    '' + #10 +
    '    // Output to screen' + #10 +
    '    fragColor = vec4(col,1.);' + #10 +
    '' + #10 +
    '}' + #10 +
    '' + #10 +
    '' + #10 +
    '// Главная функция, которую вызывает raylib' + #10 +
    'void main()' + #10 +
    '{' + #10 +
    '    // Вызываем оригинальную функцию из ShaderToy с нормализованными координатами' + #10 +
    '    mainImage(fragColor, gl_FragCoord.xy);' + #10 +
    '}'
    ;


implementation

end.



