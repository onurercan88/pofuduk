"""Golden values for the on-device voice (`Speech/RealisticVoice` in Swift, `core/speech/voice` in Kotlin).

    PYTHONUTF8=1 python tools/voice/golden.py <folder of litert-community/EMA-Lightning-LiteRT> [approved.wav]

Needs numpy, torch (the noise must be torch's) and ai-edge-litert. Runs the model card's own host maths (`ema_host.py`, Apache-2.0,
from that folder), so the ports are held to the reference and not to each other. Writes:
  golden/voice-maths.json     chunks, timelines, buckets, noise, and whole sentences through four made-up graphs
  golden/voice-sentence.bin   one real sentence as the app plays it (Int16, little endian), for the tests on a device
  ema_step_table.bin          the step table as the apps read it (float32, little endian), next to this script
With the approved recording it also checks that our texts and the phone files still give the voice the owner chose.
"""
import json, pathlib, sys, wave
import numpy as np

here = pathlib.Path(__file__).resolve().parent
model = pathlib.Path(sys.argv[1]).resolve()
sys.path[:0] = [str(model), str(here)]
import ema_host as host
from spoken_words import Stage1, spoken

def windows(frames):                               # only the decoder's small size: the big one needs 380 MB more memory
    out = []; at = 0
    while at < frames:
        a = max(0, at - 8); b = min(frames, a + 48); e = b if b == frames else b - 8; out.append((a, b, at, e)); at = e
    return out


host.decode_windows = windows
CHILD, PACE, FADE = 1.18, .97, 283
speed_for = lambda rate: min(max(rate, .8), 1.25) * PACE / CHILD
stoi = {ch: i for i, ch in enumerate(host.CFG['vocab'])}
sp = lambda s: spoken(s, Stage1)
num = lambda a: [round(float(x), 5) for x in a]


class Formula:                                     # stands in for the four graphs, same shapes
    def text(self, ids, mask):
        i = ids.astype(np.int64); d = np.arange(host.D)
        return ((i[0, :, None] * 31 + d * 7) % 97 / 97 - .5).astype(np.float32)[None], (1 + .4 * (i % 5)).astype(np.float32)
    def align(self, h, cg, fg, allow):
        a = allow[0, 0]; n = np.maximum(1, a.sum(1)); L = h.shape[1]; T = fg.shape[1]
        return (.01 * fg[0][:, None] + .001 * cg[0][np.arange(T) % L][:, None] + a @ h[0] / n[:, None]).astype(np.float32)[None]
    def step(self, x, cond, bc, sg, fbias):
        c = np.arange(host.LATENT)
        return (.5 * x + cond[:, :, 3 * c] + .01 * bc.reshape(-1)[5 * c] + .01 * sg.reshape(-1)[c] + 1e-6 * fbias[0, 0, 0][:, None]).astype(np.float32)
    def decode(self, z, masks):
        P = z.shape[2]; n = np.arange(P * host.HOP); f = n // host.HOP
        return (.3 * np.tanh(z[0][n % 64, f]) * masks['m0'][0, 0][f] * masks['m6'][0, 0][n]).astype(np.float32)
    table = [((np.arange(1344) + 1344 * k) % 101 / 101, (np.arange(448) + 448 * k) % 89 / 89) for k in range(4)]
    table = [(b.astype(np.float32).reshape(1, 6, 224), s.astype(np.float32).reshape(1, 2, 224)) for b, s in table]


class Real:                                        # the shipped files
    def __init__(self):
        self.ema = host.EmaLiteRT.__new__(host.EmaLiteRT)
        self.ema.files = {f['kind']: f['file'] for f in host.CFG['files']}; self.ema.threads = 4; self.ema.graphs = {}
        t = np.load(model / 'ema_step_table.npz'); self.table = [(t['bc'][k:k + 1], t['sg'][k:k + 1]) for k in range(4)]
    def text(self, ids, mask):
        o = self.ema.graph('text', f'ema_text_L{ids.shape[1]}')(ids=ids, mask=mask); return o['output_0'], o['output_1']
    def align(self, h, cg, fg, allow):
        return self.ema.graph('align', f'ema_align_L{h.shape[1]}_T{fg.shape[1]}')(h=h, cg=cg, fg=fg, allow=allow)['output_0']
    def step(self, x, cond, bc, sg, fbias):
        return self.ema.graph('step', f'ema_step_T{x.shape[1]}')(x=x, cond=cond, bc=bc, sg=sg, fbias=fbias)['output_0']
    def decode(self, z, masks):
        return self.ema.graph('decoder', f'ema_decoder_P{z.shape[2]}')(z=z, **masks)['output_0'][0]


def piece(g, text, seed, speed):
    ids, cw, ws = host.piece_ids(text, stoi); L = len(ids); Lb = host.text_bucket(L)
    IDS = np.zeros((1, Lb), np.int32); IDS[0, :L] = ids; MASK = np.zeros((1, Lb), np.float32); MASK[0, :L] = 1
    h, dur = g.text(IDS, MASK); dur = dur[0, :L]
    fw, fp, cg, fg = host.timeline(dur, cw, ws, speed); T = len(fw); Lb, Tb = host.bucket_for(L, T)
    kw = host.sound_inputs(h[0, :L], cg, fg, cw, fw, Lb, Tb, host.noise_for(seed, T)); noise = kw['noise'][0]
    cond = g.align(kw['h'], kw['cg'], kw['fg'], kw['allow']); x = noise[0:1]
    for k, t in enumerate(host.TIMES):
        x1 = x + (1 - t) * g.step(x, cond, *g.table[k], kw['fbias'])
        if k < 3: x = (1 - host.TIMES[k + 1]) * noise[k + 1:k + 2] + host.TIMES[k + 1] * x1
    audio = []
    for a, b, s, e in host.decode_windows(T):
        P = host.p_bucket(b - a); z = np.zeros((1, host.LATENT, P), np.float32); z[0, :, :b - a] = x1[0, a:b].T
        audio.append(g.decode(z, host.decoder_masks(b - a, P))[(s - a) * host.HOP:(e - a) * host.HOP])
    starts = [int(np.argmax(fw == w)) for w in range(int(fw[-1]) + 1)]
    return np.concatenate(audio), starts, (dur, cg, fg, np.bincount(fw).tolist())


def sentence(g, text, rate):                       # -> raw audio, [(sample, subtitle start, length)], frames per piece
    t, words = sp(text); speed = speed_for(rate); audio, times, frames = [], [], []; at = used = 0
    for i, (p, pause) in enumerate(host.chunk(t, speed)):
        a, starts, _ = piece(g, p, i, speed); frames.append(len(a) // host.HOP)
        for w, f in enumerate(starts):
            r = words[used + w][1:]
            if not times or times[-1][1:] != r: times.append((at + f * host.HOP, *r))
        used += len(starts); audio += [a, np.zeros(int(pause * host.RATE), np.float32)]; at += len(a) + int(pause * host.RATE)
    assert used == len(words)
    return np.concatenate(audio), times, frames


def played(x):                                     # louder, soft limit, short fades
    x = x * 1.82; y = np.where(abs(x) > .8, np.sign(x) * (.8 + .2 * np.tanh((abs(x) - .8) / .2)), x)
    n = len(y); ramp = np.minimum(1, np.minimum(np.arange(n), np.arange(n)[::-1]) / FADE)
    return np.rint(y * ramp * 32767).astype(np.int16)


APPROVED = [("İyi akşamlar! Ben Pofuduk, havayı senin için kontrol ettim.", 100), ("Ankara'da şu an 6 derece, hava bulutlu.", 79),
    ("Saat 17.00 ile 18.00 arasında şemsiye lazım olacak gibi görünüyor.", 121),
    ("Kadıköy'de yarın kar bekleniyor, ihtimal yüzde 96.", 114),
    ("Sıradaki maç Fenerbahçe ile Villarreal arasında. Maç 20 Ocak Çarşamba günü, başlama saati 20.45.", 188),
    ("Ahh! Bu kez fırtına beni yakaladı. Bir daha deneyelim mi?", 102), ("İyi dinlenmeler, yarın yine buradayım.", 65)]

if __name__ == '__main__':
    long4 = ' '.join(s for s, _ in APPROVED[:4]); out = {}
    texts = [sp(s)[0] for s, _ in APPROVED] + [sp(long4)[0], sp(', '.join(['bugün hava çok güzel'] * 14))[0], sp(' '.join(['uzunca'] * 40))[0], 'a.', '']
    out['chunks'] = [dict(text=t, speed=v, pieces=[[p, int(q * host.RATE)] for p, q in host.chunk(t, v)]) for t in texts for v in (speed_for(.8), speed_for(1), speed_for(1.25), 1.0)]
    out['unsupported'] = ['a' * 200 + ' bir.']      # a word longer than a piece: the reference cuts inside it, the app does not try
    out['timelines'] = []
    real = Real(); example = [2.1, 1.4, 1.2, 1.9, 1.3, .6, 1.5, 1.8, 1.1, 1.6, .4, 1.7, 1.2, 1., 1.5, 2.2, 3.1, 1.9, 1.3, 1.2, 1.1, .9, .3, 1.6, 2.4, 4.2]
    for text, dur, v in [("bugün hava güzel, mont al.", example, 1.), ("bugün hava güzel, mont al.", example, speed_for(1))] + [(sp(s)[0], None, speed_for(1)) for s, _ in APPROVED[:3]]:
        ids, cw, ws = host.piece_ids(text, stoi)
        if dur is None: dur = piece(real, text, 0, v)[2][0]
        dur = np.array(num(dur), np.float32); fw, fp, cg, fg = host.timeline(dur, cw, ws, v)
        L, T = host.bucket_for(len(ids), len(fw)); allow = host.sound_inputs(np.zeros((len(ids), host.D)), cg, fg, cw, fw, L, T, np.zeros((4, len(fw), 64)))['allow'][0, 0]
        out['timelines'].append(dict(text=text, ids=ids.tolist(), durations=num(dur), speed=v, wordFrames=np.bincount(fw).tolist(), letterPositions=num(cg), framePositions=num(fg),
            letters=L, frames=T, allowRows=allow.sum(1).astype(int).tolist(), allowColumns=allow.sum(0).astype(int).tolist()))
    import torch
    draw = lambda seed, n: torch.randn(n, generator=torch.Generator('cpu').manual_seed(seed)).numpy()
    out['noise'] = [dict(seed=s, count=n, first=num(draw(s, n)[:64]), last=num(draw(s, n)[-16:])) for s, n in ((0, 256), (1, 4 * 64 * 88), (2, 4 * 64 * 100))]
    out['windows'] = [dict(frames=n, windows=[list(w) for w in host.decode_windows(n)]) for n in (1, 40, 48, 49, 72, 73, 100, 200, 512)]
    out['masks'] = [dict(frames=n, bucket=host.p_bucket(n), full=host.CFG['decoder_stage_lengths'][str(host.p_bucket(n))], real=host.stage_lengths(n)) for n in (1, 2, 17, 40, 48)]
    out['buckets'] = [[l, t, *host.bucket_for(l, t)] for l, t in ((1, 1), (32, 48), (33, 48), (32, 49), (64, 97), (128, 192), (129, 10), (250, 384), (20, 385), (250, 512))]
    out['sentences'] = []
    for s, rate in ((APPROVED[1][0], 1.), ("Merhaba!", 1.25), (long4, 1.), (long4, .8)):
        raw, times, frames = sentence(Formula(), s, rate); pcm = played(raw); at = list(range(0, len(pcm), 4999)) + [1, 100, 282, 283, len(pcm) - 2]
        out['sentences'].append(dict(text=s, rate=rate, frames=frames, samples=len(pcm), at=at, values=pcm[at].tolist(), words=times))
    (here / 'golden/voice-maths.json').write_text('{\n' + ',\n'.join(f'"{k}":[\n' + ',\n'.join(json.dumps(r, ensure_ascii=False, separators=(',', ':')) for r in v) + ']' for k, v in out.items()) + '}\n', 'utf-8', newline='\n')
    pcm = played(sentence(real, APPROVED[1][0], 1.)[0]); (here / 'golden/voice-sentence.bin').write_bytes(pcm.astype('<i2').tobytes())
    t = np.load(model / 'ema_step_table.npz'); table = np.concatenate([t[k].astype('<f4').ravel() for k in ('times', 'bc', 'sg')]).tobytes(); assert len(table) == 28688
    (here / 'ema_step_table.bin').write_bytes(table)
    if len(sys.argv) > 2:
        w = wave.open(sys.argv[2]); ref = np.frombuffer(w.readframes(w.getnframes()), '<i2') / 32767; at = 0
        for s, want in APPROVED:
            a, _, frames = sentence(real, s, 1.); b = ref[at:at + len(a)]; at += want * host.HOP + 33984
            print(sum(frames), want, 'SNR %.1f dB' % (10 * np.log10((b ** 2).sum() / max(((a - b) ** 2).sum(), 1e-12))) if sum(frames) == want else 'DIFFERENT LENGTH', sp(s)[0])
