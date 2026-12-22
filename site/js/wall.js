// The wall of machines behind the headline. Plain WebGL2, no library.
//
// Every slab is the one from the app icon. They sleep in burgundy; pressing a cloud wakes one,
// which slides out in cream with that cloud's logo and a green lamp. Without WebGL the page
// keeps the still picture in img/wall.webp, drawn by this same file.

const W = 3.1, H = 0.8, PX = 3.34, PY = 1.0, DEPTH = 3.4, OUT = 2.35;
const COLS = [-5, 9], ROWS = [-9, 9];
// Where each new machine appears, in order. The first is the one the page opens on.
const SEATS = [[1, 0], [2, 2], [2, -2], [3, 0], [4, 2], [3, -4], [4, -2]];

const VS = `#version 300 es
layout(location=0) in vec3 p; layout(location=1) in vec3 n;
layout(location=2) in vec4 seat;   // x, y, how far out, seed
layout(location=3) in vec3 state;  // awake 0-1, lamp 0-1, logo index
uniform mat4 vp, lightVP; out vec3 wp, wn, lp; out vec4 sp; flat out float seed; out vec3 st;
void main(){ wp = p + vec3(seat.xy, seat.z); lp = p; wn = n; st = state; seed = seat.w;
  sp = lightVP * vec4(wp, 1.); gl_Position = vp * vec4(wp, 1.); }`;

const FS = `#version 300 es
precision highp float; precision highp sampler2DShadow;
in vec3 wp, wn, lp; in vec4 sp; flat in float seed; in vec3 st; out vec4 o;
uniform vec3 eye, sun; uniform sampler2DShadow shadow; uniform sampler2D logos;
uniform vec4 lamps[8]; uniform float isBack;
float box(vec2 p, vec2 b, float r){ vec2 q = abs(p) - b + r; return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - r; }
float lit(){ vec3 c = sp.xyz / sp.w * .5 + .5; float s = 0.;
  float a = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) * 6.283;
  mat2 r = mat2(cos(a), sin(a), -sin(a), cos(a));
  for (int i = 0; i < 16; i++) { float k = float(i) + .5, t = k * 2.39996;
    s += texture(shadow, vec3(c.xy + r * vec2(cos(t), sin(t)) * sqrt(k / 16.) * .0052, c.z - .0016)); }
  return s / 16.; }
// Two long softboxes and a dim room, so the edges catch light the way moulded plastic does.
vec3 room(vec3 d){ float top = smoothstep(.35, .95, d.y) * smoothstep(-1., .4, d.z);
  float side = smoothstep(.55, .72, -d.x) * smoothstep(-.2, .1, d.y) * smoothstep(.9, .5, d.y);
  return vec3(1., .9, .86) * top * 1.5 + vec3(1., .72, .7) * side * .8 + vec3(.16, .03, .05); }
void main(){
  vec3 N = normalize(wn), V = normalize(eye - wp), base; float gloss = .5, glow = 0.;
  vec3 wine = vec3(.150, .009, .024), cream = vec3(.80, .735, .63);
  bool front = isBack < .5 && N.z > .6;
  if (isBack > .5) base = wine * .22;
  else {
    base = mix(wine * (.82 + .36 * seed), cream, st.x);
    if (front) {
      float px = fwidth(lp.x) * .9;
      float bar = box(lp.xy - vec2(-.72, 0.), vec2(.55, .055), .055);
      vec3 mark = mix(wine * 2.1, vec3(.42, .20, .23), st.x);
      base = mix(base, mark, (1. - smoothstep(-px, px, bar)) * (1. - st.x * step(-.5, st.z)));
      vec2 q = (lp.xy - vec2(-1.08, 0.)) / .46 + .5, gx = dFdx(q) / vec2(8., 1.), gy = dFdy(q) / vec2(8., 1.);
      if (st.z > -.5 && st.x > .01) {
                if (q.x > 0. && q.x < 1. && q.y > 0. && q.y < 1.) {
          vec4 t = textureGrad(logos, vec2((q.x + st.z) / 8., q.y), gx, gy); base = mix(base, pow(t.rgb / max(t.a, .01), vec3(2.2)), t.a * st.x); }
        float b1 = box(lp.xy - vec2(-.2, .09), vec2(.5, .05), .05), b2 = box(lp.xy - vec2(-.36, -.11), vec2(.34, .035), .035);
        base = mix(base, vec3(.30, .06, .09), (1. - smoothstep(-px, px, b1)) * st.x);
        base = mix(base, vec3(.55, .40, .40), (1. - smoothstep(-px, px, b2)) * st.x);
      }
      float d = length(lp.xy - vec2(1.16, 0.));
      float lens = 1. - smoothstep(.13 - px, .13 + px, d);
      base = mix(base, mix(mix(wine * 2.6, vec3(.52, .33, .35), st.x), vec3(.02, .62, .19), st.y), lens);
      glow = st.y * (lens + (1. - lens) * .55 * exp(-max(d - .13, 0.) * 11.));
    }
  }
  float sh = lit(), nl = max(dot(N, sun), 0.);
  // Slabs shade the gaps between them and the bodies behind their own faces.
  float deep = isBack > .5 ? .25 : mix(.22, 1., smoothstep(-.7, .06, wp.z));
  vec3 L = vec3(1., .93, .88) * nl * sh * mix(2.0, 1.45, st.x) + mix(vec3(.30, .16, .18), vec3(.72, .62, .60), N.y * .5 + .5) * .62 * deep;
  for (int i = 0; i < 8; i++) { vec3 d = lamps[i].xyz - wp; float r2 = dot(d, d);
    L += vec3(.06, 1., .24) * lamps[i].w * 3.2 / (1. + 5. * r2) * (.35 + .65 * max(dot(N, normalize(d)), 0.)); }
  vec3 c = base * L;
  float f = .035 + .5 * pow(1. - max(dot(N, V), 0.), 5.);
  c += room(reflect(-V, N)) * f * deep * mix(1., .55, st.x) * (.45 + .55 * sh);
  vec3 h = normalize(sun + V); c += vec3(1., .9, .85) * pow(max(dot(N, h), 0.), 70.) * sh * .22 * deep;
  c = mix(c, vec3(.01, .60, .13), min(glow, 1.)); c += vec3(.0, .10, .02) * glow;
  // The light falls away from the machines that matter, and keeps the headline readable.
  float away = length((wp.xy - vec2(5.2, .2)) * vec2(.8, 1.)); c *= mix(1., .13, smoothstep(2.2, 9.5, away));
  c = c * (2.51 * c + .03) / (c * (2.43 * c + .59) + .14);
  o = vec4(pow(clamp(c, 0., 1.), vec3(1. / 2.2)), 1.);
}`;
const SHADOW_FS = `#version 300 es
precision mediump float; void main(){}`;

const sub = (a, b) => a.map((v, i) => v - b[i]);
const unit = a => { const l = Math.hypot(...a); return a.map(v => v / l); };
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
function mul(a, b) {
  const o = new Float32Array(16);
  for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) for (let k = 0; k < 4; k++) o[c * 4 + r] += a[k * 4 + r] * b[c * 4 + k];
  return o;
}
function look(e, t) {
  const z = unit(sub(e, t)), x = unit(cross([0, 1, 0], z)), y = cross(z, x);
  return [x[0], y[0], z[0], 0, x[1], y[1], z[1], 0, x[2], y[2], z[2], 0, -dot(x, e), -dot(y, e), -dot(z, e), 1];
}
// `sx`, `sy` slide the picture inside the frame, so the machine can sit beside the headline.
function lens(fov, aspect, near, far, sx, sy) {
  const f = 1 / Math.tan(fov / 2);
  return [f / aspect, 0, 0, 0, 0, f, 0, 0, -sx, -sy, (far + near) / (near - far), -1, 0, 0, 2 * far * near / (near - far), 0];
}
const ortho = (s, n, f) => [1 / s, 0, 0, 0, 0, 1 / s, 0, 0, 0, 0, 2 / (n - f), 0, 0, 0, (f + n) / (n - f), 1];

/** One slab: a rounded rectangle, its front edge softened, running back into the wall. */
function slab() {
  const ring = [], R = 0.2, B = 0.045, v = [], idx = [];
  for (const [cx, cy, a0] of [[1, 1, 0], [-1, 1, 1], [-1, -1, 2], [1, -1, 3]])
    for (let i = 0; i <= 9; i++) {
      const a = (a0 + i / 9) * Math.PI / 2;
      ring.push([cx * (W / 2 - R), cy * (H / 2 - R), Math.cos(a), Math.sin(a)]);
    }
  const rows = [[0, -DEPTH, 0]];
  for (let i = 0; i <= 6; i++) { const a = i / 6 * Math.PI / 2; rows.push([B * (1 - Math.cos(a)), -B + B * Math.sin(a), a]); }
  for (const [inset, z, a] of rows) for (const [x, y, nx, ny] of ring)
    v.push(x + nx * (R - inset), y + ny * (R - inset), z, nx * Math.cos(a), ny * Math.cos(a), Math.sin(a));
  const n = ring.length;
  for (let r = 0; r < rows.length - 1; r++) for (let i = 0; i < n; i++) {
    const a = r * n + i, b = r * n + (i + 1) % n; idx.push(a, b, a + n, b, b + n, a + n);
  }
  const c = v.length / 6, last = (rows.length - 1) * n; v.push(0, 0, 0, 0, 0, 1);
  for (let i = 0; i < n; i++) idx.push(c, last + i, last + (i + 1) % n);
  return { v: new Float32Array(v), i: new Uint16Array(idx) };
}

/** Below this width there is room for one machine, under the words. */
export const COMPACT = 1279;

export function startWall(canvas, clouds, { still = false } = {}) {
  const gl = canvas.getContext('webgl2', { antialias: true, alpha: false, preserveDrawingBuffer: still });
  if (!gl) return null;
  const program = (vs, fs) => {
    const p = gl.createProgram();
    for (const [t, s] of [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]]) {
      const sh = gl.createShader(t); gl.shaderSource(sh, s); gl.compileShader(sh); gl.attachShader(p, sh);
      if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) console.error(gl.getShaderInfoLog(sh));
    }
    gl.linkProgram(p); return gl.getProgramParameter(p, gl.LINK_STATUS) ? p : null;
  };
  const main = program(VS, FS), depth = program(VS, SHADOW_FS);
  if (!main || !depth) return null;
  const at = Object.fromEntries(['vp', 'lightVP', 'eye', 'sun', 'shadow', 'logos', 'lamps', 'isBack'].map(k => [k, gl.getUniformLocation(main, k)]));
  const dvp = gl.getUniformLocation(depth, 'vp');

  const cells = [];
  for (let r = ROWS[0]; r <= ROWS[1]; r++) for (let c = COLS[0]; c <= COLS[1]; c++) {
    const seed = Math.abs(Math.sin(c * 91.7 + r * 47.3) * 9301.7) % 1;
    cells.push({ c, r, x: c * PX, y: r * PY, rest: (seed - 0.5) * 0.12, seed, out: 0, awake: 0, lamp: 0, logo: -1 });
  }
  const data = new Float32Array(cells.length * 7);
  const mesh = slab(), buffer = (type, d, use) => { const b = gl.createBuffer(); gl.bindBuffer(type, b); gl.bufferData(type, d, use); return b; };
  const vao = gl.createVertexArray(); gl.bindVertexArray(vao);
  buffer(gl.ARRAY_BUFFER, mesh.v, gl.STATIC_DRAW); buffer(gl.ELEMENT_ARRAY_BUFFER, mesh.i, gl.STATIC_DRAW);
  for (const [i, o] of [[0, 0], [1, 12]]) { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, 3, gl.FLOAT, false, 24, o); }
  const live = buffer(gl.ARRAY_BUFFER, data, gl.DYNAMIC_DRAW);
  for (const [i, n, o] of [[2, 4, 0], [3, 3, 16]]) { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, n, gl.FLOAT, false, 28, o); gl.vertexAttribDivisor(i, 1); }
  const back = gl.createVertexArray(); gl.bindVertexArray(back);
  buffer(gl.ARRAY_BUFFER, new Float32Array([-60, -40, -.8, 0, 0, 1, 60, -40, -.8, 0, 0, 1, -60, 40, -.8, 0, 0, 1, 60, 40, -.8, 0, 0, 1]), gl.STATIC_DRAW);
  for (const [i, o] of [[0, 0], [1, 12]]) { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, 3, gl.FLOAT, false, 24, o); }

  // Every cloud's logo, side by side in one picture.
  const art = document.createElement('canvas'); art.width = 256 * 8; art.height = 256; const g = art.getContext('2d');
  clouds.forEach((cloud, i) => {
    g.save(); g.translate(i * 256 + 8, 8); g.fillStyle = cloud.color; g.beginPath(); g.roundRect(0, 0, 240, 240, 56); g.fill();
    const [x, y, w, h] = cloud.viewBox.split(' ').map(Number), s = 150 / Math.max(w, h);
    g.translate(120 - w * s / 2, 120 - h * s / 2); g.scale(s, s); g.translate(-x, -y); g.fillStyle = '#fff'; g.fill(new Path2D(cloud.path)); g.restore();
  });
  const texture = unitNo => { const t = gl.createTexture(); gl.activeTexture(gl.TEXTURE0 + unitNo); gl.bindTexture(gl.TEXTURE_2D, t); return t; };
  texture(1); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true); gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, art); gl.generateMipmap(gl.TEXTURE_2D);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
  const SIZE = 2048, map = texture(0);
  gl.texStorage2D(gl.TEXTURE_2D, 1, gl.DEPTH_COMPONENT24, SIZE, SIZE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_COMPARE_MODE, gl.COMPARE_REF_TO_TEXTURE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  const fb = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, fb);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, map, 0); gl.drawBuffers([gl.NONE]);
  gl.enable(gl.DEPTH_TEST);

  const sun = unit([-0.42, 0.78, 0.62]), mid = [5, 0, 0];
  const lightVP = mul(ortho(14, 1, 50), look(mid.map((v, i) => v + sun[i] * 24), mid));
  const pointer = { x: 0, y: 0, tx: 0, ty: 0 };
  let visible = true, frame = 0, last = 0, used = 0;

  function draw() {
    const box = canvas.getBoundingClientRect(), dpr = Math.min(devicePixelRatio || 1, 1.75);
    const w = Math.max(1, Math.round(box.width * dpr)), h = Math.max(1, Math.round(box.height * dpr));
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
    const lamps = new Float32Array(32); let k = 0;
    cells.forEach((q, i) => {
      const z = q.rest + q.out * OUT;
      data.set([q.x, q.y, z, q.seed, q.awake, q.lamp, q.logo], i * 7);
      if (q.lamp > 0.01 && k < 8) lamps.set([q.x + 1.16, q.y, z + 0.25, q.lamp], k++ * 4);
    });
    gl.bindBuffer(gl.ARRAY_BUFFER, live); gl.bufferSubData(gl.ARRAY_BUFFER, 0, data);
    gl.bindVertexArray(vao);
    gl.bindFramebuffer(gl.FRAMEBUFFER, fb); gl.viewport(0, 0, SIZE, SIZE); gl.clear(gl.DEPTH_BUFFER_BIT);
    gl.useProgram(depth); gl.uniformMatrix4fv(dvp, false, lightVP);
    gl.drawElementsInstanced(gl.TRIANGLES, mesh.i.length, gl.UNSIGNED_SHORT, 0, cells.length);

    const tall = box.width <= COMPACT || w < h;
    const eye = [-3.6 + pointer.x * 0.7, 4.3 + pointer.y * 0.5, tall ? 15 : 9.6];
    const vp = mul(lens(0.62, w / h, 1, 80, tall ? 0.02 : 0.42, tall ? -0.34 : 0.02), look(eye, [4.0, 0.1, 0.8]));
    gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, w, h); gl.clearColor(.1, .01, .02, 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.useProgram(main); gl.uniformMatrix4fv(at.vp, false, vp); gl.uniformMatrix4fv(at.lightVP, false, lightVP);
    gl.uniform3fv(at.eye, eye); gl.uniform3fv(at.sun, sun); gl.uniform4fv(at.lamps, lamps);
    gl.uniform1i(at.shadow, 0); gl.uniform1i(at.logos, 1); gl.uniform1f(at.isBack, 0);
    gl.drawElementsInstanced(gl.TRIANGLES, mesh.i.length, gl.UNSIGNED_SHORT, 0, cells.length);
    gl.bindVertexArray(back); gl.uniform1f(at.isBack, 1); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
  }

  // Draws only while something is moving and the wall is on screen.
  const tweens = new Set();
  function tick(now) {
    frame = 0; const dt = Math.min(0.05, (now - last) / 1000 || 0.016); last = now;
    for (const t of tweens) {
      t.t = Math.min(1, t.t + dt / t.time); t.set(1 - Math.pow(1 - t.t, 4));
      if (t.t === 1) { tweens.delete(t); t.done(); }
    }
    const ease = 1 - Math.exp(-dt * 5);
    pointer.x += (pointer.tx - pointer.x) * ease; pointer.y += (pointer.ty - pointer.y) * ease;
    draw();
    if (tweens.size || Math.abs(pointer.tx - pointer.x) + Math.abs(pointer.ty - pointer.y) > 0.002) wake();
  }
  function wake() { if (!frame && visible) { frame = requestAnimationFrame(tick); } }
  function tween(cell, key, to, time) {
    const from = cell[key];
    if (still) { cell[key] = to; return Promise.resolve(); }
    return new Promise(done => { tweens.add({ t: 0, time, done, set: e => { cell[key] = from + (to - from) * e; } }); wake(); });
  }
  new IntersectionObserver(([e]) => { visible = e.isIntersecting; last = performance.now(); wake(); }).observe(canvas);
  new ResizeObserver(() => {
    if (canvas.clientWidth <= COMPACT) for (const q of cells) if (q.logo > -1 && (q.c !== SEATS[0][0] || q.r !== SEATS[0][1])) {
      q.logo = -1; q.out = q.awake = q.lamp = 0;
    }
    if (still) draw(); else wake();
  }).observe(canvas);
  if (!still) addEventListener('pointermove', e => {
    if (e.pointerType === 'touch') return;
    pointer.tx = e.clientX / innerWidth * 2 - 1; pointer.ty = 1 - e.clientY / innerHeight * 2; wake();
  }, { passive: true });

  return {
    draw,
    /** Slides a sleeping machine out for this cloud. Returns the call that switches its lamp on. */
    create(index) {
      // A phone has room for one machine under the words, so there each takes the last one's place.
      const phone = canvas.clientWidth <= COMPACT;
      const first = cells.find(q => q.c === SEATS[0][0] && q.r === SEATS[0][1]);
      const old = phone && first.logo > -1 ? first : cells.find(q => q.logo === index);
      const [c, r] = SEATS[used++ % SEATS.length];
      const cell = old || cells.find(q => q.c === c && q.r === r);
      if (old) used--;
      cell.logo = index; cell.lamp = 0;
      if (old) cell.out = 0.35;
      tween(cell, 'awake', 1, 0.7); tween(cell, 'out', 1, 1.3);
      if (still) draw();
      return () => { tween(cell, 'lamp', 1, 0.6); if (still) draw(); };
    }
  };
}
