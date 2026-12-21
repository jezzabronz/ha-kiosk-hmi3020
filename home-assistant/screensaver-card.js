// screensaver-card v5 — full-screen living-sky screensaver for WallPanel (800x1280 portrait; landscape also supported).
// Sky colour follows the real sun and the current weather; animated clouds, rain, snow, hail, fog, stars,
// sun glow & rays, moon and lightning sit behind a clock, current weather, hourly forecast and sun & moon chart.
// Config: weather (required), sun (default sun.sun), moon_phase (optional sensor), hours (default 24),
//         fullscreen (true = fill the viewport), show_forecast / show_sun_moon / show_high_low (default true),
//         split_thirds (default true: with no panels, clock sits 1/3 down and weather 2/3 down).
//         Each show_*/split_thirds option also accepts an entity id (e.g. input_boolean.x) to toggle live.
//         Energy: show_energy + energy: {solar (PV power, hidden when 0), house (load power), battery_soc (%)}.
//         Testing: preview_time ("13:00" = show today at that time, ticking on), preview_weather (e.g. "partlycloudy"), preview_pv (kW).
//         pixel_shift: px (burn-in protection, daily at 03:00), or pixel_shift_x / pixel_shift_y separately;
//         pixel_shift_every: seconds (testing).
//         text_shadow: 0..1 soft slate shadow behind text and icons (omit = default faint shadow).
//         Night: night_text (text opacity after dark, e.g. 0.55; 1 = no dimming).
(() => {
  const TAG = 'screensaver-card';
  if (customElements.get(TAG)) return;

  // ---------- astronomy (after SunCalc by V. Agafonkin, BSD-2) ----------
  const RAD = Math.PI / 180, DAY = 864e5, OBL = RAD * 23.4397;
  const toDays = (t) => t / DAY - 0.5 + 2440588 - 2451545;
  const ra = (l, b) => Math.atan2(Math.sin(l) * Math.cos(OBL) - Math.tan(b) * Math.sin(OBL), Math.cos(l));
  const dec = (l, b) => Math.asin(Math.sin(b) * Math.cos(OBL) + Math.cos(b) * Math.sin(OBL) * Math.sin(l));
  const alt = (H, phi, d) => Math.asin(Math.sin(phi) * Math.sin(d) + Math.cos(phi) * Math.cos(d) * Math.cos(H));
  const azi = (H, phi, d) => Math.atan2(Math.sin(H), Math.cos(H) * Math.sin(phi) - Math.tan(d) * Math.cos(phi));
  const sidereal = (d, lw) => RAD * (280.16 + 360.9856235 * d) - lw;
  const sunCoords = (d) => {
    const M = RAD * (357.5291 + 0.98560028 * d);
    const L = M + RAD * (1.9148 * Math.sin(M) + 0.02 * Math.sin(2 * M) + 0.0003 * Math.sin(3 * M)) + RAD * 102.9372 + Math.PI;
    return { dec: dec(L, 0), ra: ra(L, 0) };
  };
  const moonCoords = (d) => {
    const L = RAD * (218.316 + 13.176396 * d), M = RAD * (134.963 + 13.064993 * d), F = RAD * (93.272 + 13.22935 * d);
    const l = L + RAD * 6.289 * Math.sin(M), b = RAD * 5.128 * Math.sin(F);
    return { ra: ra(l, b), dec: dec(l, b), dist: 385001 - 20905 * Math.cos(M) };
  };
  const sunPos = (t, lat, lon) => {
    const d = toDays(t), c = sunCoords(d), H = sidereal(d, RAD * -lon) - c.ra, phi = RAD * lat;
    return { alt: alt(H, phi, c.dec) / RAD, az: azi(H, phi, c.dec) / RAD };
  };
  const moonPos = (t, lat, lon) => {
    const d = toDays(t), c = moonCoords(d), H = sidereal(d, RAD * -lon) - c.ra, phi = RAD * lat;
    const h = alt(H, phi, c.dec), hh = Math.max(h, 0);
    return { alt: (h + 0.0002967 / Math.tan(hh + 0.00312536 / (hh + 0.08901179))) / RAD, az: azi(H, phi, c.dec) / RAD };
  };
  const sunAlt = (t, lat, lon) => sunPos(t, lat, lon).alt;
  const moonAlt = (t, lat, lon) => moonPos(t, lat, lon).alt;
  const moonPhase = (t) => {
    const d = toDays(t), s = sunCoords(d), m = moonCoords(d), sd = 149598000;
    const phi = Math.acos(Math.sin(s.dec) * Math.sin(m.dec) + Math.cos(s.dec) * Math.cos(m.dec) * Math.cos(s.ra - m.ra));
    const inc = Math.atan2(sd * Math.sin(phi), m.dist - sd * Math.cos(phi));
    const ang = Math.atan2(Math.cos(s.dec) * Math.sin(s.ra - m.ra),
      Math.sin(s.dec) * Math.cos(m.dec) - Math.cos(s.dec) * Math.sin(m.dec) * Math.cos(s.ra - m.ra));
    return { fraction: (1 + Math.cos(inc)) / 2, phase: 0.5 + 0.5 * inc * (ang < 0 ? -1 : 1) / Math.PI };
  };

  // ---------- colour ----------
  const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
  const f1 = (n) => Math.round(n * 10) / 10;
  const hexA = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
  const mixA = (A, B, t) => A.map((v, i) => v + (B[i] - v) * t);
  const css = (A) => `rgb(${A.map(Math.round).join(',')})`;
  // sky by sun altitude: [alt, top, middle, horizon] — lighter blues by day
  const SKY = [
    [-90, '#02040b', '#070d1f', '#111a38'],
    [-14, '#040814', '#0d1734', '#1f2856'],
    [-6, '#16205a', '#3a3a7e', '#9a5a82'],
    [0, '#2a4a8e', '#6d68a8', '#f39a6a'],
    [6, '#2f66ad', '#5f90cc', '#e4b98c'],
    [18, '#2a6bbd', '#4f8fd4', '#8fbfe8'],
    [90, '#2766b8', '#4a8ad0', '#86b8e4'],
  ].map(([a, ...c]) => [a, ...c.map(hexA)]);
  const skyAt = (a) => {
    let i = 0;
    while (i < SKY.length - 2 && a > SKY[i + 1][0]) i++;
    const [a0, ...c0] = SKY[i], [a1, ...c1] = SKY[i + 1], t = clamp((a - a0) / (a1 - a0), 0, 1);
    return c0.map((c, k) => mixA(c, c1[k], t));
  };
  // weather greys (shade 0 light .. 3 storm), day and night
  const TD = ['#a9b6c6', '#8f9cad', '#6f7a8b', '#4b5264'].map(hexA), TN = ['#1a2030', '#141925', '#10141e', '#0b0d14'].map(hexA);
  const CD = ['#ffffff', '#d5dce6', '#a7b1bf', '#6a7285'].map(hexA), CN = ['#4f5a76', '#363e52', '#2a303f', '#1b1f2b'].map(hexA);
  // cover 0..1, clouds count, sky tint, shade, precipitation, storm, fog, sun rays
  const WX = {
    sunny: { cover: 0, clouds: 0, tint: 0, shade: 0, rays: 1 },
    'clear-night': { cover: 0, clouds: 0, tint: 0, shade: 0, rays: 1 },
    partlycloudy: { cover: 0.3, clouds: 5, tint: 0.08, shade: 0 },
    cloudy: { cover: 0.9, clouds: 9, tint: 0.55, shade: 1 },
    fog: { cover: 0.9, clouds: 3, tint: 0.6, shade: 1, fog: 1 },
    rainy: { cover: 1, clouds: 9, tint: 0.6, shade: 2, rain: 0.5 },
    pouring: { cover: 1, clouds: 10, tint: 0.75, shade: 2, rain: 1 },
    lightning: { cover: 1, clouds: 10, tint: 0.8, shade: 3, storm: 1 },
    'lightning-rainy': { cover: 1, clouds: 10, tint: 0.82, shade: 3, rain: 0.8, storm: 1 },
    snowy: { cover: 1, clouds: 8, tint: 0.5, shade: 1, snow: 0.7 },
    'snowy-rainy': { cover: 1, clouds: 9, tint: 0.6, shade: 2, rain: 0.35, snow: 0.4 },
    hail: { cover: 1, clouds: 10, tint: 0.7, shade: 2, hail: 0.7 },
    windy: { cover: 0.2, clouds: 4, tint: 0.08, shade: 0 },
    'windy-variant': { cover: 0.7, clouds: 8, tint: 0.4, shade: 1 },
    exceptional: { cover: 0.6, clouds: 6, tint: 0.5, shade: 2 },
  };

  const PHASES = { new_moon: 'New moon', waxing_crescent: 'Waxing crescent', first_quarter: 'First quarter', waxing_gibbous: 'Waxing gibbous', full_moon: 'Full moon', waning_gibbous: 'Waning gibbous', last_quarter: 'Last quarter', waning_crescent: 'Waning crescent' };
  const phaseKey = (p) => (p < 0.03 || p > 0.97 ? 'new_moon' : p < 0.22 ? 'waxing_crescent' : p < 0.28 ? 'first_quarter' : p < 0.47 ? 'waxing_gibbous' : p < 0.53 ? 'full_moon' : p < 0.72 ? 'waning_gibbous' : p < 0.78 ? 'last_quarter' : 'waning_crescent');
  // moon disc centred on 0,0; lit limb mirrored for waning and for the southern hemisphere
  const moonShape = (p, r, south) => {
    const k = Math.cos(2 * Math.PI * p), rx = f1(Math.abs(k) * r), mirror = (p > 0.5) !== south;
    return `<circle class="moon-dark" r="${r}"/><path class="moon-lit" d="M0 ${-r}A${r} ${r} 0 0 1 0 ${r}A${rx} ${r} 0 0 ${k > 0 ? 0 : 1} 0 ${-r}Z"${mirror ? ' transform="scale(-1 1)"' : ''}/>`;
  };

  // ---------- weather icons (64x64) ----------
  const CLOUD = 'M20 46H46A9 9 0 0 0 47 28A13 13 0 0 0 22 25A10.5 10.5 0 0 0 20 46Z';
  const BOLT = '<path class="bolt" d="M35 42l-8 11h6l-3 9 10-13h-6l4-7z"/>';
  const WIND = '<path class="wind" d="M8 26h30a6 6 0 1 0-6-6M8 36h42a6 6 0 1 1-6 6M8 46h22"/>';
  const sunG = (cx, cy, r) => {
    let rays = '';
    for (let i = 0; i < 8; i++) {
      const a = i * 45 * RAD, c = Math.cos(a), s = Math.sin(a);
      rays += `<line x1="${f1(cx + c * (r + 4))}" y1="${f1(cy + s * (r + 4))}" x2="${f1(cx + c * (r + 9))}" y2="${f1(cy + s * (r + 9))}"/>`;
    }
    return `<g class="rays">${rays}</g><circle class="sun" cx="${cx}" cy="${cy}" r="${r}"/>`;
  };
  const moonG = (cx, cy, r) => {
    const x = f1(cx + r * 0.5), y1 = f1(cy - r * 0.866), y2 = f1(cy + r * 0.866), ri = f1(r * 0.9);
    return `<path class="moonc" d="M${x} ${y1}A${r} ${r} 0 1 0 ${x} ${y2}A${ri} ${ri} 0 0 1 ${x} ${y1}Z"/>`;
  };
  const cloud = (cls = '', tf = '') => `<g${tf ? ` transform="${tf}"` : ''}><path class="cl ${cls}" d="${CLOUD}"/></g>`;
  const drops = (xs) => xs.map((x, i) => `<line class="drop" x1="${x}" y1="50" x2="${x - 3}" y2="57" style="animation-delay:${f1((i * 0.37) % 1.1)}s"/>`).join('');
  const flakes = (xs, cls = 'flake') => xs.map((x, i) => `<circle class="${cls}" cx="${x}" cy="${52 + (i % 2) * 4}" r="2.4" style="animation-delay:${f1(i * 0.6)}s"/>`).join('');
  const STARLETS = '<circle class="tw" cx="52" cy="14" r="1.8"/><circle class="tw" cx="56" cy="32" r="1.2" style="animation-delay:1.1s"/><circle class="tw" cx="46" cy="50" r="1.4" style="animation-delay:.6s"/>';
  function wIcon(cond, night, anim, attrs = '') {
    const behind = night ? moonG(24, 22, 11) : sunG(24, 22, 8);
    let s;
    switch (cond) {
      case 'sunny': case 'clear-night': s = night ? moonG(28, 32, 18) + STARLETS : sunG(32, 32, 13); break;
      case 'partlycloudy': s = behind + cloud('drift', 'translate(4 6)'); break;
      case 'cloudy': s = cloud('back drift2', 'translate(10 -8) scale(.8)') + cloud('drift'); break;
      case 'fog': s = cloud('back') + '<path class="fogl" d="M14 52h36M20 58h28"/>'; break;
      case 'rainy': s = cloud('dark drift') + drops([24, 33, 42]); break;
      case 'pouring': s = cloud('dark drift') + drops([20, 27, 34, 41, 48]); break;
      case 'snowy': s = cloud('drift') + flakes([22, 32, 42]); break;
      case 'snowy-rainy': s = cloud('drift') + drops([24, 42]) + flakes([33]); break;
      case 'hail': s = cloud('dark') + flakes([22, 32, 42], 'flake hail'); break;
      case 'lightning': s = cloud('dark') + BOLT; break;
      case 'lightning-rainy': s = cloud('dark') + drops([20, 46]) + BOLT; break;
      case 'windy': s = WIND; break;
      case 'windy-variant': s = cloud('back', 'translate(0 -8)') + WIND; break;
      default: s = '<circle class="exc" cx="32" cy="32" r="20"/><path class="excm" d="M32 21v14M32 43v1"/>';
    }
    return `<svg viewBox="0 0 64 64" class="wi${anim ? ' anim' : ''}"${attrs}>${s}</svg>`;
  }
  // pixel-shift cycle (x, y multipliers): centre, then corners and edges spread apart
  const PSHIFT = [[0, 0], [-1, -1], [1, 1], [1, -1], [-1, 1], [0, -1], [0, 1], [-1, 0], [1, 0]];
  const dayCond = (cond, night) => (night && cond === 'sunny' ? 'clear-night' : !night && cond === 'clear-night' ? 'sunny' : cond);

  // ---------- static pieces ----------
  let seed = 11;
  const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const STARS = Array.from({ length: 110 }, () => `<i style="left:${(rnd() * 100).toFixed(1)}%;top:${(rnd() * 75).toFixed(1)}%;--s:${(1 + rnd() * 1.8).toFixed(1)}px;animation-delay:${(rnd() * 5).toFixed(1)}s"></i>`).join('');
  const hash = (i, k) => { const x = Math.sin(i * 12.9898 + k * 78.233) * 43758.5453; return x - Math.floor(x); };
  const CL = Array.from({ length: 10 }, (_, i) => ({ w: 34 + hash(i, 1) * 30, y: hash(i, 2), d: 160 + hash(i, 3) * 140, dl: hash(i, 4), o: 0.65 + hash(i, 5) * 0.3 }));

  const CSS = `
:host{display:block}
ha-card{display:block;position:relative;overflow:hidden;border:none;border-radius:var(--ha-card-border-radius,28px);color:#fff;container-type:inline-size;--u:min(1.35cqi,10px);
 background:linear-gradient(180deg,var(--sky0,#0d1734) 0%,var(--sky1,#1d2a55) 55%,var(--sky2,#3a3f70) 100%);text-shadow:0 1px 10px rgba(0,0,0,.35)}
ha-card.full{border-radius:0;height:100vh;height:100dvh;--u:min(1vw,1.6vh)}
.scene{position:absolute;inset:0;overflow:hidden;pointer-events:none}
.sunrays{position:absolute;left:var(--sx);top:var(--sy);width:120vmax;height:120vmax;transform:translate(-50%,-50%);opacity:var(--rays,0);transition:opacity 4s}
.sunrays::before{content:'';position:absolute;inset:0;border-radius:50%;background:repeating-conic-gradient(rgba(255,255,255,.07) 0 5deg,transparent 5deg 15deg);
 -webkit-mask:radial-gradient(circle,#000 0,rgba(0,0,0,.55) 18%,transparent 52%);mask:radial-gradient(circle,#000 0,rgba(0,0,0,.55) 18%,transparent 52%);animation:spin 360s linear infinite}
.sunglow{position:absolute;left:var(--sx);top:var(--sy);width:95vmin;height:95vmin;transform:translate(-50%,-50%);border-radius:50%;opacity:var(--sgo,0);transition:opacity 4s;
 background:radial-gradient(circle,rgba(255,252,232,.95) 0,rgba(255,230,160,.6) 6%,rgba(255,208,115,.2) 22%,rgba(255,200,100,0) 55%);animation:breathe 9s ease-in-out infinite alternate}
.stars{position:absolute;inset:0;opacity:var(--stars,0);transition:opacity 6s}
.stars i{position:absolute;width:var(--s);height:var(--s);border-radius:50%;background:#fff;box-shadow:0 0 6px rgba(255,255,255,.8);animation:twinkle 3.6s ease-in-out infinite alternate}
.skymoon{position:absolute;left:var(--mx);top:var(--my);width:8vmin;height:8vmin;transform:translate(-50%,-50%);opacity:var(--mo,0);transition:opacity 4s}
.skymoon::before{content:'';position:absolute;inset:-160%;border-radius:50%;background:radial-gradient(circle,rgba(210,225,255,.35),rgba(210,225,255,0) 60%)}
.skymoon svg{position:relative;width:100%;height:100%;overflow:visible;filter:drop-shadow(0 0 10px rgba(225,235,255,.8))}
.skymoon .moon-dark{fill:rgba(40,50,80,.25)}
.clouds{position:absolute;inset:0}
.cloud{position:absolute;left:0;top:var(--y);width:var(--w);aspect-ratio:2.6;opacity:var(--co);will-change:transform;animation:cloudmove var(--d) linear infinite;animation-delay:var(--dl);
 background:radial-gradient(closest-side,var(--cc) 30%,transparent) 0% 85%/42% 70% no-repeat,radial-gradient(closest-side,var(--cc) 30%,transparent) 28% 20%/44% 90% no-repeat,
  radial-gradient(closest-side,var(--cc) 30%,transparent) 62% 8%/40% 95% no-repeat,radial-gradient(closest-side,var(--cc) 30%,transparent) 100% 80%/42% 70% no-repeat,
  radial-gradient(closest-side,var(--cc) 40%,transparent) 50% 100%/95% 55% no-repeat;transition:opacity 4s}
.fog{position:absolute;inset:0;opacity:0;transition:opacity 4s}
.fog i{position:absolute;left:-30%;width:160%;height:28%;top:var(--y);background:radial-gradient(ellipse at center,rgba(228,234,242,.5),rgba(228,234,242,0) 70%);animation:fogdrift var(--d) ease-in-out infinite alternate}
.cv{position:absolute;inset:0;width:100%;height:100%}
.flash{position:absolute;inset:0;background:#dfe7ff;opacity:0}
.flash.go{animation:lflash 1.4s ease-out}
.boltsvg{position:absolute;inset:0;width:100%;height:100%;opacity:0}
.boltsvg path{fill:none;stroke:#f4f7ff;stroke-width:2.5;vector-effect:non-scaling-stroke;filter:drop-shadow(0 0 6px #b9c8ff)}
.boltsvg.go{animation:lbolt 1.4s ease-out}
.scrim{position:absolute;inset:0;background:linear-gradient(90deg,rgba(0,10,30,.22),rgba(0,10,30,0) 62%)}
.wrap{position:relative;box-sizing:border-box;opacity:var(--txt-op,1);transition:opacity 4s;transform:translate(var(--px,0px),var(--py,0px));padding:calc(var(--u)*3.4);display:flex;flex-direction:column;gap:calc(var(--u)*5.2)}
.full .wrap{height:100%;display:grid;grid-template-columns:minmax(0,46fr) minmax(0,54fr);gap:calc(var(--u)*7.2);padding:calc(var(--u)*3.4) calc(var(--u)*4);align-items:center}
.left{display:flex;flex-direction:column;gap:calc(var(--u)*6.4)}
.right{display:flex;flex-direction:column;gap:calc(var(--u)*4)}
.time{font-weight:300;line-height:.88;font-variant-numeric:tabular-nums;letter-spacing:-.035em;white-space:nowrap}
.tt{font-size:calc(var(--u)*12)}
.ts{font-size:calc(var(--u)*3.4);opacity:.55;margin-left:.15em;letter-spacing:0}
.tap{font-size:calc(var(--u)*3);opacity:.8;margin-left:.35em;font-weight:400;letter-spacing:0}
.date{margin-top:calc(var(--u)*2.6);font-size:calc(var(--u)*2.8);display:flex;gap:.35em;flex-wrap:wrap}
.date .wd{font-weight:600}.date .dm{font-weight:300;opacity:.9}
.nowbox{min-width:0}
.now{display:flex;align-items:center;gap:calc(var(--u)*2)}
.now .wi{width:calc(var(--u)*11);height:calc(var(--u)*11);flex:none;overflow:visible}
.temp{font-size:calc(var(--u)*7.6);font-weight:300;line-height:1;white-space:nowrap}
.temp small{font-size:.42em;opacity:.75;margin-left:.06em;vertical-align:top;line-height:1.7}
.cond{font-size:calc(var(--u)*2.6);opacity:.95;margin-top:.4em}
.hl{font-size:calc(var(--u)*2);opacity:.82;margin-top:.15em}
.chips{display:flex;flex-wrap:wrap;gap:calc(var(--u)*1.2) calc(var(--u)*2.2);margin-top:calc(var(--u)*4);font-size:calc(var(--u)*1.9);opacity:.92}
.chips span{display:inline-flex;align-items:center;gap:6px}
.chips ha-icon{--mdc-icon-size:1.2em;opacity:.85}
ha-icon{--mdc-icon-size:1.2em}
.panel{background:rgba(6,14,36,.24);border:1px solid rgba(255,255,255,.14);border-radius:calc(var(--u)*2);padding:calc(var(--u)*1.5) calc(var(--u)*2)}
.ph{display:flex;justify-content:space-between;align-items:baseline;gap:12px;font-size:calc(var(--u)*1.35);text-transform:uppercase;letter-spacing:.12em;opacity:.8;margin-bottom:calc(var(--u)*1.2)}
.fc svg,.sky svg{display:block;width:100%;height:auto;overflow:visible}
.empty{opacity:.6;padding:24px 0;text-align:center}
.fc .tl{fill:none;stroke:url(#ss-tg);stroke-width:4.5;stroke-linecap:round;stroke-linejoin:round;filter:drop-shadow(0 0 6px rgba(255,170,90,.45))}
.fc .dot{fill:#fff}
.fc .tv{fill:#fff;font-size:30px;font-weight:500;text-anchor:middle}
.fc .hr{fill:rgba(255,255,255,.7);font-size:23px;text-anchor:middle}
.fc .pb{fill:#6ec1ff;opacity:.9}
.fc .dsep{stroke:rgba(255,255,255,.3);stroke-width:1.5;stroke-dasharray:3 6}
.fc .dlab{fill:rgba(255,255,255,.8);font-size:19px;font-weight:600;letter-spacing:.1em}
.arc .ground{fill:rgba(0,0,0,.2)}
.arc .hz{stroke:rgba(255,255,255,.55);stroke-width:1.5}
.arc .tk{stroke:rgba(255,255,255,.55);stroke-width:1.5}
.arc .ticktxt{fill:rgba(255,255,255,.65);font-size:22px;text-anchor:middle}
.arc .sl{fill:none;stroke:#ffc94a;stroke-width:4;stroke-linejoin:round;filter:drop-shadow(0 0 5px rgba(255,190,70,.6))}
.arc .sl0{fill:none;stroke:rgba(255,201,74,.35);stroke-width:2;stroke-dasharray:4 7}
.arc .ml{fill:none;stroke:#dce4f5;stroke-width:3;stroke-linejoin:round}
.arc .ml0{fill:none;stroke:rgba(205,216,239,.3);stroke-width:1.5;stroke-dasharray:3 7}
.arc .nl{stroke:rgba(255,255,255,.45);stroke-width:1.5;stroke-dasharray:2 6}
.arc .sm{fill:#ffd36b;filter:drop-shadow(0 0 12px rgba(255,200,80,.95))}
.arc .mm{filter:drop-shadow(0 0 7px rgba(220,230,255,.65))}
.arc .below{opacity:.45}
.moon-dark{fill:#2a3452}.moon-lit{fill:#eef2fa}
.evs{display:grid;grid-template-columns:repeat(4,1fr);gap:calc(var(--u)*1.2);margin-top:calc(var(--u)*2)}
.ev{display:flex;flex-direction:column;align-items:center;gap:2px;padding:calc(var(--u)*.5) 4px;border-radius:calc(var(--u)*1.2);font-size:calc(var(--u)*1.5);text-align:center}
.ev ha-icon{color:#ffc94a;--mdc-icon-size:calc(var(--u)*2.3)}
.ev.dim ha-icon{opacity:.6}.ev.moon ha-icon{color:#dce4f5}
.ev .l{opacity:.75;font-size:.82em}.ev .v{font-weight:600;font-variant-numeric:tabular-nums}
.ev.next{background:rgba(255,255,255,.14);box-shadow:inset 0 0 0 1px rgba(255,255,255,.22)}
.ev svg{width:calc(var(--u)*2.3);height:calc(var(--u)*2.3);overflow:visible;filter:drop-shadow(0 0 5px rgba(220,230,255,.5))}
.wi .rays line{stroke:#ffc94a;stroke-width:3;stroke-linecap:round}
.wi .sun{fill:#ffcf4d;filter:drop-shadow(0 0 5px rgba(255,190,60,.75))}
.wi .moonc{fill:#eef2fb;filter:drop-shadow(0 0 5px rgba(210,225,255,.6))}
.wi .tw{fill:#fff}
.wi .cl{fill:#e6edf7}.wi .cl.back{fill:#aebbd0}.wi .cl.dark{fill:#9eabc2}
.wi .drop{stroke:#6ec1ff;stroke-width:3;stroke-linecap:round}
.wi .flake{fill:#fff}.wi .hail{fill:#d8f0ff}
.wi .bolt{fill:#ffd84a;filter:drop-shadow(0 0 4px rgba(255,220,80,.8))}
.wi .fogl,.wi .wind{stroke:#d2dbe8;stroke-width:3.2;stroke-linecap:round;fill:none}
.wi .exc{fill:none;stroke:#ffb35c;stroke-width:3}.wi .excm{stroke:#ffb35c;stroke-width:4;stroke-linecap:round}
.wi.anim .rays{transform-box:fill-box;transform-origin:center;animation:spin 24s linear infinite}
.wi.anim .drift{animation:drift 6s ease-in-out infinite alternate}
.wi.anim .drift2{animation:drift 8s ease-in-out infinite alternate-reverse}
.wi.anim .drop{animation:fall 1.1s linear infinite}
.wi.anim .flake{animation:snow 2.4s linear infinite}
.wi.anim .bolt{animation:flash 4s infinite}
.wi.anim .tw{animation:twinkle 2.2s ease-in-out infinite alternate}
.wi.anim .wind{stroke-dasharray:60 14;animation:gust 3s linear infinite}
@keyframes spin{to{transform:rotate(360deg)}}
@keyframes drift{from{transform:translateX(-2px)}to{transform:translateX(3px)}}
@keyframes fall{0%{transform:translate(1px,-5px);opacity:0}25%{opacity:1}100%{transform:translate(-2px,8px);opacity:0}}
@keyframes snow{0%{transform:translate(0,-5px);opacity:0}30%{opacity:1}100%{transform:translate(2px,8px);opacity:0}}
@keyframes flash{0%,82%,90%,100%{opacity:.25}85%,94%{opacity:1}}
@keyframes twinkle{from{opacity:.25}to{opacity:1}}
@keyframes gust{to{stroke-dashoffset:-74}}
@keyframes cloudmove{from{transform:translateX(-70vw)}to{transform:translateX(110vw)}}
@keyframes fogdrift{from{transform:translateX(-8%)}to{transform:translateX(8%)}}
@keyframes breathe{from{transform:translate(-50%,-50%) scale(.96)}to{transform:translate(-50%,-50%) scale(1.04)}}
@keyframes lflash{0%{opacity:0}4%{opacity:.3}9%{opacity:.04}14%{opacity:.2}100%{opacity:0}}
@keyframes lbolt{0%{opacity:0}4%{opacity:.9}9%{opacity:0}14%{opacity:.7}30%{opacity:0}100%{opacity:0}}
.time{display:flex;align-items:center}
.tside{display:inline-flex;flex-direction:column;justify-content:center;gap:.24em;margin-left:.25em;line-height:1}
.tside .ts,.tside .tap{margin-left:0}
.full .left{align-items:center;text-align:center}
.full .time,.full .date{justify-content:center}
.full .nowbox{display:flex;flex-direction:column;align-items:center}
.full .now .wi{width:calc(var(--u)*6.5);height:calc(var(--u)*6.5)}
.full .temp{font-size:calc(var(--u)*4.6)}
.full .cond{font-size:calc(var(--u)*1.9)}
.full .hl{font-size:calc(var(--u)*1.6)}
.full .now{text-align:left}
.full .chips{justify-content:center;font-size:calc(var(--u)*1.6);margin-top:calc(var(--u)*2.4)}
.evs{grid-template-columns:repeat(3,1fr)}
@media (orientation:portrait){ha-card.full{--u:min(1.6vw,1vh)}
 .full .tt{font-size:calc(var(--u)*17)}
 .full .ts{font-size:calc(var(--u)*3.6)}
 .full .tap{font-size:calc(var(--u)*3.2)}
 .full .date{font-size:calc(var(--u)*3.2)}
 .full .wrap{grid-template-columns:minmax(0,1fr);align-content:space-evenly;align-items:stretch;gap:calc(var(--u)*6);padding:calc(var(--u)*4) calc(var(--u)*3.6)}
 .full .scrim{background:linear-gradient(180deg,rgba(0,10,30,.25),rgba(0,10,30,0) 45%)}}
.timebox,.nowbox,.energy{position:relative;isolation:isolate}
.timebox::before,.nowbox::before,.energy::before{content:'';position:absolute;z-index:-1;left:50%;top:50%;transform:translate(-50%,-50%);pointer-events:none;
 background:radial-gradient(closest-side,rgba(4,14,38,.24),rgba(4,14,38,.14) 35%,rgba(4,14,38,.05) 70%,rgba(4,14,38,0));opacity:var(--shade,0);transition:opacity 4s}
.timebox::before{width:calc(var(--u)*76);height:200%}
.nowbox::before{width:calc(var(--u)*66);height:250%}
.nowbox{text-shadow:0 1px 3px rgba(0,0,0,.35),0 2px 14px rgba(0,0,0,.35)}
.full.solo .wrap{grid-template-columns:minmax(0,1fr);justify-items:center;align-content:center}
.full.solo.thirds .left{position:absolute;inset:0;display:block}
.full.solo.thirds .timebox,.full.solo.thirds .nowbox{position:absolute;left:0;right:0;transform:translateY(-50%)}
.full.solo.thirds .timebox{top:33.33%}.full.solo.thirds .nowbox{top:66.67%}
.energy{width:100%;text-shadow:0 1px 3px rgba(0,0,0,.35),0 2px 12px rgba(0,0,0,.3)}
.energy::before{display:none}
.tsh,.tsh .nowbox,.tsh .energy{text-shadow:0 0 16px rgba(20,30,50,calc(.6*var(--ts,1))),0 2px 40px rgba(20,30,50,calc(.45*var(--ts,1)))}
.tsh .wi,.tsh .eflow ha-icon{filter:drop-shadow(0 0 14px rgba(20,30,50,calc(.5*var(--ts,1))))}
.full .energy{position:absolute;left:0;right:0;bottom:calc(var(--u)*4)}
.eflow{display:flex;justify-content:center;align-items:center;flex-wrap:wrap;gap:calc(var(--u)*1) calc(var(--u)*3);font-size:calc(var(--u)*2.1);font-weight:400;font-variant-numeric:tabular-nums;opacity:.92}
.eflow span{display:inline-flex;align-items:center;gap:.4em}
.eflow ha-icon{--mdc-icon-size:1.35em;opacity:.9}
.eflow .pv ha-icon{color:#ffd36b;opacity:1}
.eflow .bt ha-icon{color:#a8f0c9}
.hilo{display:flex;justify-content:center;gap:calc(var(--u)*2.4);margin-top:calc(var(--u)*3.2);font-size:calc(var(--u)*2.2);opacity:.92}
.hilo:empty{display:none}
.hilo b{font-weight:600;margin-left:.2em}
@container (max-width:560px){.evs{grid-template-columns:repeat(2,1fr)}}
@media (prefers-reduced-motion:reduce){.cloud,.sunrays::before,.sunglow,.fog i{animation:none}}
`;

  class ScreensaverCard extends HTMLElement {
    static getStubConfig(hass) {
      return { weather: Object.keys(hass.states).find((e) => e.startsWith('weather.')) || 'weather.home' };
    }
    setConfig(c) {
      if (!c || !c.weather) throw new Error('screensaver-card: set "weather" to a weather entity');
      const prev = this._cfg && this._cfg.weather;
      this._cfg = { sun: 'sun.sun', hours: 24, ...c };
      if (prev && prev !== c.weather) { this._unsub(); this._fc = this._daily = null; this._subFail = false; }
      this._nowHtml = this._chipsHtml = this._hlHtml = this._evHtml = this._wxKey = this._moonKey = this._pvKey = this._eKey = this._eSig = null;
      if (this._q) { this._build(); this._flagKey = this._flags(); }
      if (this._hass) this._refresh();
    }
    getCardSize() { return 12; }
    getGridOptions() { return { columns: 'full', rows: 'auto' }; }

    set hass(h) {
      this._hass = h;
      const fk = this._flags();
      if (!this._q) { this._build(); this._flagKey = fk; }
      else if (fk !== this._flagKey) {
        // a toggle helper changed: rebuild the layout live
        this._flagKey = fk;
        this._build();
        this._nowHtml = this._chipsHtml = this._hlHtml = this._evHtml = this._wxKey = this._moonKey = this._eKey = this._eSig = null;
        if (this._f) this._refresh();
      }
      this._fmt();
      const w = h.states[this._cfg.weather], s = h.states[this._cfg.sun];
      let nowDirty = false;
      if (w !== this._w) {
        this._w = w; nowDirty = true;
        if (!this._subOk && w) {
          this._fc = w.attributes.forecast_hourly || w.attributes.forecast || this._fc;
          this._daily = w.attributes.forecast_daily || this._daily;
          this._renderForecast();
        }
        this._applyWeather();
      }
      if (s !== this._s) { this._s = s; nowDirty = true; }
      if (nowDirty) this._renderNow();
      if (this._q.eflow) {
        const sig = this._eIds().map((id) => h.states[id]), old = this._eSig || [];
        if (sig.some((s, i) => s !== old[i])) { this._eSig = sig; this._renderEnergy(); }
      }
      if (!this._ready) { this._ready = true; this._refresh(); }
      this._subscribe();
    }

    // option value: true/false, or an entity id (e.g. input_boolean.x) whose state 'on' means true
    _flag(k) {
      const v = this._cfg[k];
      if (typeof v === 'string') { const s = this._hass && this._hass.states[v]; return s ? s.state === 'on' : true; }
      return v !== false;
    }
    // current time, or a fixed preview_time ("HH:MM", today) that then keeps ticking forward
    _now() {
      const real = Date.now(), pt = this._cfg && this._cfg.preview_time;
      if (!pt || !this._f) return real;
      const m = /^(\d{1,2}):(\d{2})$/.exec(String(pt).trim());
      if (!m) return real;
      if (this._pvKey !== pt) {
        const p = this._p(real), cur = (+p.hour % 24) * 3600 + +p.minute * 60 + +p.second;
        this._pvOff = (+m[1] * 3600 + +m[2] * 60 - cur) * 1000;
        this._pvKey = pt;
      }
      return real + this._pvOff;
    }
    _cond() { return this._cfg.preview_weather || (this._w ? this._w.state : 'sunny'); }
    _flags() { return ['show_forecast', 'show_sun_moon', 'split_thirds', 'show_high_low', 'show_energy'].map((k) => (this._flag(k) ? 1 : 0)).join(''); }

    connectedCallback() {
      if (!this._timer) this._timer = setInterval(() => this._tick(), 1000);
      if (this._hass && this._q) { this._refresh(); this._subscribe(); this._particles(); this._storm(); }
    }
    disconnectedCallback() {
      clearInterval(this._timer); this._timer = null;
      clearTimeout(this._stT);
      if (this._raf) { cancelAnimationFrame(this._raf); this._raf = null; }
      this._unsub();
    }
    _unsub() {
      (this._unsubs || []).forEach((u) => { try { u(); } catch (e) { /* already closed */ } });
      this._unsubs = null; this._subOk = false;
    }
    async _subscribe() {
      if (this._subBusy || this._unsubs || this._subFail || !this._hass || !this.isConnected) return;
      this._subBusy = true;
      const conn = this._hass.connection, id = this._cfg.weather;
      const sub = (type, cb) => conn.subscribeMessage(cb, { type: 'weather/subscribe_forecast', forecast_type: type, entity_id: id });
      try {
        const u = [await sub('hourly', (e) => { this._fc = e.forecast || []; this._renderForecast(); })];
        try { u.push(await sub('daily', (e) => { this._daily = e.forecast || []; this._renderNow(); })); } catch (e) { /* daily optional */ }
        if (this.isConnected) { this._unsubs = u; this._subOk = true; } else u.forEach((f) => f());
      } catch (e) { this._subFail = true; }
      this._subBusy = false;
    }

    _build() {
      if (!this.shadowRoot) this.attachShadow({ mode: 'open' });
      const showFc = this._flag('show_forecast'), showSky = this._flag('show_sun_moon');
      const right = showFc || showSky ? ` <div class="right">${showFc ? '<div class="panel"><div class="ph"><span>Next <span class="nh"></span> hours</span><span class="rain"></span></div><div class="fc"></div></div>' : ''}${showSky ? '<div class="panel"><div class="ph"><span>Sun &amp; Moon</span><span class="dl"></span></div><div class="sky"></div><div class="evs"></div></div>' : ''}</div>` : '';
      this.shadowRoot.innerHTML = `<style>${CSS}</style><ha-card class="${this._cfg.fullscreen ? 'full' : ''}${right ? '' : ' solo'}${this._flag('split_thirds') ? ' thirds' : ''}${this._cfg.text_shadow != null ? ' tsh' : ''}">
<div class="scene">
 <div class="sunrays"></div><div class="sunglow"></div><div class="stars">${STARS}</div><div class="skymoon"></div>
 <div class="clouds"></div>
 <div class="fog"><i style="--y:52%;--d:46s"></i><i style="--y:66%;--d:58s"></i><i style="--y:80%;--d:39s"></i></div>
 <canvas class="cv"></canvas><div class="flash"></div>
 <svg class="boltsvg" viewBox="0 0 100 100" preserveAspectRatio="none"><path/></svg>
 <div class="scrim"></div>
</div>
<div class="wrap">
 <div class="left">
  <div class="timebox">
   <div class="time"><span class="tt"></span><span class="tside"><span class="ts"></span><span class="tap"></span></span></div>
   <div class="date"><span class="wd"></span><span class="dm"></span></div>
  </div>
  <div class="nowbox"><div class="now"></div><div class="chips"></div><div class="hilo"></div></div>
  ${this._cfg.energy && this._flag('show_energy') ? '<div class="energy"><div class="eflow"></div></div>' : ''}
 </div>
${right}
</div></ha-card>`;
      const $ = (s) => this.shadowRoot.querySelector(s);
      this._q = {
        card: $('ha-card'), tt: $('.tt'), ts: $('.ts'), tap: $('.tap'), wd: $('.wd'), dm: $('.dm'), now: $('.now'), chips: $('.chips'), hilo: $('.hilo'), eflow: $('.eflow'),
        fc: $('.fc'), nh: $('.nh'), rain: $('.rain'), sky: $('.sky'), evs: $('.evs'), dl: $('.dl'),
        clouds: $('.clouds'), fog: $('.fog'), cv: $('.cv'), flash: $('.flash'), bolt: $('.boltsvg'), skymoon: $('.skymoon'),
      };
      if (this._cfg.text_shadow != null) this._q.card.style.setProperty('--ts', clamp(+this._cfg.text_shadow, 0, 1));
      this._psIdx = null;
    }

    _fmt() {
      const h = this._hass, lang = (h.locale && h.locale.language) || h.language || 'en', tf = h.locale && h.locale.time_format;
      const tz = h.locale && h.locale.time_zone === 'local' ? undefined : h.config.time_zone;
      const key = [lang, tf, tz].join('|');
      if (key === this._fk) return;
      this._fk = key;
      const h12 = tf === '12' ? true : tf === '24' ? false : undefined;
      const mk = (o) => { try { return new Intl.DateTimeFormat(lang, { timeZone: tz, ...o }); } catch (e) { return new Intl.DateTimeFormat('en', { timeZone: tz, ...o }); } };
      this._f = {
        clock: mk({ hour: 'numeric', minute: '2-digit', second: '2-digit', hour12: h12 }),
        time: mk({ hour: 'numeric', minute: '2-digit', hour12: h12 }),
        hour: mk({ hour: 'numeric', hour12: h12 }),
        date: mk({ weekday: 'long', day: 'numeric', month: 'long' }),
        wd: mk({ weekday: 'short' }),
        parts: new Intl.DateTimeFormat('en-US', { timeZone: tz, hourCycle: 'h23', year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric', second: 'numeric' }),
      };
      this._S = null;
    }
    _p(t, f = this._f.parts) { const o = {}; for (const x of f.formatToParts(new Date(t))) o[x.type] = x.value; return o; }
    _dayKey(t) { const p = this._p(t); return `${p.year}-${p.month}-${p.day}`; }
    _dayStart(t) { const p = this._p(t); return t - ((+p.hour % 24) * 3600 + +p.minute * 60 + +p.second) * 1000 - (t % 1000); }

    _refresh() {
      if (!this._q || !this._f) return;
      this._lastMin = null;
      this._applyWeather();
      this._tick();
      this._renderNow();
      this._renderForecast();
      this._renderEnergy();
    }
    _tick() {
      if (!this._q || !this._f || !this._hass) return;
      const now = this._now(), c = this._p(now, this._f.clock);
      this._q.tt.textContent = `${c.hour}:${c.minute}`;
      this._q.ts.textContent = c.second || '';
      this._q.tap.textContent = c.dayPeriod || '';
      this._pixelShift(now);
      const min = Math.floor(now / 6e4);
      if (min === this._lastMin) return;
      this._lastMin = min;
      const d = this._p(now, this._f.date);
      this._q.wd.textContent = d.weekday || '';
      this._q.dm.textContent = `${d.day || ''} ${d.month || ''}`;
      this._renderScene();
      this._renderSky();
      if (min % 15 === 0) this._renderForecast();
    }

    // ----- burn-in protection -----
    _pixelShift(now) {
      const c = this._cfg, base = +c.pixel_shift || 0, st = this._q.card.style;
      const ax = c.pixel_shift_x != null ? +c.pixel_shift_x : base, ay = c.pixel_shift_y != null ? +c.pixel_shift_y : Math.round(base * 1.2);
      if (!ax && !ay) {
        if (this._psIdx != null) { this._psIdx = null; st.removeProperty('--px'); st.removeProperty('--py'); }
        return;
      }
      const every = +this._cfg.pixel_shift_every || 0;
      // testing: a new position every N seconds; normal: one position per day, changing at 03:00 local
      const idx = every > 0 ? Math.floor(now / 1000 / every) : Math.round(this._dayStart(now - 3 * 36e5) / DAY);
      if (idx === this._psIdx) return;
      this._psIdx = idx;
      const [dx, dy] = PSHIFT[((idx % 9) + 9) % 9];
      st.setProperty('--px', `${dx * ax}px`);
      st.setProperty('--py', `${dy * ay}px`);
    }

    // ----- weather scene -----
    _applyWeather() {
      if (!this._q) return;
      const cond = this._cond(), ws = (this._w && +this._w.attributes.wind_speed) || 0;
      const key = `${cond}|${Math.round(ws / 10)}`;
      if (key === this._wxKey) return;
      this._wxKey = key;
      const wx = (this._wx = WX[cond] || WX.exceptional);
      this._wind = ws;
      const speed = 1 + ws / 35, lowDeck = wx.cover > 0.8;
      this._q.clouds.innerHTML = CL.slice(0, wx.clouds).map((c) => {
        const d = f1(c.d / speed);
        return `<div class="cloud" style="--w:${f1(c.w * (lowDeck ? 1.25 : 1))}vw;--y:${f1(-6 + c.y * (lowDeck ? 62 : 40))}%;--d:${d}s;--dl:-${f1(c.dl * d)}s;--co:${f1(c.o)}"></div>`;
      }).join('');
      this._q.fog.style.opacity = wx.fog ? 1 : 0;
      this._renderScene();
      this._particles();
      this._storm();
    }
    _renderScene() {
      if (!this._q || !this._hass) return;
      const { latitude: lat, longitude: lon } = this._hass.config, now = this._now(), south = lat < 0;
      const sp = sunPos(now, lat, lon), mp = moonPos(now, lat, lon), wx = this._wx || WX.sunny, cover = wx.cover || 0, sh = wx.shade || 0;
      const dayF = clamp((sp.alt + 6) / 12, 0, 1);
      let cols = skyAt(sp.alt);
      if (wx.tint) { const g = mixA(TN[sh], TD[sh], dayF); cols = cols.map((c) => mixA(c, g, wx.tint)); }
      const st = this._q.card.style, set = (k, v) => st.setProperty(k, v);
      cols.forEach((c, i) => set(`--sky${i}`, css(c)));
      // the brighter the sky behind the text, the stronger the soft shade behind it (0 at night)
      const lum = (A) => (0.2126 * A[0] + 0.7152 * A[1] + 0.0722 * A[2]) / 255;
      set('--shade', clamp(((lum(cols[1]) + lum(cols[2])) / 2 - 0.3) / 0.35, 0, 1).toFixed(2));
      // facing the equator: east on the right in the southern hemisphere, on the left in the northern
      const px = (az) => `${f1(50 + (south ? 1 : -1) * Math.sin((az + 180) * RAD) * 44)}%`, py = (a) => `${f1(clamp(80 - a * 1.05, 6, 96))}%`;
      set('--stars', (clamp((-sp.alt - 3) / 9, 0, 1) * (1 - cover * 0.95)).toFixed(2));
      set('--sx', px(sp.az)); set('--sy', py(sp.alt));
      set('--sgo', (clamp((sp.alt + 5) / 10, 0, 1) * (1 - cover * 0.85)).toFixed(2));
      set('--rays', (clamp(sp.alt / 12, 0, 1) * (1 - cover) * (wx.rays ? 1 : 0.5)).toFixed(2));
      set('--mx', px(mp.az)); set('--my', py(mp.alt));
      const ph = moonPhase(now), mk = `${f1(ph.phase * 100)}`;
      set('--mo', mp.alt > 0 ? ((1 - cover * 0.9) * (0.35 + 0.65 * (1 - dayF)) * clamp(0.1 + ph.fraction * 1.5, 0, 1)).toFixed(2) : '0');
      set('--cc', css(mixA(CN[sh], CD[sh], dayF)));
      // night dimming: text eases down to night_text opacity as the sky darkens
      const nt = this._cfg.night_text != null ? clamp(+this._cfg.night_text, 0.1, 1) : 1;
      set('--txt-op', (1 - (1 - dayF) * (1 - nt)).toFixed(3));
      if (mk !== this._moonKey) { this._moonKey = mk; this._q.skymoon.innerHTML = `<svg viewBox="-12 -12 24 24">${moonShape(ph.phase, 11, south)}</svg>`; }
    }
    _particles() {
      const wx = this._wx || {}, on = !!(wx.rain || wx.snow || wx.hail);
      if (!on || !this.isConnected) {
        if (this._raf) { cancelAnimationFrame(this._raf); this._raf = null; }
        const c = this._q && this._q.cv;
        if (c) c.getContext('2d').clearRect(0, 0, c.width, c.height);
        return;
      }
      this._pr = []; this._ps = []; this._ph = [];
      if (!this._raf) { this._lt = 0; this._raf = requestAnimationFrame((t) => this._frame(t)); }
    }
    _frame(ts) {
      this._raf = requestAnimationFrame((t) => this._frame(t));
      if (ts - this._lt < 32) return; // ~30 fps is plenty for gentle weather
      const dt = this._lt ? Math.min(0.1, (ts - this._lt) / 1000) : 0.033;
      this._lt = ts;
      const card = this._q.card, cv = this._q.cv, w = card.clientWidth, h = card.clientHeight;
      if (!w || !h || !card.getClientRects().length) return;
      if (cv.width !== w || cv.height !== h) { cv.width = w; cv.height = h; }
      const ctx = cv.getContext('2d'), wx = this._wx, sc = h / 800, area = w / 1280, wind = 0.1 + (this._wind || 0) / 200;
      ctx.clearRect(0, 0, w, h);
      const top = (arr, n, mk) => { while (arr.length < n) arr.push(mk(true)); arr.length = n; };
      const rand = Math.random;
      // rain: two depth layers drawn as single paths
      top(this._pr, Math.round((wx.rain || 0) * 320 * area), (init) => ({ x: rand() * w * 1.3 - w * 0.2, y: init ? rand() * h : -30 - rand() * 60, z: 0.35 + rand() * 0.65 }));
      for (const far of [true, false]) {
        ctx.beginPath();
        for (const p of this._pr) {
          if ((p.z < 0.7) !== far) continue;
          const v = (850 + 650 * p.z) * sc * dt, len = (14 + 22 * p.z) * sc;
          p.y += v; p.x += v * wind;
          if (p.y > h + 30) { p.y = -30 - rand() * 60; p.x = rand() * w * 1.3 - w * 0.2; }
          ctx.moveTo(p.x, p.y); ctx.lineTo(p.x - len * wind, p.y - len);
        }
        ctx.strokeStyle = far ? 'rgba(200,215,240,.22)' : 'rgba(215,228,250,.42)';
        ctx.lineWidth = far ? 1 : 1.6;
        ctx.stroke();
      }
      // snow
      top(this._ps, Math.round((wx.snow || 0) * 180 * area), (init) => ({ x: rand() * w, y: init ? rand() * h : -10, z: 0.3 + rand() * 0.7, ph: rand() * 6.28 }));
      if (this._ps.length) {
        ctx.beginPath();
        for (const p of this._ps) {
          p.y += (30 + 55 * p.z) * sc * dt;
          p.x += (Math.sin(p.ph + ts / 1000 * (0.5 + p.z)) * 14 + wind * 40) * dt;
          if (p.y > h + 10) { p.y = -10; p.x = rand() * w; }
          if (p.x > w + 10) p.x = -10;
          const r = (1 + 2.3 * p.z) * sc;
          ctx.moveTo(p.x + r, p.y); ctx.arc(p.x, p.y, r, 0, 6.283);
        }
        ctx.fillStyle = 'rgba(255,255,255,.75)';
        ctx.fill();
      }
      // hail
      top(this._ph, Math.round((wx.hail || 0) * 150 * area), (init) => ({ x: rand() * w, y: init ? rand() * h : -10, z: 0.4 + rand() * 0.6 }));
      if (this._ph.length) {
        ctx.beginPath();
        for (const p of this._ph) {
          const v = (450 + 350 * p.z) * sc * dt;
          p.y += v; p.x += v * wind * 0.5;
          if (p.y > h + 10) { p.y = -10; p.x = rand() * w; }
          const r = (1.4 + 1.6 * p.z) * sc;
          ctx.moveTo(p.x + r, p.y); ctx.arc(p.x, p.y, r, 0, 6.283);
        }
        ctx.fillStyle = 'rgba(232,242,255,.8)';
        ctx.fill();
      }
    }
    _storm() {
      clearTimeout(this._stT);
      if (!(this._wx && this._wx.storm) || !this.isConnected) return;
      const next = () => { this._stT = setTimeout(() => { this._flash(); next(); }, 7000 + Math.random() * 15000); };
      next();
    }
    _flash() {
      const q = this._q;
      if (!q.card.getClientRects().length) return;
      let x = 15 + Math.random() * 70, y = 0, d = `M${f1(x)} 0`;
      const end = 55 + Math.random() * 20;
      while (y < end) { y += 4 + Math.random() * 7; x += (Math.random() - 0.5) * 8; d += ` L${f1(x)} ${f1(y)}`; }
      q.bolt.querySelector('path').setAttribute('d', d);
      for (const el of [q.flash, q.bolt]) { el.classList.remove('go'); void el.getBoundingClientRect(); el.classList.add('go'); }
    }

    // ----- foreground -----
    _renderNow() {
      if (!this._q || !this._hass) return;
      const w = this._w;
      if (!w) { this._q.now.innerHTML = `<div class="cond">${this._cfg.weather} not found</div>`; this._nowHtml = null; return; }
      const a = w.attributes, cond = this._cond(), { latitude: lat, longitude: lon } = this._hass.config;
      const night = sunAlt(this._now(), lat, lon) < -0.833;
      const label = this._hass.formatEntityState ? this._hass.formatEntityState({ ...w, state: cond }) : cond;
      let hl = '';
      const d = this._daily && this._daily[0];
      if (this._flag('show_high_low') && d && this._f && this._dayKey(Date.parse(d.datetime)) === this._dayKey(this._now()) && d.templow != null)
        hl = `<span>High <b>${Math.round(d.temperature)}°</b></span><span>Low <b>${Math.round(d.templow)}°</b></span>`;
      const html = `${wIcon(dayCond(cond, night), night, true)}<div><div class="temp">${a.temperature != null ? f1(+a.temperature) : '–'}<small>${a.temperature_unit || '°'}</small></div><div class="cond">${label}</div></div>`;
      if (html !== this._nowHtml) { this._nowHtml = html; this._q.now.innerHTML = html; }
      if (hl !== this._hlHtml) { this._hlHtml = hl; this._q.hilo.innerHTML = hl; }
      const chips = [];
      if (a.humidity != null) chips.push(['mdi:water-percent', `${Math.round(a.humidity)}%`]);
      if (a.wind_speed != null) chips.push(['mdi:weather-windy', `${Math.round(a.wind_speed)} ${a.wind_speed_unit || ''} ${a.wind_bearing != null ? a.wind_bearing : ''}`.trim()]);
      if (a.pressure != null) chips.push(['mdi:gauge', `${Math.round(a.pressure)} ${a.pressure_unit || ''}`.trim()]);
      const ch = chips.map(([i, t]) => `<span><ha-icon icon="${i}"></ha-icon>${t}</span>`).join('');
      if (ch !== this._chipsHtml) { this._chipsHtml = ch; this._q.chips.innerHTML = ch; }
    }

    // ----- energy -----
    _eIds() { return Object.values(this._cfg.energy || {}).filter((x) => typeof x === 'string'); }
    _eVal(key, power) {
      const id = this._cfg.energy && this._cfg.energy[key], s = id && this._hass.states[id];
      if (!s) return null;
      const v = parseFloat(s.state);
      if (!isFinite(v)) return null;
      const u = s.attributes.unit_of_measurement;
      if (power) return u === 'W' ? v / 1000 : u === 'MW' ? v * 1000 : v;
      return u === 'Wh' ? v / 1000 : u === 'MWh' ? v * 1000 : v;
    }
    _renderEnergy() {
      const q = this._q;
      if (!q || !q.eflow || !this._hass) return;
      const pv = this._cfg.preview_pv != null ? +this._cfg.preview_pv : this._eVal('solar', 1), house = this._eVal('house', 1), soc = this._eVal('battery_soc');
      const fmt = (kw) => `${Math.abs(kw).toFixed(1)} kW`; // always one decimal: 2.0 kW, 0.8 kW
      const parts = [];
      // PV only while it is actually producing
      if (pv != null && pv >= 0.05) parts.push(`<span class="pv"><ha-icon icon="mdi:solar-panel"></ha-icon>${fmt(pv)}</span>`);
      if (house != null) parts.push(`<span><ha-icon icon="mdi:home-outline"></ha-icon>${fmt(house)}</span>`);
      if (soc != null) {
        const lvl = clamp(Math.round(soc / 10) * 10, 0, 100);
        const icon = lvl >= 100 ? 'mdi:battery' : lvl < 10 ? 'mdi:battery-outline' : `mdi:battery-${lvl}`;
        parts.push(`<span class="bt"><ha-icon icon="${icon}"></ha-icon>${Math.round(soc)}%</span>`);
      }
      const html = parts.join('');
      if (html !== this._eKey) { this._eKey = html; q.eflow.innerHTML = html; }
    }

    _renderForecast() {
      if (!this._q || !this._hass || !this._f || !this._q.fc) return;
      const el = this._q.fc, now = this._now();
      const items = (this._fc || []).filter((f) => Date.parse(f.datetime) > now - 45 * 6e4).slice(0, +this._cfg.hours || 24);
      this._q.nh.textContent = items.length || this._cfg.hours;
      if (items.length < 2) { el.innerHTML = '<div class="empty">Forecast unavailable</div>'; this._q.rain.textContent = ''; return; }
      const { latitude: lat, longitude: lon } = this._hass.config;
      const n = items.length, W = 1000, PX = 28, TOP = 94, BOT = 176, PB = 214, step = (W - 2 * PX) / (n - 1);
      const ts = items.map((f) => +f.temperature);
      let lo = Math.min(...ts), hi = Math.max(...ts);
      if (hi - lo < 4) { const m = (hi + lo) / 2; lo = m - 2; hi = m + 2; }
      const X = (i) => PX + i * step, Y = (t) => TOP + (1 - (t - lo) / (hi - lo)) * (BOT - TOP);
      const P = ts.map((t, i) => [X(i), Y(t)]);
      let d = `M${f1(P[0][0])} ${f1(P[0][1])}`;
      for (let i = 0; i < n - 1; i++) {
        const p0 = P[Math.max(0, i - 1)], p1 = P[i], p2 = P[i + 1], p3 = P[Math.min(n - 1, i + 2)];
        d += `C${f1(p1[0] + (p2[0] - p0[0]) / 6)} ${f1(p1[1] + (p2[1] - p0[1]) / 6)} ${f1(p2[0] - (p3[0] - p1[0]) / 6)} ${f1(p2[1] - (p3[1] - p1[1]) / 6)} ${f1(p2[0])} ${f1(p2[1])}`;
      }
      const k = Math.ceil(n / 12), precip = items.map((f) => +f.precipitation || 0), pmax = Math.max(4, ...precip);
      let g = '', lastDay = this._dayKey(Date.parse(items[0].datetime));
      items.forEach((f, i) => {
        const t = Date.parse(f.datetime), x = X(i), dk = this._dayKey(t);
        if (dk !== lastDay) {
          lastDay = dk;
          const sx = f1(x - step / 2);
          g += `<line class="dsep" x1="${sx}" y1="58" x2="${sx}" y2="246"/><text class="dlab" x="${f1(+sx + 6)}" y="200">${this._f.wd.format(t).toUpperCase()}</text>`;
        }
        if (precip[i] > 0) { const h = Math.max(3, (precip[i] / pmax) * 30); g += `<rect class="pb" x="${f1(x - 8)}" y="${f1(PB - h)}" width="16" height="${f1(h)}" rx="3"/>`; }
        if (i % k === 0) {
          const night = sunAlt(t, lat, lon) < -0.833;
          g += `<circle class="dot" cx="${f1(x)}" cy="${f1(P[i][1])}" r="4.5"/><text class="tv" x="${f1(x)}" y="${f1(P[i][1] - 16)}">${Math.round(ts[i])}°</text>`
            + wIcon(dayCond(f.condition, night), night, false, ` x="${f1(x - 27)}" y="0" width="54" height="54"`)
            + `<text class="hr" x="${f1(x)}" y="246">${i === 0 ? 'Now' : this._f.hour.format(t)}</text>`;
        }
      });
      el.innerHTML = `<svg viewBox="0 0 1000 254"><defs>
<linearGradient id="ss-tg" gradientUnits="userSpaceOnUse" x1="0" y1="${TOP}" x2="0" y2="${BOT}"><stop offset="0" stop-color="#ffb36b"/><stop offset="1" stop-color="#7cc4ff"/></linearGradient>
<linearGradient id="ss-ta" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffb36b" stop-opacity=".3"/><stop offset="1" stop-color="#7cc4ff" stop-opacity="0"/></linearGradient></defs>
<path d="${d}L${f1(X(n - 1))} 210L${f1(X(0))} 210Z" fill="url(#ss-ta)"/><path class="tl" d="${d}"/>${g}</svg>`;
      const total = precip.reduce((s, v) => s + v, 0);
      this._q.rain.textContent = total > 0 ? `Rain ${f1(total)} ${(this._w && this._w.attributes.precipitation_unit) || 'mm'}` : 'No rain expected';
    }

    _day() {
      const d0 = this._dayStart(this._now()), { latitude: lat, longitude: lon } = this._hass.config;
      if (this._S && this._S.d0 === d0 && this._S.lat === lat && this._S.lon === lon) return this._S;
      const step = 5 * 6e4, N = 288, sun = [], moon = [];
      for (let i = 0; i <= N; i++) { const t = d0 + i * step; sun.push(sunAlt(t, lat, lon)); moon.push(moonAlt(t, lat, lon)); }
      const cross = (arr, h, up) => {
        for (let i = 0; i < N; i++) {
          const a = arr[i] - h, b = arr[i + 1] - h;
          if (up ? a < 0 && b >= 0 : a >= 0 && b < 0) return d0 + (i + a / (a - b)) * step;
        }
        return null;
      };
      let mi = 0;
      sun.forEach((v, i) => { if (v > sun[mi]) mi = i; });
      let off = 0;
      if (mi > 0 && mi < N) { const a = sun[mi - 1], b = sun[mi], c = sun[mi + 1], den = a - 2 * b + c; if (den) off = (0.5 * (a - c)) / den; }
      this._S = {
        d0, lat, lon, step, sun, moon,
        ev: {
          dawn: cross(sun, -6, true), rise: cross(sun, -0.833, true), noon: d0 + (mi + off) * step,
          set: cross(sun, -0.833, false), dusk: cross(sun, -6, false),
          mrise: cross(moon, 0.133, true), mset: cross(moon, 0.133, false),
        },
      };
      return this._S;
    }

    _renderSky() {
      if (!this._q || !this._hass || !this._f || !this._q.sky) return;
      const S = this._day(), now = this._now(), { latitude: lat, longitude: lon } = this._hass.config, south = lat < 0;
      const HZ = 150, K = 1.55, X = (t) => 20 + ((t - S.d0) / DAY) * 960, Y = (a) => clamp(HZ - a * K, 6, 226);
      const pts = (arr) => arr.map((a, i) => `${f1(X(S.d0 + i * S.step))},${f1(Y(a))}`).join(' ');
      const sp = pts(S.sun), mp = pts(S.moon), xn = f1(X(now));
      const sa = sunAlt(now, lat, lon), ma = moonAlt(now, lat, lon), mph = moonPhase(now);
      let tk = '';
      for (let hh = 0; hh <= 24; hh += 3) {
        const t = S.d0 + hh * 36e5, x = f1(X(t));
        tk += `<line class="tk" x1="${x}" y1="${HZ - 5}" x2="${x}" y2="${HZ + 5}"/>`;
        if (hh % 6 === 0) tk += `<text class="ticktxt" x="${x}" y="254">${this._f.hour.format(t)}</text>`;
      }
      this._q.sky.innerHTML = `<svg viewBox="0 0 1000 260" class="arc"><defs>
<clipPath id="ss-up"><rect width="1000" height="${HZ}"/></clipPath>
<clipPath id="ss-past"><rect width="${xn}" height="${HZ}"/></clipPath>
<linearGradient id="ss-df" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffd36b" stop-opacity=".75"/><stop offset="1" stop-color="#ff8a4a" stop-opacity=".08"/></linearGradient></defs>
<rect class="ground" x="0" y="${HZ}" width="1000" height="${232 - HZ}" rx="6"/>
<g clip-path="url(#ss-up)"><polygon points="20,${HZ} ${sp} 980,${HZ}" fill="url(#ss-df)" opacity=".25"/><polygon points="20,${HZ} ${sp} 980,${HZ}" fill="url(#ss-df)" opacity=".7" clip-path="url(#ss-past)"/></g>
<polyline class="sl0" points="${sp}"/><polyline class="ml0" points="${mp}"/>
<g clip-path="url(#ss-up)"><polyline class="sl" points="${sp}"/><polyline class="ml" points="${mp}"/></g>
<line class="hz" x1="0" y1="${HZ}" x2="1000" y2="${HZ}"/>${tk}
<line class="nl" x1="${xn}" y1="6" x2="${xn}" y2="232"/>
<g class="mm${ma < 0 ? ' below' : ''}" transform="translate(${xn} ${f1(Y(ma))})">${moonShape(mph.phase, 12, south)}</g>
<circle class="sm${sa < -0.833 ? ' below' : ''}" cx="${xn}" cy="${f1(Y(sa))}" r="13"/></svg>`;

      const E = S.ev, fmt = (t) => (t == null ? '—' : this._f.time.format(t));
      const list = [['rise', 'mdi:weather-sunset-up', 'Sunrise', ''], ['set', 'mdi:weather-sunset-down', 'Sunset', '']];
      let next = null;
      for (const [k] of list) if (E[k] != null && E[k] > now && (next == null || E[k] < E[next])) next = k;
      const ms = this._cfg.moon_phase && this._hass.states[this._cfg.moon_phase];
      const pname = (ms && PHASES[ms.state]) || PHASES[phaseKey(mph.phase)];
      const html = list.map(([k, ic, l, c]) => `<div class="ev ${c}${k === next ? ' next' : ''}"><ha-icon icon="${ic}"></ha-icon><span class="l">${l}</span><span class="v">${fmt(E[k])}</span></div>`).join('')
        + `<div class="ev moon"><svg viewBox="-12 -12 24 24">${moonShape(mph.phase, 11, south)}</svg><span class="l">${pname}</span><span class="v">${Math.round(mph.fraction * 100)}% lit</span></div>`;
      if (html !== this._evHtml) { this._evHtml = html; this._q.evs.innerHTML = html; }
      if (E.rise != null && E.set != null) {
        const m = Math.round((E.set - E.rise) / 6e4);
        this._q.dl.textContent = `Daylight ${Math.floor(m / 60)}h ${m % 60}m`;
      } else this._q.dl.textContent = '';
    }
  }

  customElements.define(TAG, ScreensaverCard);
  window.customCards = window.customCards || [];
  window.customCards.push({ type: TAG, name: 'Screensaver Card', description: 'Full-screen living-sky clock, weather, forecast and sun & moon chart for WallPanel.' });
})();
