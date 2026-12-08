import AVFoundation
import Foundation

/// Battlefield sound effects, synthesised in code at launch (no audio files, nothing to license).
/// A small pool of player nodes on one AVAudioEngine plays short PCM buffers with volume and
/// stereo pan. Safe to call from any thread; never touches game state.
final class SoundFX: @unchecked Sendable {
    static let shared = SoundFX()

    enum Effect: CaseIterable {
        case rifle, machineGun, mortarLaunch, whistle, explosion, distantBoom
        case impact, diceRattle, cardFlip, cardPlay, medal, bugle, click
        case victoryBritish, victoryGerman, victoryFrench
        case lament                 // slow music for the roll of honour; played with startMusic
    }

    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    private var buffers: [Effect: [AVAudioPCMBuffer]] = [:]
    private let lock = NSLock()
    private var running = false
    private var ambience: DispatchWorkItem?
    /// One player kept for music, so it can loop and be stopped on its own.
    private let music = AVAudioPlayerNode()
    /// True while music is playing; sound effects stay silent until it stops.
    private var musicOn = false

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "sound.enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "sound.enabled"); if !newValue { stopAll() } }
    }
    /// Master volume 0…1 (stored as a Double so SwiftUI's @AppStorage can share the key).
    var volume: Float {
        get { Float(UserDefaults.standard.object(forKey: "sound.volume") as? Double ?? 0.8) }
        set { UserDefaults.standard.set(Double(newValue), forKey: "sound.volume"); engine.mainMixerNode.outputVolume = newValue }
    }

    private init() {
        var synth = Synth(seed: 0x5EED_B00F)
        for e in Effect.allCases {
            buffers[e] = (0..<e.variants).compactMap { v in synth.make(e, variant: v, format: format) }
        }
        for _ in 0..<16 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        engine.attach(music)
        engine.connect(music, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = volume
        do {
            try engine.start()
            running = true
        } catch {
            running = false      // no output device: stay silent
        }
    }

    /// Play an effect. `pan` is −1 (left) … 1 (right); `delay` in seconds.
    func play(_ e: Effect, volume v: Float = 1, pan: Float = 0, delay: Double = 0) {
        guard enabled, running else { return }
        // Nothing sounds over the roll of honour's music (a victory fanfare may still be waiting on its delay).
        guard !musicOn else { return }
        if delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.play(e, volume: v, pan: pan) }
            return
        }
        guard let list = buffers[e], let buf = list.randomElement() else { return }
        lock.lock()
        let p = players[next]
        next = (next + 1) % players.count
        lock.unlock()
        if !engine.isRunning { try? engine.start() }
        engine.mainMixerNode.outputVolume = volume
        p.volume = max(0, min(1, v))
        p.pan = max(-1, min(1, pan))
        p.scheduleBuffer(buf, at: nil, options: .interrupts, completionHandler: nil)
        if !p.isPlaying { p.play() }
    }

    /// Distant guns rumbling now and then while a battle is open.
    func startAmbience() {
        stopAmbience()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.play(.distantBoom, volume: Float.random(in: 0.12...0.3), pan: Float.random(in: -0.8...0.8))
            if Double.random(in: 0...1) < 0.3 {
                self.play(.distantBoom, volume: Float.random(in: 0.08...0.2), pan: Float.random(in: -0.8...0.8),
                          delay: Double.random(in: 0.4...1.2))
            }
            self.startAmbience()
        }
        ambience = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 4...11), execute: item)
    }

    func stopAmbience() {
        ambience?.cancel()
        ambience = nil
    }

    /// Loop a piece of music quietly until `stopMusic()`.
    func startMusic(_ e: Effect, volume v: Float = 0.55) {
        guard enabled, running, let buf = buffers[e]?.first else { return }
        if !engine.isRunning { try? engine.start() }
        engine.mainMixerNode.outputVolume = volume
        // Cut off anything still sounding, the victory fanfare above all, so the music starts in silence.
        for p in players { p.stop() }
        musicOn = true
        music.stop()
        music.volume = max(0, min(1, v))
        music.scheduleBuffer(buf, at: nil, options: [.loops, .interrupts], completionHandler: nil)
        music.play()
    }

    func stopMusic() {
        musicOn = false
        music.stop()
    }

    func stopAll() {
        for p in players { p.stop() }
        musicOn = false
        music.stop()
    }
}

private extension SoundFX.Effect {
    var variants: Int {
        switch self {
        case .rifle, .impact, .explosion, .diceRattle, .cardFlip, .distantBoom: return 3
        case .machineGun, .whistle, .mortarLaunch: return 2
        default: return 1
        }
    }
}

/// Tiny procedural synthesiser: noise, one-pole filters, decaying sines.
private struct Synth {
    let sr = 44_100.0
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func noise() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Float(Int64(bitPattern: state) >> 11) / Float(1 << 52)
    }

    mutating func uniform(_ r: ClosedRange<Double>) -> Double {
        r.lowerBound + Double((noise() + 1) / 2) * (r.upperBound - r.lowerBound)
    }

    mutating func make(_ e: SoundFX.Effect, variant v: Int, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        var s: [Float]
        switch e {
        case .rifle: s = rifle(v)
        case .machineGun: s = machineGun(v)
        case .mortarLaunch: s = mortarLaunch(v)
        case .whistle: s = whistle(v)
        case .explosion: s = explosion(duration: 2.2, bright: 1.0 - Double(v) * 0.15)
        case .distantBoom: s = distant(v)
        case .impact: s = impact(v)
        case .diceRattle: s = dice(v)
        case .cardFlip: s = cardFlip()
        case .cardPlay: s = cardPlay()
        case .medal: s = bell()
        case .bugle: s = bugle()
        case .victoryBritish: s = victoryBritish()
        case .victoryGerman: s = victoryGerman()
        case .victoryFrench: s = victoryFrench()
        case .lament: s = lament()
        case .click: s = click()
        }
        normalise(&s, peak: e.peak)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count)),
              let ch = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = AVAudioFrameCount(s.count)
        s.withUnsafeBufferPointer { src in ch.update(from: src.baseAddress!, count: s.count) }
        return buf
    }

    private func frames(_ seconds: Double) -> Int { Int(seconds * sr) }

    private func normalise(_ s: inout [Float], peak: Float) {
        let m = s.reduce(0) { max($0, abs($1)) }
        guard m > 0 else { return }
        let k = peak / m
        for i in s.indices { s[i] *= k }
        // 4 ms fade-out to avoid clicks.
        let fade = min(s.count, 176)
        for j in 0..<fade { s[s.count - 1 - j] *= Float(j) / Float(fade) }
    }

    /// Add a lowpassed, delayed copy (a cheap echo off the trenches).
    private func echo(_ s: inout [Float], delay: Double, gain: Float) {
        let d = frames(delay)
        guard d < s.count else { return }
        var lp: Float = 0
        for i in stride(from: s.count - 1, through: d, by: -1) {
            lp += 0.15 * (s[i - d] - lp)
            s[i] += lp * gain
        }
    }

    mutating func rifle(_ v: Int) -> [Float] {
        let n = frames(0.55)
        var out = [Float](repeating: 0, count: n)
        var lp: Float = 0, lp2: Float = 0
        let bodyCut = Float(0.07 + Double(v) * 0.02)
        for i in 0..<n {
            let t = Float(Double(i) / sr)
            let x = noise()
            lp += bodyCut * (x - lp)
            lp2 += 0.02 * (x - lp2)
            let crack = x * exp(-t * 80)
            let body = lp * exp(-t * 16) * 3.2
            let tail = lp2 * exp(-t * 5) * 3
            out[i] = crack * 0.5 + body + tail
        }
        echo(&out, delay: 0.09 + Double(v) * 0.03, gain: 0.35)
        return out
    }

    mutating func machineGun(_ v: Int) -> [Float] {
        let rounds = 10 + v * 3
        let interval = 0.068
        let n = frames(Double(rounds) * interval + 0.5)
        var out = [Float](repeating: 0, count: n)
        for r in 0..<rounds {
            let start = frames(Double(r) * interval + uniform(0...0.006))
            var lp: Float = 0
            let amp = Float(0.75 + uniform(0...0.25))
            for j in 0..<frames(0.14) where start + j < n {
                let t = Float(Double(j) / sr)
                let x = noise()
                lp += 0.09 * (x - lp)
                out[start + j] += (x * exp(-t * 110) * 0.45 + lp * exp(-t * 28) * 2.6) * amp
            }
        }
        var tail: Float = 0
        for i in 0..<n {
            tail += 0.01 * (noise() - tail)
            let t = Double(i) / sr
            out[i] += tail * Float(min(1, t * 4) * exp(-max(0, t - Double(rounds) * interval) * 4)) * 2
        }
        echo(&out, delay: 0.11, gain: 0.25)
        return out
    }

    mutating func mortarLaunch(_ v: Int) -> [Float] {
        let n = frames(0.6)
        var out = [Float](repeating: 0, count: n)
        var phase = 0.0, lp: Float = 0
        for i in 0..<n {
            let t = Double(i) / sr
            let f = 150 * exp(-t * 7) + 42 + Double(v) * 8
            phase += 2 * .pi * f / sr
            lp += 0.05 * (noise() - lp)
            out[i] = Float(sin(phase) * exp(-t * 9)) * 0.9 + lp * Float(exp(-t * 14)) * 2.5
        }
        return out
    }

    mutating func whistle(_ v: Int) -> [Float] {
        let dur = 0.95 + Double(v) * 0.2
        let n = frames(dur)
        var out = [Float](repeating: 0, count: n)
        var phase = 0.0, lp: Float = 0
        for i in 0..<n {
            let t = Double(i) / sr, u = t / dur
            let f = (1650 - 950 * pow(u, 1.3)) * (1 + 0.004 * sin(2 * .pi * 7 * t))
            phase += 2 * .pi * f / sr
            lp += 0.2 * (noise() - lp)
            let amp = 0.12 + 0.88 * u * u
            out[i] = Float(sin(phase) * amp) + lp * Float(amp) * 0.15
        }
        return out
    }

    mutating func explosion(duration: Double, bright: Double) -> [Float] {
        let n = frames(duration)
        var out = [Float](repeating: 0, count: n)
        var lp: Float = 0, lp2: Float = 0, phase = 0.0, crackle: Float = 0
        for i in 0..<n {
            let t = Double(i) / sr
            let x = noise()
            let cut = Float((0.16 * exp(-t * 1.8) + 0.008) * bright)
            lp += cut * (x - lp)
            lp2 += 0.06 * (lp - lp2)
            let env = t < 0.004 ? t / 0.004 : exp(-(t - 0.004) * 2.1)
            phase += 2 * .pi * (58 * exp(-t * 0.9) + 22) / sr
            let sub = sin(phase) * exp(-t * 2.6)
            if noise() > 0.9965 { crackle = noise() * 0.8 }
            crackle *= 0.985
            out[i] = (lp2 * 5.5 + lp * 1.5) * Float(env) + Float(sub) * 0.7 + crackle * Float(exp(-t * 2.5))
        }
        return out
    }

    mutating func distant(_ v: Int) -> [Float] {
        let n = frames(3.0)
        var out = [Float](repeating: 0, count: n)
        var lp: Float = 0, lp2: Float = 0
        let onset = 0.02 + Double(v) * 0.03
        for i in 0..<n {
            let t = Double(i) / sr
            lp += 0.012 * (noise() - lp)
            lp2 += 0.03 * (lp - lp2)
            let env = t < onset ? t / onset : exp(-(t - onset) * (1.4 + Double(v) * 0.3))
            out[i] = lp2 * Float(env)
        }
        return out
    }

    mutating func impact(_ v: Int) -> [Float] {
        let n = frames(0.35)
        var out = [Float](repeating: 0, count: n)
        var lp: Float = 0, phase = 0.0
        for i in 0..<n {
            let t = Double(i) / sr
            lp += Float(0.04 + Double(v) * 0.015) * (noise() - lp)
            phase += 2 * .pi * (95 - 40 * t) / sr
            out[i] = lp * Float(exp(-t * 16)) * 3 + Float(sin(phase) * exp(-t * 22)) * 0.6
        }
        return out
    }

    mutating func dice(_ v: Int) -> [Float] {
        let n = frames(0.85)
        var out = [Float](repeating: 0, count: n)
        var t0 = 0.0, amp: Float = 1, gap = 0.035
        let clicks = 9 + v * 2
        for _ in 0..<clicks {
            let start = frames(t0)
            let f1 = uniform(1700...3300), f2 = uniform(520...760)
            for j in 0..<frames(0.05) where start + j < n {
                let t = Double(j) / sr
                let tone = sin(2 * .pi * f1 * t) * exp(-t * 380) + sin(2 * .pi * f2 * t) * exp(-t * 140) * 0.5
                out[start + j] += (Float(tone) + noise() * Float(exp(-t * 900)) * 0.6) * amp
            }
            t0 += gap * uniform(0.7...1.3)
            gap *= 1.12
            amp *= 0.86
        }
        return out
    }

    mutating func cardFlip() -> [Float] {
        let dur = 0.16
        let n = frames(dur)
        var out = [Float](repeating: 0, count: n)
        var lp: Float = 0, lp2: Float = 0
        for i in 0..<n {
            let t = Double(i) / sr
            lp += 0.35 * (noise() - lp)
            lp2 += 0.04 * (lp - lp2)
            let env = pow(sin(.pi * t / dur), 2)
            out[i] = (lp - lp2) * Float(env)
        }
        return out
    }

    mutating func cardPlay() -> [Float] {
        let n = frames(0.25)
        var out = [Float](repeating: 0, count: n)
        var lp: Float = 0
        for i in 0..<n {
            let t = Double(i) / sr
            lp += 0.22 * (noise() - lp)
            out[i] = lp * Float(exp(-t * 38)) * 2 + Float(sin(2 * .pi * 92 * t) * exp(-t * 26)) * 0.5
        }
        return out
    }

    func bell() -> [Float] {
        let n = frames(1.8)
        let partials: [(Double, Double, Double)] = [(1, 1, 2.0), (2.0, 0.5, 2.8), (2.76, 0.35, 3.6), (5.4, 0.15, 5.5)]
        let base = 784.0
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / sr
            var x = 0.0
            for (ratio, amp, decay) in partials { x += sin(2 * .pi * base * ratio * t) * amp * exp(-t * decay) }
            out[i] = Float(x * min(1, t / 0.003))
        }
        return out
    }

    /// A short original rising call for victory.
    func bugle() -> [Float] {
        let notes: [(Double, Double)] = [(392, 0.17), (523.25, 0.17), (659.25, 0.17), (783.99, 0.42), (659.25, 0.17), (783.99, 0.9)]
        var out: [Float] = []
        for (f, d) in notes {
            let n = frames(d)
            for i in 0..<n {
                let t = Double(i) / sr
                let vib = d > 0.4 ? 1 + 0.004 * sin(2 * .pi * 5.5 * max(0, t - 0.15)) : 1
                var x = 0.0
                for h in 1...6 { x += sin(2 * .pi * f * vib * Double(h) * t) / pow(Double(h), 0.85) }
                let env = min(1, t / 0.015) * min(1, (d - t) / 0.04)
                out.append(Float(x * env))
            }
        }
        return out
    }

    // MARK: Victory fanfares (original compositions, one per army)

    /// One brass note: three players slightly out of tune, a tone that opens up after the attack,
    /// gentle vibrato on held notes and a soft release. `bright` 0.5 = mellow horn, 0.8 = trumpet.
    private func brassNote(_ f: Double, _ d: Double, bright: Double) -> [Float] {
        let release = 0.16
        let n = frames(d + release)
        var out = [Float](repeating: 0, count: n)
        let depth = 0.003 * f / 5.2
        for (k, detune) in [0.997, 1.0, 1.004].enumerated() {
            let ff = f * detune
            for i in 0..<n {
                let t = Double(i) / sr
                let env = min(1, t / 0.03) * (t < d ? 1 : max(0, 1 - (t - d) / release))
                let open = bright * (0.4 + 0.6 * min(1, t / 0.08))
                let phase = 2 * .pi * ff * t + depth * sin(2 * .pi * 5.2 * t + Double(k)) * min(1, t / 0.35)
                var x = 0.0
                var gain = 1.0
                for h in 1...8 {
                    x += sin(Double(h) * phase) * gain / Double(h)
                    gain *= open
                }
                out[i] += Float(x * env / 3)
            }
        }
        return out
    }

    private func mix(_ src: [Float], into out: inout [Float], at time: Double, gain: Float) {
        let start = frames(time)
        if out.count < start + src.count { out.append(contentsOf: [Float](repeating: 0, count: start + src.count - out.count)) }
        for i in src.indices { out[start + i] += src[i] * gain }
    }

    private mutating func snareHit(_ loud: Double) -> [Float] {
        var hp: Float = 0
        return (0..<frames(0.16)).map { i in
            let t = Double(i) / sr
            let x = noise()
            hp += 0.25 * (x - hp)
            return Float(loud) * ((x - hp) * Float(exp(-t * 38)) + Float(sin(2 * .pi * 190 * t) * exp(-t * 60)) * 0.35)
        }
    }

    private mutating func kettledrum(_ f: Double, _ loud: Double) -> [Float] {
        (0..<frames(0.9)).map { i in
            let t = Double(i) / sr
            let pitch = f * (1 + 0.08 * exp(-t * 30))
            let body = sin(2 * .pi * pitch * t) + 0.4 * sin(2 * .pi * pitch * 1.5 * t) * exp(-t * 6)
            return Float(loud * (body * exp(-t * 4.2) + Double(noise()) * 0.25 * exp(-t * 55)))
        }
    }

    private func chime(_ f: Double) -> [Float] {
        (0..<frames(1.4)).map { i in
            let t = Double(i) / sr
            return Float((sin(2 * .pi * f * t) + 0.35 * sin(2 * .pi * f * 2.76 * t) * exp(-t * 6)) * exp(-t * 3.2) * min(1, t / 0.002))
        }
    }

    /// British victory: a bright trumpet fanfare in B flat over a side-drum roll, ending on a held chord.
    /// A soft sustained voice with a slow swell, for the lament.
    private func padNote(_ f: Double, _ d: Double, attack: Double, bright: Double) -> [Float] {
        let release = 0.9
        let n = frames(d + release)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / sr
            let env = min(1, t / attack) * (t < d ? 1 : max(0, 1 - (t - d) / release))
            let p = 2 * .pi * f * t + 0.22 * sin(2 * .pi * 4.6 * t) * min(1, t / 0.8)
            let x = sin(p) + bright * (0.5 * sin(2 * p) + 0.25 * sin(3 * p) + 0.12 * sin(4 * p))
            out[i] = Float(x * env / 2)
        }
        return out
    }

    /// Music for the roll of honour: an original slow lament in D minor, 32 seconds, made to loop.
    /// Low sustained chords, a single high voice over them, and a muffled drum on each bar.
    mutating func lament() -> [Float] {
        let bar = 4.0
        let loop = 8 * bar
        var out = [Float](repeating: 0, count: frames(loop))
        let D2 = 73.42, F2 = 87.31, G2 = 98.00, A2 = 110.00, Bb2 = 116.54
        let D3 = 146.83, E3 = 164.81, F3 = 174.61, G3 = 196.00, A3 = 220.00, Bb3 = 233.08, C4 = 261.63, Cs4 = 277.18
        let D4 = 293.66, G4 = 392.00, A4 = 440.00, Bb4 = 466.16, C5 = 523.25, D5 = 587.33, E5 = 659.25, F5 = 698.46
        // One chord to a bar: D minor, B flat, G minor, A, D minor, F, G minor then A, D minor.
        let chords: [(Double, Double, [Double], Double)] = [
            (0, bar, [D3, F3, A3], D2), (1, bar, [D3, F3, Bb3], Bb2), (2, bar, [D3, G3, Bb3], G2), (3, bar, [E3, A3, Cs4], A2),
            (4, bar, [F3, A3, D4], D2), (5, bar, [F3, A3, C4], F2), (6, bar / 2, [D3, G3, Bb3], G2), (6.5, bar / 2, [E3, A3, Cs4], A2),
            (7, bar, [D3, F3, A3], D2),
        ]
        for (at, length, notes, bass) in chords {
            for f in notes { mix(padNote(f, length - 0.2, attack: 0.7, bright: 0.35), into: &out, at: at * bar, gain: 0.34) }
            mix(padNote(bass, length - 0.2, attack: 0.5, bright: 0.6), into: &out, at: at * bar, gain: 0.5)
            mix(padNote(bass * 2, length - 0.2, attack: 0.5, bright: 0.3), into: &out, at: at * bar, gain: 0.22)
        }
        // The melody, in beats from the start of each bar.
        let tune: [(Double, Double, Double)] = [
            (0, A4, 2), (2, D5, 2),
            (4, D5, 1), (5, C5, 1), (6, Bb4, 2),
            (8, G4, 2), (10, Bb4, 2),
            (12, A4, 3),
            (16, F5, 2), (18, E5, 1), (19, D5, 1),
            (20, C5, 2), (22, A4, 2),
            (24, Bb4, 1), (25, G4, 1), (26, A4, 2),
            (28, D4, 3.4),
        ]
        for (beat, f, beats) in tune {
            mix(padNote(f, beats - 0.15, attack: 0.25, bright: 0.55), into: &out, at: beat, gain: 0.5)
        }
        // A muffled drum at the head of each bar, and a softer one half way.
        for k in 0..<8 {
            mix(kettledrum(D2, 0.5), into: &out, at: Double(k) * bar, gain: 0.55)
            mix(kettledrum(D2, 0.25), into: &out, at: Double(k) * bar + 2, gain: 0.4)
        }
        echo(&out, delay: 0.31, gain: 0.22)
        echo(&out, delay: 0.53, gain: 0.12)
        // Fold whatever rings past the end back onto the start, so the loop has no seam.
        let length = frames(loop)
        if out.count > length {
            for i in length..<out.count { out[i - length] += out[i] }
            out.removeSubrange(length...)
        }
        return out
    }

    mutating func victoryBritish() -> [Float] {
        var out: [Float] = []
        let F4 = 349.23, Bb4 = 466.16, D5 = 587.33, F5 = 698.46, Bb5 = 932.33
        let lead: [(Double, Double, Double)] = [
            (0.00, F4, 0.14), (0.16, Bb4, 0.14), (0.32, Bb4, 0.07), (0.40, Bb4, 0.07), (0.48, D5, 0.30),
            (0.80, Bb4, 0.14), (0.96, D5, 0.14), (1.12, F5, 0.44),
            (1.60, F5, 0.07), (1.68, F5, 0.07), (1.76, D5, 0.14), (1.92, F5, 0.14), (2.08, Bb5, 1.35)
        ]
        for (t, f, d) in lead { mix(brassNote(f, d, bright: 0.78), into: &out, at: t, gain: 0.9) }
        // Second trumpet in harmony on the longer notes, and the full chord at the end.
        for (t, f, d) in [(0.48, Bb4, 0.30), (1.12, D5, 0.44), (2.08, F5, 1.35), (2.08, D5, 1.35), (2.08, Bb4, 1.35)] {
            mix(brassNote(f, d, bright: 0.7), into: &out, at: t, gain: 0.55)
        }
        mix(brassNote(Bb4 / 2, 1.35, bright: 0.6), into: &out, at: 2.08, gain: 0.6)
        mix(brassNote(Bb4 / 4, 1.35, bright: 0.55), into: &out, at: 2.08, gain: 0.6)
        // Side drum: a roll into the first long note, taps on the beats, a roll into the last chord.
        for k in 0..<10 { mix(snareHit(0.15 + Double(k) * 0.04), into: &out, at: Double(k) * 0.048, gain: 1) }
        for t in [0.48, 0.80, 0.96, 1.12, 1.36] { mix(snareHit(0.6), into: &out, at: t, gain: 1) }
        for k in 0..<10 { mix(snareHit(0.2 + Double(k) * 0.05), into: &out, at: 1.60 + Double(k) * 0.048, gain: 1) }
        mix(snareHit(0.9), into: &out, at: 2.08, gain: 1)
        mix(kettledrum(58.27, 0.9), into: &out, at: 2.08, gain: 1)
        out.append(contentsOf: [Float](repeating: 0, count: frames(0.5)))
        echo(&out, delay: 0.13, gain: 0.28)
        echo(&out, delay: 0.29, gain: 0.16)
        return out
    }

    /// French victory: an original quick-march call for massed bugles (clairons) in C, in dotted
    /// rhythm over a rattling side drum, ending on a held high chord.
    mutating func victoryFrench() -> [Float] {
        var out: [Float] = []
        let G4 = 392.00, C5 = 523.25, E5 = 659.25, G5 = 783.99, C6 = 1046.50
        let lead: [(Double, Double, Double)] = [
            (0.00, G4, 0.10), (0.12, C5, 0.20), (0.36, C5, 0.08), (0.46, E5, 0.20), (0.70, C5, 0.08), (0.80, E5, 0.10), (0.92, G5, 0.34),
            (1.32, G5, 0.08), (1.42, E5, 0.08), (1.52, G5, 0.08), (1.62, E5, 0.10), (1.74, C5, 0.10), (1.86, E5, 0.10), (1.98, G5, 0.10),
            (2.12, C6, 1.25),
        ]
        for (t, f, d) in lead { mix(brassNote(f, d, bright: 0.86), into: &out, at: t, gain: 0.85) }
        for (t, f, d) in [(0.92, E5, 0.34), (2.12, G5, 1.25), (2.12, E5, 1.25), (2.12, C5, 1.25)] {
            mix(brassNote(f, d, bright: 0.74), into: &out, at: t, gain: 0.5)
        }
        mix(brassNote(C5 / 2, 1.25, bright: 0.6), into: &out, at: 2.12, gain: 0.55)
        // Side drum in the quick dotted step of the pas redoublé, with a roll into the final chord.
        for k in 0..<9 {
            mix(snareHit(0.55), into: &out, at: Double(k) * 0.23, gain: 1)
            mix(snareHit(0.3), into: &out, at: Double(k) * 0.23 + 0.17, gain: 1)
        }
        for k in 0..<8 { mix(snareHit(0.2 + Double(k) * 0.07), into: &out, at: 1.76 + Double(k) * 0.045, gain: 1) }
        mix(snareHit(0.9), into: &out, at: 2.12, gain: 1)
        out.append(contentsOf: [Float](repeating: 0, count: frames(0.5)))
        echo(&out, delay: 0.12, gain: 0.26)
        echo(&out, delay: 0.27, gain: 0.14)
        return out
    }

    /// German victory: a slow, stately horn chorale in E flat with kettledrums, crowned by bells.
    mutating func victoryGerman() -> [Float] {
        var out: [Float] = []
        let Eb3 = 155.56, G3 = 196.00, Ab3 = 207.65, Bb3 = 233.08, C4 = 261.63, D4 = 293.66, Eb4 = 311.13, F4 = 349.23
        let G4 = 392.00, Ab4 = 415.30, Bb4 = 466.16, C5 = 523.25, D5 = 587.33, Eb5 = 622.25
        let lead: [(Double, Double, Double)] = [
            (0.00, Eb4, 0.46), (0.50, G4, 0.22), (0.75, Bb4, 0.22), (1.00, Ab4, 0.46), (1.50, C5, 0.46),
            (2.00, Bb4, 0.34), (2.375, D5, 0.10), (2.50, Eb5, 1.7)
        ]
        for (t, f, d) in lead { mix(brassNote(f, d, bright: 0.62), into: &out, at: t, gain: 0.9) }
        let chords: [(Double, Double, [Double])] = [
            (0.00, 0.96, [Eb3, G3, Bb3]), (1.00, 0.96, [Ab3, C4, Eb4]), (2.00, 0.46, [Bb3, D4, F4]),
            (2.50, 1.7, [Eb3 / 2, Eb3, Bb3, Eb4, G4])
        ]
        for (t, d, notes) in chords {
            for f in notes { mix(brassNote(f, d, bright: 0.5), into: &out, at: t, gain: 0.42) }
        }
        // Kettledrums on the beats, a short roll into the final chord.
        mix(kettledrum(77.78, 0.8), into: &out, at: 0.00, gain: 1)
        mix(kettledrum(103.83, 0.7), into: &out, at: 1.00, gain: 1)
        mix(kettledrum(116.54, 0.8), into: &out, at: 2.00, gain: 1)
        for k in 0..<5 { mix(kettledrum(116.54, 0.3 + Double(k) * 0.08), into: &out, at: 2.20 + Double(k) * 0.06, gain: 1) }
        mix(kettledrum(77.78, 1.0), into: &out, at: 2.50, gain: 1)
        // Bell-lyre flourish over the last chord.
        for (k, f) in [1244.51, 1567.98, 1864.66, 2489.02].enumerated() { mix(chime(f), into: &out, at: 2.50 + Double(k) * 0.13, gain: 0.22) }
        out.append(contentsOf: [Float](repeating: 0, count: frames(0.6)))
        echo(&out, delay: 0.17, gain: 0.3)
        echo(&out, delay: 0.37, gain: 0.18)
        return out
    }

    func click() -> [Float] {
        (0..<frames(0.04)).map { i in
            let t = Double(i) / sr
            return Float(sin(2 * .pi * 1400 * t) * exp(-t * 160))
        }
    }
}

private extension SoundFX.Effect {
    /// Relative loudness after normalisation.
    var peak: Float {
        switch self {
        case .explosion: return 0.95
        case .rifle, .machineGun, .mortarLaunch: return 0.7
        case .whistle: return 0.35
        case .distantBoom: return 0.8
        case .impact: return 0.6
        case .diceRattle: return 0.45
        case .cardFlip, .click: return 0.3
        case .cardPlay: return 0.5
        case .medal: return 0.45
        case .bugle: return 0.4
        case .victoryBritish, .victoryGerman, .victoryFrench: return 0.6
        case .lament: return 0.5
        }
    }
}
