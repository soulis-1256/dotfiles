// Shared by the Qt Quick Canvas and tools/weather-icons-preview.html.
// Callers supply the four decoded cloud layers and a clock in milliseconds.
const TAU = 6.283185307179586;

function classify(cCode, day) {
    const c = Number(cCode);
    if (c === 0 || c === 1)
        return day ? "clear-day" : "clear-night";
    if (c === 2)
        return day ? "partly-day" : "partly-night";
    if (c === 45 || c === 48)
        return "fog";
    if (c === 51 || c === 53 || c === 55 || c === 56 || c === 57)
        return "drizzle";
    if (c === 61 || c === 66 || c === 80)
        return "light-rain";
    if (c === 63 || c === 81)
        return "rain";
    if (c === 65 || c === 67 || c === 82)
        return "heavy-rain";
    if (c === 71 || c === 77 || c === 85)
        return "light-snow";
    if (c === 73)
        return "snow";
    if (c === 75 || c === 86)
        return "heavy-snow";
    if (c === 95)
        return "thunder";
    if (c === 96 || c === 99)
        return "thunder-hail";
    return "cloudy";
}

// Distances below are percentages of the square icon.
function layer(c, image, x, y, width, height) {
  c.drawImage(image, x - width / 2, y - height / 2, width, height);
}

function dot(c, x, y, radius, fill) {
  c.fillStyle = fill;
  c.beginPath();
  c.arc(x, y, radius, 0, TAU);
  c.fill();
}

function rgba(hex, alpha) {
  const n = parseInt(hex.slice(1), 16);
  return "rgba(" + (n >> 16) + "," + ((n >> 8) & 255) + "," + (n & 255) + "," + alpha + ")";
}

function glow(c, x, y, radius, color, alpha) {
  const g = c.createRadialGradient(x, y, 0, x, y, radius);
  g.addColorStop(0, rgba(color, alpha));
  g.addColorStop(1, rgba(color, 0));
  dot(c, x, y, radius, g);
}

// Two intersecting circles leave a transparent inner arc. Use the same
// silhouette at bar size and tuck the lower tip behind the cloud at night.
function studioMoon(c, w) {
  c.save();
  c.translate(w.partly ? 38 : 51, w.partly ? 38 + w.wave * .6 : 49);
  if (w.partly) c.scale(.8, .8);
  c.rotate(-.72);
  const radius = 40;
  const offset = 26;
  const tip = Math.PI / 3;
  const dx = radius * Math.cos(tip) - offset;
  const dy = radius * Math.sin(tip);
  const inner = Math.atan2(dy, dx);
  c.beginPath();
  c.arc(0, 0, radius, tip, TAU - tip);
  c.arc(offset, 0, Math.hypot(dx, dy), -inner, inner, true);
  c.closePath();
  c.rotate(.72);
  const silver = c.createRadialGradient(-26, -19, 0, -16, -12, 63);
  silver.addColorStop(0, w.light ? "#edf4ff" : "#fcfdff");
  silver.addColorStop(.52, w.light ? "#b3c6df" : "#dce8f9");
  silver.addColorStop(1, w.light ? "#59779d" : "#8faad0");
  c.fillStyle = silver;
  c.fill();
  if (w.light) {
    c.lineWidth = w.small ? 3 : 1.2;
    c.strokeStyle = "#637d9d";
    c.stroke();
  }
  if (!w.small) {
    // Shaded hollows with a narrow rim facing away from the light.
    c.clip();
    for (const [x, y, r] of [[-25, -10, 5.5], [-30, -1, 2], [-18, 19, 3.4],
                             [6, 29, 4.3], [13, 26, 1.6]]) {
      dot(c, x, y + r * .16, r, "rgba(255,255,255,0.451)");
      const shade = c.createLinearGradient(x, y - r, x + r * .42, y + r);
      shade.addColorStop(0, "rgba(96,125,163,0.514)");
      shade.addColorStop(1, "rgba(158,181,212,0.259)");
      dot(c, x, y, r, shade);
    }
  }
  c.restore();
}

function sky(c, w) {
  const {images, day, partly, wave} = w;
  if (day) {
    const radius = partly ? 32 : 39;
    const x = partly ? 38 : 50;
    const y = partly ? 38 + wave * .6 : 50;
    const g = c.createLinearGradient(x - radius * .4, y - radius, x + radius * .4, y + radius);
    g.addColorStop(0, "#ffe667");
    g.addColorStop(.52, "#ffb320");
    g.addColorStop(1, "#ff7900");
    dot(c, x, y, radius, g);
  } else {
    studioMoon(c, w);
  }
  if (partly) {
    if (day) layer(c, images.cloud, 59 + wave, 64, 83, 58);
    else layer(c, images.cloud, 63 + wave, 67, 79, 56);
  }
}

function overcast(c, w) {
  layer(c, w.images.rain, 61 + w.wave, 39, 82, 57);
  layer(c, w.images.cloud, 46 - w.wave, 56, 95, 63);
}

function fog(c, w) {
  const {images, time, wave} = w;
  layer(c, images.cloud, 50, 37, 82, 46);
  // A darker bank between the light ones separates the horizontal strata.
  layer(c, images.rain, 51 - wave * 3, 54, 94, 29);
  for (let i = 0; i < 3; i++) {
    const x = [46, 51, 45][i] + Math.sin(time * .9 + i * 2) * 4;
    layer(c, images.fog, x, 43 + 15 * i, [88, 97, 81][i], 25);
  }
}

function flake(c, x, y, r, angle, color) {
  c.save();
  c.translate(x, y);
  c.rotate(angle);
  c.lineWidth = r * .19;
  c.strokeStyle = color;
  c.beginPath();
  for (let j = 0; j < 6; j++) {
    c.moveTo(0, 0);
    c.lineTo(0, r);
    c.moveTo(-r * .26, r * .8);
    c.lineTo(0, r * .51);
    c.lineTo(r * .26, r * .8);
    c.rotate(TAU / 6);
  }
  c.stroke();
  c.restore();
}

// Stateless emission lets the bar, widget and paused preview sample the same
// weather at any frame rate. A particle keeps its properties for its entire life.
function randomUnit(seed) {
  let x = Math.imul(seed ^ (seed >>> 16), 0x7feb352d);
  x = Math.imul(x ^ (x >>> 15), 0x846ca68b);
  return ((x ^ (x >>> 16)) >>> 0) / 4294967296;
}

function clamp01(value) { return Math.max(0, Math.min(1, value)); }

// Integral of the wind velocity. Subtract the value at birth to get travel.
// A gust moves a whole group together, with lighter particles responding more.
function windTravel(time) {
  return -4 * time + 7 * Math.sin(time * 1.15) + 1.5 * Math.sin(time * 2.73);
}

// Linear drag under gravity. Drops enter already moving at 55% of terminal
// speed and accelerate the rest of the way as they clear the cloud base.
function fall(age, terminal, response) {
  return terminal * (age - .45 * response * (1 - Math.exp(-age / response)));
}

function precipitation(c, w, type) {
  const {time, small, level, light} = w;
  const ice = type === "hail";
  const snow = type === "snow";
  const mist = type === "rain" && level === 0;
  // Mean emissions per second. Dense rain comes from more drops, not just
  // longer marks. The bar uses fewer, thicker particles to avoid aliasing.
  const rate = ice ? (small ? 12 : 20) :
    snow ? (small ? [0, 2.1, 3.7, 6] : [0, 4, 8, 15])[level] :
    (small ? [6, 6.5, 12, 21] : [10, 11, 23, 45])[level];
  const speed = ice ? 177 : snow ? 28 : [59, 99, 123, 146][level];
  const response = ice ? .15 : snow ? .12 : mist ? .044 : .095;
  const color = light ? "#14639f" : "#66bcf9";
  const wind = windTravel(time);
  const crosswind = 15 * (ice ? .5 : 1);
  const last = Math.floor(time * rate);
  // Scan only births recent enough that the slowest possible particle is visible.
  const first = Math.floor((time - 85 / speed - .2) * rate);
  for (let id = first; id <= last; id++) {
    const seed = id * 17 + (ice ? 2374 : snow ? 677 : w.storm ? 3849 : 852);
    const age = time - (id + randomUnit(seed) * .75) / rate;
    if (age <= 0) continue;
    const depth = randomUnit(seed + 1);
    const terminal = speed * (.82 + .36 * depth);
    const y = 44 + fall(age, terminal, response);
    if (y > 110 || y < 46) continue;

    // Scatter successive births across the cloud with some jitter.
    const u = id * .618034 + randomUnit(seed + 2) * .23;
    const span = level === 1 ? 48 : 64;
    const origin = 50 + (u - Math.floor(u) - .5) * span + 2;
    const gust = wind - windTravel(time - age);
    const phase = randomUnit(seed + 3) * TAU;
    let x = origin + gust * (ice ? .35 : 1);
    if (snow) {
      // Flutter around the wind-driven trajectory with independent phases.
      x += 3.3 * (Math.sin(phase + age * 3.1) - Math.sin(phase));
    } else {
      x -= crosswind * age;
    }
    const edge = clamp01(Math.min(x, 100 - x) / 9);
    const opacity = edge * clamp01((y - 46) / 10) * (.68 + .32 * depth);
    if (opacity <= 0) continue;

    if (ice || snow) {
      c.globalAlpha = opacity * clamp01((101 - y) / 7);
      if (ice) {
        const r = (small ? 5.3 : 3.4) * (.83 + depth * .34);
        dot(c, x, y, r, light ? "#355882" : "#9cbddc");
        dot(c, x - r * .17, y - r * .22, r * .7, "#f7fbff");
      } else {
        const fill = light ? "#42698b" : "#f2faff";
        const r = (small ? 4 : 2.1) * (.7 + .6 * depth);
        if (!small && depth > .72) flake(c, x, y, r * 2.35, phase + age * .93, fill);
        else dot(c, x, y, r, fill);
      }
      continue;
    }

    // Motion blur follows the actual trajectory over the exposure interval.
    const exposure = Math.min(age, mist ? .045 : .076);
    const tailY = 44 + fall(age - exposure, terminal, response);
    const tailX = x - (wind - windTravel(time - exposure)) + crosswind * exposure;
    c.globalAlpha = opacity * clamp01((106 - y) / 10);
    const g = c.createLinearGradient(tailX, tailY, x, y);
    g.addColorStop(0, rgba(color, small ? .54 : .094));
    g.addColorStop(.8, color);
    g.addColorStop(1, light ? "#14518a" : "#deefff");
    c.strokeStyle = g;
    c.lineWidth = (small ? 6 : 3.8) * (mist ? .62 : 1) * (.7 + .5 * depth);
    c.beginPath();
    c.moveTo(tailX, tailY);
    c.lineTo(x, y);
    c.stroke();
  }
  c.globalAlpha = 1;
}

// A short cloud illumination precedes the strike. A return stroke follows
// the same channel, with a second, weaker afterglow.
function strikeAt(time, hail, variation = 0) {
  const index = Math.floor(time / 4);
  const seed = index * 31 + (hail ? 521 : 717) + variation * 101;
  const delay = index === 0 ? .55 : .32 + randomUnit(seed) * 1.35;
  const age = time - index * 4 - delay;
  if (age < -.11 || age > .72) return null;
  if (age < 0) return {seed, channel: 0, light: .42 * (1 + age / .11)};
  const second = .195 + .055 * randomUnit(seed + 13);
  const repeat = (index === 0 || randomUnit(seed + 1) > .53) && age >= second;
  const t = repeat ? age - second : age;
  const intensity = repeat ? .83 : 1;
  const channel = clamp01((.32 - t) / .22) ** 1.6 * intensity;
  const light = Math.exp(-t * 8) * intensity;
  return {seed, channel, light};
}

// Offset each edge perpendicular to its own direction. This keeps the core
// continuous through the nearly horizontal sections of a tapered strike.
function discharge(c, points, width, color) {
  c.fillStyle = color;
  for (let i = 1; i < points.length; i++) {
    const [x, y, weight] = points[i - 1];
    const [tx, ty, endWeight] = points[i];
    const scale = width / (2 * Math.hypot(tx - x, ty - y));
    const dx = (ty - y) * scale, dy = (x - tx) * scale;
    c.beginPath();
    c.moveTo(x + dx * weight, y + dy * weight);
    c.lineTo(tx + dx * endWeight, ty + dy * endWeight);
    c.lineTo(tx - dx * endWeight, ty - dy * endWeight);
    c.lineTo(x - dx * weight, y - dy * weight);
    c.closePath();
    c.fill();
    dot(c, x, y, width * weight / 2, color);
  }
}

function lightning(c, w) {
  const event = strikeAt(w.stormTime, w.hail, w.variation);
  if (!event) return;
  const {seed, channel, light} = event;
  const origin = 42 + randomUnit(seed + 2) * 16;
  const tint = "#ffbd43";
  c.save();
  c.translate(origin, 39);
  if (origin < 50) c.scale(-1, 1);

  // The light spreads laterally through the cloud and decays separately
  // from the narrow, hot core of the bolt.
  c.save();
  c.scale(1.45, .83);
  c.globalAlpha = light;
  glow(c, 0, -2, 31, "#ffecab", .96);
  glow(c, -2, 5, 15, "#ffffff", .94);
  c.restore();

  if (channel > 0) {
    const bend = 12 + randomUnit(seed + 3) * 6;
    const knee = 21 + randomUnit(seed + 4) * 5;
    const end = -12 - randomUnit(seed + 5) * 14;
    const elbow = 2 + randomUnit(seed + 6) * 4;
    const main = [[0, 0, .66], [-bend, knee, 1], [elbow, knee - 4, .94], [end, 57, 0]];
    if (!w.small) {
      main.splice(1, 0, [-6, 8, 1], [-4, 11, .95]);
      main.splice(-1, 0, [end * .5, 39, .53], [end * .5 + 2.5, 40, .48]);
    }
    const width = w.small ? 7.7 : 4.3;
    c.globalAlpha = channel;
    glow(c, -5, knee, 28, tint, .5);
    if (!w.small) {
      const fork = -bend - 6 - 6 * randomUnit(seed + 7);
      discharge(c, [[-bend, knee, 1], [fork, knee + 5, .76], [fork - 3, 37, .55],
                    [fork - 9, 40, .32], [fork - 11, 48, 0]], 2.1, tint);
      discharge(c, [[elbow, knee - 4, 1], [11, knee + 4, .66], [17, knee + 5, .38],
                    [23, knee + 16, 0]], 1.45, "#fff2cc");
    }
    if (w.light) discharge(c, main, width * 1.45, "rgba(116,72,22,0.627)");
    discharge(c, main, width, tint);
    discharge(c, main, width * .54, "#fffef3");
  }
  c.restore();
}

function weatherFrame(c, size, kind, ms, light, images, stormMs = ms, variation = 0) {
  const w = {
    images, light,
    small: size <= 30, time: ms / 1000, stormTime: stormMs / 1000, variation,
    day: kind.endsWith("day"), partly: kind.startsWith("partly"),
    storm: kind.startsWith("thunder"), hail: kind === "thunder-hail",
    wave: Math.sin(ms * TAU / 6700),
    level: kind === "drizzle" ? 0 : kind.startsWith("light") ? 1 : kind.startsWith("heavy") ? 3 : 2
  };
  c.clearRect(0, 0, size, size);
  c.save();
  c.scale(size / 100, size / 100);
  c.lineCap = c.lineJoin = "round";
  if (w.partly || kind.startsWith("clear")) sky(c, w);
  else if (kind === "cloudy") overcast(c, w);
  else if (kind === "fog") fog(c, w);
  else {
    const {storm} = w;
    const snowy = kind.endsWith("snow");
    let body = "rain";
    if (storm || (!snowy && w.level === 3)) body = "storm";
    else if ((snowy && w.level < 3) || w.level === 0) body = "cloud";
    // Emit behind the cloud so particles emerge through its actual silhouette.
    precipitation(c, w, snowy ? "snow" : "rain");
    if (w.hail) precipitation(c, w, "hail");
    if (storm) layer(c, w.images.storm, 46, 28, 91, 61);
    else if (w.level === 3) layer(c, w.images.rain, 53, 28, 94, 59);
    layer(c, w.images[body], 50 + w.wave * .6, 34, 104, 67);
    if (storm) lightning(c, w);
  }
  c.restore();
}
