"""The giggles after a tap in Pofuduk's own voice, one recording per line of `TapReaction.laughs`, in that order.

    PYTHONUTF8=1 python tools/voice/laughs.py <folder of litert-community/EMA-Lightning-LiteRT>

Run it again after a change to those lines (needs numpy, ai-edge-litert and ffmpeg), then copy the files to the Android app
(`app/src/main/assets/voice`) and renew their lines in `voice.sha256`. Take and speed are the ones the owner chose by ear (2026-12-24).
"""
import re, subprocess
import numpy as np
from golden import CHILD, Real, here, host, piece, played, sp, speed_for

TAKE, RATE = 2, 1.1
root = here.parent.parent
source = (root / 'PofudukCore/Sources/PofudukCore/Models/TapReaction.swift').read_text('utf-8')
laughs = re.findall(r'"(.+?)"', re.search(r'laughs = \[(.+?)\]', source, re.S)[1])
real = Real()
for i, laugh in enumerate(laughs):
    speed = speed_for(RATE); parts = []
    for k, (text, pause) in enumerate(host.chunk(sp(laugh)[0], speed)):
        parts += [piece(real, text, TAKE + k, speed)[0], np.zeros(int(pause * host.RATE), np.float32)]
    sound = played(np.concatenate(parts)) / 32767
    sound *= min(1.6, .85 / abs(sound).max())      # some come out much quieter than others
    file = root / f'Pofuduk/Resources/Voice/laugh-{i}.m4a'
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-f', 's16le', '-ar', str(int(host.RATE * CHILD)), '-ac', '1', '-i', '-', '-ar', '48000',
                    '-c:a', 'aac', '-b:a', '96k', '-map_metadata', '-1', '-fflags', '+bitexact', '-flags:a', '+bitexact', '-movflags', '+faststart', str(file)],
                   input=np.rint(sound * 32767).astype('<i2').tobytes(), check=True)
    print(file.name, laugh, f'{len(sound) / host.RATE / CHILD:.2f} s', file.stat().st_size, 'bytes')
