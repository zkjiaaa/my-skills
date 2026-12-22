#!/usr/bin/env python3
"""Synthesize warm Rhodes BGM + parameterized UI micro-SFX and mix with sidechain ducking under voiceover."""

import argparse
import json
import os
import subprocess
import wave
import numpy as np

SR = 48000


def write_wav_stereo(path: str, audio: np.ndarray):
    clipped = np.clip(audio, -0.98, 0.98)
    pcm = (clipped * 32767.0).astype(np.int16)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())


def rhodes_note(freq: float, dur: float, amp: float = 0.25) -> np.ndarray:
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR
    attack = np.minimum(1.0, t / 0.014)
    env = attack * np.exp(-t * 2.1)
    sig = (
        np.sin(2 * np.pi * freq * t)
        + 0.20 * np.sin(2 * np.pi * freq * 2.0 * t) * np.exp(-t * 3.8)
        + 0.06 * np.sin(2 * np.pi * freq * 3.0 * t) * np.exp(-t * 14.0)
        + 0.03 * np.sin(2 * np.pi * freq * 5.0 * t) * np.exp(-t * 35.0)
    )
    return (sig * env * amp).astype(np.float32)


def felt_pluck(freq: float, dur: float = 0.45, amp: float = 0.14) -> np.ndarray:
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR
    attack = np.minimum(1.0, t / 0.008)
    env = attack * np.exp(-t * 7.5)
    sig = np.sin(2 * np.pi * freq * t) + 0.12 * np.sin(2 * np.pi * freq * 2.0 * t) * np.exp(-t * 15.0)
    return (sig * env * amp).astype(np.float32)


def soft_bass(freq: float, dur: float, amp: float = 0.22) -> np.ndarray:
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR
    attack = np.minimum(1.0, t / 0.025)
    release = np.minimum(1.0, (dur - t) / 0.08)
    env = attack * np.maximum(0.0, release) * np.exp(-t * 0.9)
    sig = np.sin(2 * np.pi * freq * t) + 0.15 * np.sin(2 * np.pi * freq * 2.0 * t)
    return (sig * env * amp).astype(np.float32)


def add_stereo(buf: np.ndarray, mono: np.ndarray, start_s: float, pan: float = 0.0):
    idx = int(start_s * SR)
    if idx >= buf.shape[0] or idx < 0:
        return
    end = min(buf.shape[0], idx + len(mono))
    seg = mono[: end - idx]
    l_gain = np.sqrt(0.5 * (1.0 - pan))
    r_gain = np.sqrt(0.5 * (1.0 + pan))
    buf[idx:end, 0] += seg * l_gain
    buf[idx:end, 1] += seg * r_gain


def synthesize_bgm(total_dur: float, bpm: float = 104.0) -> np.ndarray:
    n = int((total_dur + 1.0) * SR)
    buf = np.zeros((n, 2), dtype=np.float32)
    beat = 60.0 / bpm
    bar = beat * 4.0

    # Fmaj7 -> Em7 -> Dm9 -> Cmaj9
    chords = [
        (87.31, [174.61, 220.00, 261.63, 329.63], [329.63, 440.00, 523.25, 659.25]),
        (82.41, [164.81, 196.00, 246.94, 293.66], [293.66, 392.00, 493.88, 587.33]),
        (73.42, [146.83, 220.00, 261.63, 329.63], [329.63, 440.00, 523.25, 587.33]),
        (65.41, [130.81, 196.00, 246.94, 293.66], [293.66, 392.00, 493.88, 659.25]),
    ]

    bar_idx = 0
    while bar_idx * bar < total_dur:
        t0 = bar_idx * bar
        bass_f, tones, arp = chords[bar_idx % len(chords)]

        add_stereo(buf, soft_bass(bass_f, beat * 2.4, amp=0.19), t0, pan=0.0)
        add_stereo(buf, soft_bass(bass_f, beat * 1.3, amp=0.12), t0 + beat * 2.5, pan=0.0)

        pans = [-0.35, -0.12, 0.14, 0.36]
        for j, f in enumerate(tones):
            add_stereo(buf, rhodes_note(f, bar * 0.96, amp=0.105), t0 + j * 0.018, pan=pans[j])

        for b_off, a_idx in [(0.5, 0), (1.0, 1), (1.5, 2), (2.5, 3), (3.0, 2), (3.5, 1)]:
            if t0 + b_off * beat < total_dur - 0.8:
                pan = -0.25 if a_idx % 2 == 0 else 0.25
                add_stereo(buf, felt_pluck(arp[a_idx], 0.42, amp=0.055), t0 + b_off * beat, pan=pan)

        for kb in (0.0, 2.0):
            kt = t0 + kb * beat
            if kt < total_dur - 1.2:
                kn = int(0.11 * SR)
                tt = np.arange(kn, dtype=np.float64) / SR
                f_sweep = 92.0 * np.exp(-tt * 28.0) + 42.0
                phase = 2 * np.pi * np.cumsum(f_sweep) / SR
                kick = (np.sin(phase) * np.exp(-tt * 24.0) * 0.14).astype(np.float32)
                add_stereo(buf, kick, kt, pan=0.0)

        bar_idx += 1

    fi = int(0.4 * SR)
    buf[:fi] *= np.linspace(0.0, 1.0, fi, dtype=np.float32)[:, None]
    end_idx = int(total_dur * SR)
    fo = int(1.6 * SR)
    if end_idx > fo:
        buf[end_idx - fo : end_idx] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)[:, None]
    return buf[:end_idx]


def sfx_pop(pitch_mult: float = 1.0, amp: float = 0.24) -> np.ndarray:
    n = int(0.075 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    f = (360.0 + 290.0 * (1.0 - np.exp(-t * 48.0))) * pitch_mult
    phase = 2 * np.pi * np.cumsum(f) / SR
    env = np.minimum(1.0, t / 0.005) * np.exp(-t * 42.0)
    return (np.sin(phase) * env * amp).astype(np.float32)


def sfx_click(amp: float = 0.28) -> np.ndarray:
    n = int(0.025 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    sig = np.sin(2 * np.pi * 1550 * t) * np.exp(-t * 240.0) + 0.6 * np.sin(2 * np.pi * 680 * t) * np.exp(-t * 160.0)
    return (sig * amp).astype(np.float32)


def sfx_key(seed: int = 0, amp: float = 0.11) -> np.ndarray:
    rng = np.random.default_rng(seed)
    f = float(rng.uniform(1150, 1650))
    n = int(0.016 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    return (np.sin(2 * np.pi * f * t) * np.exp(-t * 320.0) * amp).astype(np.float32)


def sfx_whoosh(dur: float = 0.28, amp: float = 0.16) -> np.ndarray:
    rng = np.random.default_rng(42)
    n = int(dur * SR)
    t = np.arange(n, dtype=np.float64) / SR
    noise = rng.normal(0, 1, n)
    env = np.sin(np.pi * t / dur) ** 1.8
    smooth = np.convolve(noise, np.ones(28) / 28.0, mode="same")
    tone = 0.35 * np.sin(2 * np.pi * (180 + 240 * np.sin(np.pi * t / dur)) * t)
    return ((smooth * 1.4 + tone) * env * amp).astype(np.float32)


def sfx_chime(amp: float = 0.24) -> np.ndarray:
    n = int(0.65 * SR)
    out = np.zeros(n, dtype=np.float32)
    n1 = rhodes_note(783.99, 0.45, amp=amp)
    n2 = rhodes_note(1046.50, 0.55, amp=amp)
    out[: len(n1)] += n1
    off = int(0.085 * SR)
    out[off : off + len(n2)] += n2[: n - off]
    return out


def sfx_toggle(amp: float = 0.24) -> np.ndarray:
    n = int(0.045 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    f = 480.0 + 440.0 * (t / 0.045)
    phase = 2 * np.pi * np.cumsum(f) / SR
    return (np.sin(phase) * np.exp(-t * 75.0) * amp).astype(np.float32)


def build_sfx_track(timeline: dict) -> np.ndarray:
    total = float(timeline["total_duration"])
    buf = np.zeros((int(total * SR), 2), dtype=np.float32)
    seed_counter = 10
    for act in timeline["acts"]:
        s0 = float(act["start"])
        dur = float(act["duration"])
        for ev in act.get("sfx", []):
            kind = ev["type"]
            t_ev = s0 + (float(ev["at_sec"]) if "at_sec" in ev else dur * float(ev.get("at_frac", 0.0)))
            pan = float(ev.get("pan", 0.0))
            if kind == "pop":
                add_stereo(buf, sfx_pop(float(ev.get("pitch", 1.0)), float(ev.get("amp", 0.22))), t_ev, pan)
            elif kind == "click":
                add_stereo(buf, sfx_click(float(ev.get("amp", 0.28))), t_ev, pan)
            elif kind == "whoosh":
                add_stereo(buf, sfx_whoosh(float(ev.get("dur", 0.28)), float(ev.get("amp", 0.16))), t_ev, pan)
            elif kind == "chime":
                add_stereo(buf, sfx_chime(float(ev.get("amp", 0.22))), t_ev, pan)
            elif kind == "toggle":
                add_stereo(buf, sfx_toggle(float(ev.get("amp", 0.24))), t_ev, pan)
            elif kind == "keys":
                cnt = int(ev.get("count", 10))
                iv = float(ev.get("interval", 0.07))
                amp = float(ev.get("amp", 0.11))
                base_seed = int(ev.get("seed", seed_counter))
                seed_counter += cnt
                for k in range(cnt):
                    add_stereo(buf, sfx_key(base_seed + k, amp), t_ev + k * iv, pan)
    return buf


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", required=True, help="Path to project.json")
    ap.add_argument("--workdir", required=True, help="Working directory containing timeline.json")
    args = ap.parse_args()

    with open(args.config, "r", encoding="utf-8") as f:
        cfg = json.load(f)
    with open(os.path.join(args.workdir, "timeline.json"), "r", encoding="utf-8") as f:
        timeline = json.load(f)

    total = float(timeline["total_duration"])
    bgm_cfg = cfg.get("bgm", {})
    bgm_enabled = bool(bgm_cfg.get("enabled", True))
    bgm_bpm = float(bgm_cfg.get("bpm", 104.0))
    bgm_db = float(bgm_cfg.get("volume_db", -16.0))

    # 1. Concat voice tracks aligned to act lead_in and duration
    voice_parts = []
    for a in timeline["acts"]:
        wav_p = os.path.join(args.workdir, f"voice_{a['id']}.wav")
        delay_ms = int(round(float(a["lead_in"]) * 1000))
        subprocess.run([
            "ffmpeg", "-y", "-nostats", "-loglevel", "error",
            "-i", a["mp3"],
            "-af", f"adelay={delay_ms}|{delay_ms},apad,atrim=0:{a['duration']:.3f},aresample={SR}",
            "-ac", "2", "-c:a", "pcm_s16le", wav_p
        ], check=True)
        voice_parts.append(wav_p)

    voice_all = os.path.join(args.workdir, "voice_all.wav")
    inputs = []
    for vp in voice_parts:
        inputs += ["-i", vp]
    concat_f = "".join(f"[{i}:a]" for i in range(len(voice_parts))) + f"concat=n={len(voice_parts)}:v=0:a=1[vout]"
    subprocess.run([
        "ffmpeg", "-y", "-nostats", "-loglevel", "error",
        *inputs, "-filter_complex", concat_f, "-map", "[vout]",
        "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le", voice_all
    ], check=True)

    # 2. Synthesize BGM & SFX
    bgm_raw = os.path.join(args.workdir, "bgm_raw.wav")
    sfx_wav = os.path.join(args.workdir, "sfx_all.wav")
    bgm_arr = synthesize_bgm(total, bpm=bgm_bpm) if bgm_enabled else np.zeros((int(total * SR), 2), dtype=np.float32)
    write_wav_stereo(bgm_raw, bgm_arr)
    write_wav_stereo(sfx_wav, build_sfx_track(timeline))

    # 3. Mix with sidechain ducking + loudness normalization
    master_wav = os.path.join(args.workdir, "master_audio.wav")
    fc = (
        "[0:a]loudnorm=I=-16:TP=-2.0:LRA=9,asplit=2[vo_mix][vo_sc];"
        f"[1:a]lowpass=f=3200,aecho=0.8:0.65:38|62:0.16|0.10,volume={bgm_db:.1f}dB[bgm_warm];"
        "[bgm_warm][vo_sc]sidechaincompress=threshold=0.015:ratio=4.5:attack=35:release=320:makeup=1[bgm_ducked];"
        "[2:a]volume=-6dB[sfx_clean];"
        "[vo_mix][bgm_ducked][sfx_clean]amix=inputs=3:duration=first:normalize=0,"
        "alimiter=limit=0.92:level=disabled[out]"
    )
    res = subprocess.run([
        "ffmpeg", "-y", "-nostats", "-loglevel", "error",
        "-i", voice_all, "-i", bgm_raw, "-i", sfx_wav,
        "-filter_complex", fc, "-map", "[out]",
        "-ar", str(SR), "-ac", "2", "-c:a", "pcm_s16le", master_wav
    ], capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"Audio mix failed:\n{res.stderr[-1000:]}")

    vd = subprocess.run(["ffmpeg", "-i", master_wav, "-af", "volumedetect", "-f", "null", "-"], capture_output=True, text=True).stderr
    for line in vd.splitlines():
        if "mean_volume" in line or "max_volume" in line:
            print(line.strip())
    print(f"MASTER_AUDIO_READY: {master_wav} ({total:.2f}s)")


if __name__ == "__main__":
    main()
