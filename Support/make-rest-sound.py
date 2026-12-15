"""Génère Resources/rest-end.wav : bip, bip, bip, puis biiip à 3 s (la fin du repos).

Le son démarre 3 s avant la fin : la notification et l'app le lancent à ce moment-là.
"""
import math
import struct
import wave

RATE = 44100
samples = [0.0] * int(RATE * 3.9)

def beep(start, length, freq, volume=0.6):
    fade = int(RATE * 0.008)
    count = int(RATE * length)
    for i in range(count):
        envelope = min(1, i / fade, (count - i) / fade)
        samples[int(RATE * start) + i] += volume * envelope * math.sin(2 * math.pi * freq * i / RATE)

for second in (0, 1, 2):
    beep(second, 0.13, 880)
beep(3, 0.75, 1320)

with wave.open('Resources/rest-end.wav', 'wb') as out:
    out.setnchannels(1)
    out.setsampwidth(2)
    out.setframerate(RATE)
    out.writeframes(b''.join(struct.pack('<h', int(max(-1, min(1, s)) * 32767)) for s in samples))
