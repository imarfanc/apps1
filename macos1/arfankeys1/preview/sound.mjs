// The key clicks from Sources/Sound.swift, played with the Web Audio API: the same formula (a tick of
// noise, a short ringing tone and a low thump), the same per-kind numbers and the same three pitches.

const SAMPLE_RATE = 44100;
const KINDS = { key: [1700, 210, 0.006, 0.5], modifier: [1250, 170, 0.008, 0.45], delete: [1450, 190, 0.007, 0.5], space: [950, 130, 0.012, 0.55] };

function samples(kind, pitch) {
  const [tone, thump, ring, gain] = KINDS[kind];
  const count = Math.floor(SAMPLE_RATE * 0.07);
  const out = new Float32Array(count);
  let seed = 0x2F6E2B1D;
  for (let index = 0; index < count; index++) {
    const time = index / SAMPLE_RATE;
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    const noise = (seed >>> 8) / (1 << 23) - 1;
    const tick = noise * Math.exp(-time / 0.0012) * 0.5;
    const body = Math.sin(2 * Math.PI * tone * pitch * time) * Math.exp(-time / ring) * 0.55;
    const low = Math.sin(2 * Math.PI * thump * pitch * time) * Math.exp(-time / 0.016) * 0.6;
    const tail = Math.min(1, (count - index) / (SAMPLE_RATE * 0.004));
    out[index] = (tick + body + low) * gain * tail;
  }
  return out;
}

export class KeySound {
  constructor() { this.enabled = true; this.volume = 0.7; this.plays = 0; }
  play(kind) {
    if (!this.enabled) return;
    try {
      if (!this.context) {
        this.context = new AudioContext();
        this.buffers = {};
        for (const name of Object.keys(KINDS)) {
          this.buffers[name] = [0.96, 1, 1.05].map((pitch) => {
            const data = samples(name, pitch), buffer = this.context.createBuffer(1, data.length, SAMPLE_RATE);
            buffer.copyToChannel(data, 0);
            return buffer;
          });
        }
        this.gain = this.context.createGain();
        this.gain.gain.value = this.volume;
        this.gain.connect(this.context.destination);
      }
      if (this.context.state === "suspended") this.context.resume();
      this.plays += 1;
      const variants = this.buffers[kind] ?? this.buffers.key;
      const source = this.context.createBufferSource();
      source.buffer = variants[this.plays % variants.length];
      source.connect(this.gain);
      source.start();
    } catch { /* No audio in this browser: the keys still work. */ }
  }
}
