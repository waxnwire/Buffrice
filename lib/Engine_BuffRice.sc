// Engine_BuffRice v0.9.1
// A norns recreation of Uli Reuter's "Buff rice" (SonicBirth plugin, ~2006),
// extended with probabilistic ratios, per-grain jitter/skip and two modulators per rice.
//
// Each "rice" is one copy of the original circuit:
//   two buffers (A and B) fed by the live input, each driven by its own saw wave.
//   saw -> scaled by overlap -> window envelope -> gain of that voice.
//   While the scaled saw is <= 0 the voice RECORDS the input (silent);
//   otherwise it PLAYS the buffer, looping between window start and window end
//   at speed (end < start = reversed). Voice A is offset from voice B by "phase".
//   Sum -> highpass -> out gain -> pan.
//
// v0.2 additions
//   * Every time a voice begins playing ("grain") it draws:
//       - a speed ratio from a weighted table (13 slots, negative = reverse)
//       - random offsets for window start / end (jit_start / jit_end)
//       - a skip decision (skip probability = silent grain)
//   * Final speed = win_speed * ratio * 2^(cents/1200); cents come from the modulators.
//   * Two modulators per rice (sine, tri, saw, square, s&h, smooth random, random walk),
//     each with bipolar amounts to 9 destinations.
//   * FIX vs v0.1: "phase" is now live (LFSaw's iphase is init-only, so it never updated).
//
// v0.3 additions
//   * Two drawable window envelopes per rice (A and B). "morph" crossfades A -> B
//     (0 = only A, 1 = only B) and is also a modulation destination, so a modulator
//     can sweep the grain shape between the two curves.
//
// v0.9.1: stale audio in the buffers, and a way to look at them
//   * Each record pass starts at frame 0 and writes only for as long as the record phase lasts (record share of
//     the cycle / toggle hz, at most len). The rest of the buffer is NOT touched, so whatever an earlier pass
//     (with different settings) left there stays for good. If the window reaches into it, it plays old audio
//     and the step where fresh audio meets old audio is a pop.
//   * freshMode 1 (default): the window is a fraction of the RECORDED part of each buffer (the frames the last
//     pass wrote, latched when the voice starts playing), so it can never reach stale audio. freshMode 0 is the
//     old behaviour (a fraction of the whole len). engine.fresh_mode(1|0)
//   * The recorded stretch now fades out over its last 8 ms, so fresh audio never ends in an abrupt step.
//   * engine.dump(rice, slices) prints each buffer's peak per slice to the SuperCollider log (rice 0 = all).
//
// v0.9 additions: sends to the norns "fx" mod (Send A and Send B)
//   * Each rice has two send levels (sendA, sendB). They tap the rice's FINAL stereo signal: after its
//     level, mute and pan, before the master level.
//   * A small separate synth (\buffriceDry) sends the raw norns INPUT ("dry") to A and / or B.
//   * The fx mod publishes its send buses as the environment variables ~sendA and ~sendB (nil when the mod
//     is not installed). resolveSends finds them. If one is missing, or if it overlaps the norns input or
//     output busses (older versions of the mod put send A on the input bus: writing there would feed our own
//     sends back into our recording), that send is pointed at a private dummy bus instead, so it is simply off.
//     What it decided is printed in the SuperCollider log ("buffrice: fx mod send A -> bus N").
//   * No fx mod installed = nothing changes; the sends just go nowhere.
//
// v0.7 additions
//   * freeze (per rice, 0/1): stops recording so the buffers keep looping whatever they last captured.
//     Used by the grid's PERFORM page and the "freeze" row on each rice's PARAMS page.
//
// v0.6.1 (noise / click reduction)
//   * Smoothing added wherever a control change would move the read position, the envelope or a
//     gate in one step: win start / win end / buf len (lagPos), overlap / phase / env morph /
//     loop fade (lagShape), the modulator outputs (lagMod) and the output gate (lagGate).
//     Anything that feeds a READ POSITION is smoothed at AUDIO rate (K2A.ar + Lag.ar). A plain
//     Lag.kr is a staircase that only changes every 64 samples; feeding that into a playhead makes
//     zipper noise (measured: far worse than no smoothing), so Lag.kr is kept for gains / pan / hpf.
//   * Values that are drawn once per grain (jitter, skip, speed ratio, direction) are now LATCHED
//     at the start of the grain, so turning their knobs mid-grain can no longer jump the playhead.
//   NOTE: Lag.kr times are 60 dB settling times: 0.1 s = about 100 ms to settle, most of the
//   movement in the first ~15 ms. All the times are in one place (the lag* variables in the SynthDef).
//
// v0.6 additions (loop fade)
//   * loopFade crossfades the END of every window repeat into the START of the next one, so the
//     loop point does not click. 0 = hard cut at every repeat (glitchy, Oval-style stutter);
//     1 = the whole repeat is a crossfade (smooth). A crossfade of length L = loopFade * window/2
//     shortens each repeat by L: the head of the window (its first L frames) is only heard
//     blended under the tail of the previous repeat. Equal-power (cos/sin) crossfade.
//
// v0.4 additions (MASTER page)
//   * inSel per rice: which norns input the rice listens to
//       0 = stereo (L -> left, R -> right)   1 = L only (to both)   2 = R only (to both)
//   * mute per rice (smoothed) and a global master level.
//
// Modulator destination scaling (amount of +-1 = full scale):
//   1 speed      +-200 cents          6 toggle hz  x2^(+-1)
//   2 win start  +-0.25 of buffer     7 pan        +-1
//   3 win end    +-0.25 of buffer     8 hpf        x2^(+-3)
//   4 overlap    +-0.5                9 out gain   level * (1 +- amount)
//   5 phase      +-pi
//  10 env morph  +-1 (added to the morph control, result clipped to 0..1)
//
// Assumptions (see README): saw polarity, playback restart, envelope interpolation.

Engine_BuffRice : CroneEngine {

	classvar numRice = 4;
	classvar maxLen = 4;       // seconds per buffer
	classvar envSize = 512;    // envelope table size
	classvar maxPts = 16;
	classvar numSlots = 13;    // ratio slots
	classvar numDest = 10;     // modulation destinations

	var <synths, <bufsA, <bufsB, <envBufs, <envPts;   // envBufs[rice] = [bufA, bufB], envPts likewise
	var <ratioArr, <weightArr, <amtArr;
	var <drySynth, <dummyBus, <sendIdx, <inIdx, rescanTask;   // fx mod sends
	var <lenVals;                                             // last len (seconds) sent for each rice, for dump

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	alloc {
		var server = context.server;
		var inL, inR;
		var paramMap;

		synths  = Array.newClear(numRice);
		lenVals = Array.fill(numRice, 1.0);
		bufsA   = Array.newClear(numRice);
		bufsB   = Array.newClear(numRice);
		envBufs = Array.fill(numRice, { Array.newClear(2) });
		// default A = the original Buff rice window; default B = a "bubbling" shape to morph toward
		envPts  = Array.fill(numRice, { [
			[[0, 0], [0.18, 1], [0.6, 0.98], [1, 0]],
			[[0, 0], [0.1, 0.9], [0.22, 0.15], [0.38, 0.85], [0.52, 0.1], [0.7, 0.75], [0.85, 0.2], [1, 0]]
		] });
		ratioArr  = Array.fill(numRice, { Array.fill(numSlots, 1.0) });
		weightArr = Array.fill(numRice, { Array.fill(numSlots, 0.0) });
		amtArr    = Array.fill(numRice, { Array.fill(2, { Array.fill(numDest, 0.0) }) });

		// norns input busses: handle both an Array of mono busses and a single stereo bus
		if(context.in_b.isKindOf(Array)) {
			inL = context.in_b[0].index;
			inR = context.in_b[1].index;
		} {
			inL = context.in_b.index;
			inR = inL + 1;
		};

		inIdx = [inL, inR];
		dummyBus = Bus.audio(server, 2);               // a private bus that nothing reads: where a missing / unsafe send goes
		sendIdx = [dummyBus.index, dummyBus.index];
		this.resolveSends;

		SynthDef(\buffrice, {
			arg inL = 0, inR = 1, out = 0,
			envBufA, envBufB, bufA, bufB, morph = 0,
			inGain = 1, outGain = 1,
			wstart = 0.08, wend = 0.67, wspeed = 1,
			tspeed = 0.57, overlap = 0.29, phase = 1.707,
			hpf = 22.9, pan = 0, len = 1, sawUni = 0,
			inSel = 0, mute = 0, master = 1, freeze = 0,
			sendA = 0, sendB = 0, sendABus = 0, sendBBus = 0,
			freshMode = 1,
			jitStart = 0, jitEnd = 0, skip = 0, loopFade = 0.5,
			ratios = #[0.25, 0.5, 1, 2, 4, -1, 1, 1, 1, 1, 1, 1, 1],
			weights = #[0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
			m1shape = 0, m1rate = 0.5, m1step = 0.3, m1pull = 0.2,
			m2shape = 0, m2rate = 0.5, m2step = 0.3, m2pull = 0.2,
			amt1 = #[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
			amt2 = #[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

			var in, inA, inB, isL, isR, lenFrames, modGen, m1, m2, md, cum;
			var cents, wsM, weM, ovM, phM, tsM, panM, hpfM, ogM, morphM;
			var ramp, voice, sigA, sigB, sig, smooth, lenFramesK, lfA;
			// smoothing times in seconds (Lag.kr = 60 dB settling time); raise = smoother, lower = snappier
			var lagPos = 0.1;      // window start / end / buffer length (they move the read position)
			var lagShape = 0.05;   // overlap, phase, env morph, loop fade
			var lagMod = 0.02;     // modulator outputs and mod amounts (softens steps of square / s&h / saw)
			var lagGate = 0.005;   // grain on/off gate and drawn-envelope edits

			// input routing: stereo / L only / R only (L- and R-only feed both channels).
			// isL = 1 only for L-only, isR = 1 only for R-only; both 0 = stereo. Lag avoids clicks.
			isL = Lag.kr((inSel >= 0.5) - (inSel >= 1.5), 0.02);
			isR = Lag.kr((inSel >= 1.5), 0.02);
			inA = (In.ar(inL) * (1 - isR)) + (In.ar(inR) * isR);
			inB = (In.ar(inL) * isL) + (In.ar(inR) * (1 - isL));
			in = [inA, inB] * Lag.kr(inGain, 0.05);
			// audio-rate smoothing for anything that moves a read position, the envelope or a phase
			smooth = { |k, t| Lag.ar(K2A.ar(k), t) };
			lenFramesK = Lag.kr(len, lagPos) * SampleRate.ir;     // control rate: only used for the record gate
			lenFrames = smooth.value(len, lagPos) * SampleRate.ir;   // audio rate: used for read positions

			// ---- modulators: output -1..1 ----
			modGen = { |shape, mrate, step, mpull|
				var trig, coef, walk, sigs;
				trig = Impulse.kr(mrate);
				// random walk: leaky integrator of random steps (pulled back to 0), reflected at +-1
				coef = (ControlDur.ir * mpull * 2).neg.exp;
				walk = Integrator.kr(TRand.kr(-1, 1, trig) * step * trig, coef).fold2(1);
				walk = Lag.kr(walk, 0.7 / mrate.max(0.05));
				sigs = [
					SinOsc.kr(mrate),
					LFTri.kr(mrate),
					LFSaw.kr(mrate),
					(LFPulse.kr(mrate) * 2) - 1,
					Latch.kr(WhiteNoise.kr, trig),
					LFNoise2.kr(mrate),
					walk
				];
				Select.kr(shape, sigs)
			};
			m1 = modGen.value(m1shape, m1rate, m1step, m1pull);
			m2 = modGen.value(m2shape, m2rate, m2step, m2pull);
			md = Lag.kr((m1 * amt1) + (m2 * amt2), lagMod);      // 10 destination values, smoothed

			cents = md[0] * 200;
			wsM   = smooth.value(wstart, lagPos) + smooth.value(md[1] * 0.25, lagMod);
			weM   = smooth.value(wend, lagPos) + smooth.value(md[2] * 0.25, lagMod);
			ovM   = (smooth.value(overlap, lagShape) + smooth.value(md[3] * 0.5, lagMod)).clip(-0.49, 0.49);
			phM   = smooth.value(phase, lagShape) + smooth.value(md[4] * pi, lagMod);
			tsM   = tspeed * ((md[5] * 0.6931471805599453).exp);
			panM  = (pan + md[6]).clip(-1, 1);
			hpfM  = hpf.max(1) * ((md[7] * 2.0794415416798357).exp);
			ogM   = outGain * (1 + md[8]).max(0);
			morphM = (smooth.value(morph, lagShape) + smooth.value(md[9], lagMod)).clip(0, 1);
			lfA = smooth.value(loopFade.clip(0, 1), lagShape);

			// ---- shared ramp (0..1) that drives both voices; voice A is offset by phase ----
			ramp = Phasor.ar(0, tsM * SampleDur.ir, 0, 1);

			cum = weights.integrate;             // running sum of the ratio weights

			voice = { |buf, u|
				var saw, x, rec, play, playK, recK, count, run, endTaper, recFrames, winF;
				var rnd, idx, ratio, jS, jE, skipG, envPos;
				var a, b, region, dirSign, spd, rev, fadeLen, cycle, rate, cz, g, wF, w2F, w, w2, ph, snd, envv;

				saw = Select.ar(sawUni, [(u * 2) - 1, u]);
				x = (saw * (1 - ovM)) + ovM;
				rec = (x <= 0);                  // 1 while recording
				play = 1 - rec;
				playK = A2K.kr(play);
				recK = A2K.kr(rec);

				// ---- per-grain random choices, drawn when this voice starts playing ----
				rnd = TRand.kr(0, 1, playK) * cum.last;
				idx = Latch.kr((cum <= rnd).sum, playK).clip(0, numSlots - 1);
				// everything below is LATCHED when the grain starts, so a knob turned mid-grain
				// takes effect on the next grain instead of jumping the playhead
				ratio = Latch.kr(Select.kr(idx, ratios), playK);
				jS = Latch.kr(TRand.kr(-1, 1, playK) * jitStart, playK);
				jE = Latch.kr(TRand.kr(-1, 1, playK) * jitEnd, playK);
				skipG = Latch.kr((TRand.kr(0, 1, playK) >= skip), playK);

				// ---- record: refill the buffer from frame 0 each time recording starts ----
				count = Sweep.kr(recK, SampleRate.ir);                     // frames since this record pass began
				run = recK * (count < lenFramesK) * (1 - freeze);          // freeze = 1 stops recording
				// x rises to 0 at the end of the record phase: fade the recorded audio out over its last 8 ms, so the
				// fresh part never ends in an abrupt step against whatever lies beyond it in the buffer
				endTaper = ((0 - x) / (0.008 * 2 * (1 - ovM) * tsM).max(0.0001)).clip(0, 1);
				RecordBuf.ar(in * endTaper, buf, 0, 1, 0, run, 0, recK, 0);
				// frames the last pass actually wrote, latched when this voice starts playing
				recFrames = Latch.kr(count.min(lenFramesK), playK).max(64);
				// freshMode 1: the window is a fraction of the RECORDED part (never stale audio); 0: of the whole len (old)
				winF = (K2A.ar(recFrames) * freshMode) + (lenFrames * (1 - freshMode));

				// ---- window geometry (frames) ----
				a = (wsM + jS).clip(0, 1) * winF;
				b = (weM + jE).clip(0, 1) * winF;
				region = (b - a).abs.max(64);    // window length R in frames
				dirSign = ((b >= a) * 2) - 1;    // end < start => reversed
				spd = wspeed * ratio * ((cents * 0.0005776226504666211).exp);
				rev = Latch.kr((spd < 0), playK); // negative speed plays the window backwards (latched per grain)
				fadeLen = lfA * region * 0.5;    // crossfade length L, at most R/2
				cycle = region - fadeLen;        // frames per loop repeat (R - L)
				rate = spd.abs / cycle;          // loop-cycle fractions per sample

				// ---- envelope: crossfade between curve A and curve B, indexed by x in 0..1 ----
				envPos = x.clip(0, 1) * (BufFrames.ir(envBufA) - 1);
				envv = (BufRd.ar(1, envBufA, envPos, 0, 2) * (1 - morphM))
				     + (BufRd.ar(1, envBufB, envPos, 0, 2) * morphM);
				envv = Lag.ar(envv * play * skipG, lagGate);   // tiny lag: de-clicks hard gate edges and envelope edits

				// ---- play: restart when playing begins, then loop the window with a crossfaded loop point ----
				// ph = position inside one repeat (0..1). wF = forward window coordinate (L..R):
				// the repeat starts L frames into the window and runs to its end.
				// In the last L frames (g goes 0..1) the tail is crossfaded with the window's head
				// (w2F = wF - (R - L), i.e. frames 0..L), so the next repeat, which starts at L,
				// continues exactly where the head left off. Reverse mirrors the coordinates.
				ph = Phasor.ar(play, rate, 0, 1, 0);
				wF = fadeLen + (ph * cycle);
				w2F = wF - cycle;
				w = wF + (rev * (region - (2 * wF)));
				w2 = w2F + (rev * (region - (2 * w2F)));
				cz = (region - (2 * fadeLen)) / cycle;                    // where the crossfade zone starts
				g = ((ph - cz) / (1 - cz).max(0.000001)).clip(0, 1);      // 0 outside the zone, 0..1 inside
				snd = (BufRd.ar(2, buf, a + (dirSign * w), 0, 2) * (g * (pi * 0.5)).cos)
				    + (BufRd.ar(2, buf, a + (dirSign * w2), 0, 2) * (g * (pi * 0.5)).sin);

				snd * envv
			};

			sigA = voice.value(bufA, (ramp + (phM / (2 * pi))).wrap(0, 1));
			sigB = voice.value(bufB, ramp);

			sig = HPF.ar(sigA + sigB, Lag.kr(hpfM, 0.05).clip(1, 18000));
			sig = sig * Lag.kr(ogM, 0.05) * Lag.kr(1 - mute, 0.03);                  // level and mute
			sig = Balance2.ar(sig[0], sig[1], Lag.kr(panM, 0.05));                    // pan

			// fx mod sends: tapped after level, mute and pan, BEFORE the master level (Out adds into the bus)
			Out.ar(sendABus, sig * Lag.kr(sendA, 0.05));
			Out.ar(sendBBus, sig * Lag.kr(sendB, 0.05));

			Out.ar(out, sig * Lag.kr(master, 0.05));
		}).add;

		// the raw norns input ("dry") to the fx sends
		SynthDef(\buffriceDry, {
			arg inL = 0, inR = 1, sendA = 0, sendB = 0, sendABus = 0, sendBBus = 0;
			var dry = [In.ar(inL), In.ar(inR)];
			Out.ar(sendABus, dry * Lag.kr(sendA, 0.05));
			Out.ar(sendBBus, dry * Lag.kr(sendB, 0.05));
		}).add;

		numRice.do { |i|
			bufsA[i]   = Buffer.alloc(server, server.sampleRate * maxLen, 2);
			bufsB[i]   = Buffer.alloc(server, server.sampleRate * maxLen, 2);
			envBufs[i][0] = Buffer.alloc(server, envSize, 1);
			envBufs[i][1] = Buffer.alloc(server, envSize, 1);
		};
		server.sync;

		numRice.do { |i|
			this.setEnv(i, 0, envPts[i][0].flatten);
			this.setEnv(i, 1, envPts[i][1].flatten);
			synths[i] = Synth.new(\buffrice, [
				\inL, inL, \inR, inR, \out, context.out_b.index,
				\envBufA, envBufs[i][0].bufnum,
				\envBufB, envBufs[i][1].bufnum,
				\bufA, bufsA[i].bufnum,
				\bufB, bufsB[i].bufnum,
				\sendABus, sendIdx[0], \sendBBus, sendIdx[1]
			], context.xg);
		};
		drySynth = Synth.new(\buffriceDry, [
			\inL, inL, \inR, inR, \sendABus, sendIdx[0], \sendBBus, sendIdx[1]
		], context.xg);

		// the mod may publish its buses a moment after the engine loads: look again after 1 s and 4 s
		rescanTask = Routine({
			1.wait; this.resolveSends;
			3.wait; this.resolveSends;
		}).play(SystemClock);

		// ---- commands: engine.<name>(rice, value), rice is 1-based ----
		paramMap = [
			["in_gain",      \inGain],
			["out_gain",     \outGain],
			["win_start",    \wstart],
			["win_end",      \wend],
			["win_speed",    \wspeed],
			["toggle_speed", \tspeed],
			["overlap",      \overlap],
			["phase",        \phase],
			["hpf",          \hpf],
			["pan",          \pan],
			["len",          \len],
			["saw_uni",      \sawUni],
			["jit_start",    \jitStart],
			["jit_end",      \jitEnd],
			["skip",         \skip],
			["loop_fade",    \loopFade],
			["morph",        \morph],
			["in_sel",       \inSel],
			["mute",         \mute],
			["freeze",       \freeze],
			["send_a",       \sendA],
			["send_b",       \sendB],
			["m1_shape",     \m1shape],
			["m1_rate",      \m1rate],
			["m1_step",      \m1step],
			["m1_pull",      \m1pull],
			["m2_shape",     \m2shape],
			["m2_rate",      \m2rate],
			["m2_step",      \m2step],
			["m2_pull",      \m2pull]
		];
		paramMap.do { |pm|
			this.addCommand(pm[0], "if", { |msg|
				var i = (msg[1].asInteger - 1).clip(0, numRice - 1);
				synths[i].set(pm[1], msg[2]);
				if(pm[0] == "len") { lenVals[i] = msg[2] };
			});
		};

		// fx mod sends of the raw input: engine.dry_send_a(level)  engine.dry_send_b(level)
		this.addCommand("dry_send_a", "f", { |msg| drySynth.set(\sendA, msg[1]) });
		this.addCommand("dry_send_b", "f", { |msg| drySynth.set(\sendB, msg[1]) });
		// engine.fx_rescan(0): look for the fx mod's send buses again (the argument is ignored)
		this.addCommand("fx_rescan", "i", { |msg| this.resolveSends });

		// engine.fresh_mode(1|0): 1 = windows are fractions of the RECORDED part of each buffer (no stale audio), 0 = old behaviour
		this.addCommand("fresh_mode", "i", { |msg| synths.do({ |s| s.set(\freshMode, msg[1]) }) });
		// engine.dump(rice, slices): print each buffer's peak per slice to the SuperCollider log (rice 0 = all four)
		this.addCommand("dump", "ii", { |msg| this.dumpBuffers(msg[1].asInteger, msg[2].asInteger) });

		// engine.master(level): one level for all rices (set on every synth)
		this.addCommand("master", "f", { |msg|
			synths.do({ |s| s.set(\master, msg[1]) });
		});

		// engine.env(rice, curve 1|2, "x1,y1,x2,y2,...")  curve 1 = A, 2 = B; points in 0..1, 2..16 points
		this.addCommand("env", "iis", { |msg|
			var i = (msg[1].asInteger - 1).clip(0, numRice - 1);
			var w = (msg[2].asInteger - 1).clip(0, 1);
			var flat = msg[3].asString.split($,).collect({ |s| s.asFloat });
			this.setEnv(i, w, flat);
		});

		// engine.ratios(rice, "r1,...,r13")  engine.weights(rice, "w1,...,w13")
		this.addCommand("ratios", "is", { |msg|
			var i = (msg[1].asInteger - 1).clip(0, numRice - 1);
			var arr = msg[2].asString.split($,).collect({ |s| s.asFloat });
			this.setRatios(i, arr);
		});
		this.addCommand("weights", "is", { |msg|
			var i = (msg[1].asInteger - 1).clip(0, numRice - 1);
			var arr = msg[2].asString.split($,).collect({ |s| s.asFloat });
			this.setWeights(i, arr);
		});

		// engine.mod_amt(rice, mod 1|2, dest 1..10, amount -1..1)
		this.addCommand("mod_amt", "iiif", { |msg|
			var i = (msg[1].asInteger - 1).clip(0, numRice - 1);
			var m = (msg[2].asInteger - 1).clip(0, 1);
			var d = (msg[3].asInteger - 1).clip(0, numDest - 1);
			amtArr[i][m][d] = msg[4];
			synths[i].set(if(m == 0, \amt1, \amt2), amtArr[i][m]);
		});
	}

	// Print what is in a rice's two buffers to the SuperCollider log (maiden's sclang tab): for each buffer, `slices`
	// numbers = the peak (largest |sample|, both channels) of each equal slice of the first len seconds. A tail of
	// non-zero slices after silence is stale audio. (Reading the buffer back takes a moment: results appear after it.)
	dumpBuffers { |idx, slices|
		var rices = if(idx <= 0) { (0..(numRice - 1)) } { [(idx - 1).clip(0, numRice - 1)] };
		slices = slices.clip(8, 512);
		rices.do { |i|
			[bufsA[i], bufsB[i]].do { |buf, vi|
				var frames = (lenVals[i] * context.server.sampleRate).asInteger.clip(64, buf.numFrames);
				buf.getToFloatArray(0, frames * 2, 0.01, 8, { |arr|
					var per = (frames / slices).asInteger.max(1);
					var peaks = Array.fill(slices, { |s|
						var m = 0.0;
						var from = s * per * 2;
						var to = (((s + 1) * per * 2) - 1).min(arr.size - 1);
						if(from <= to) { (from..to).do({ |j| m = m.max(arr[j].abs) }) };
						m.round(0.001)
					});
					("buffrice r" ++ (i + 1) ++ " buffer " ++ ["A", "B"][vi] ++ ": " ++ frames ++ " frames (" ++ lenVals[i].round(0.01) ++ " s), peak of each of " ++ slices ++ " equal slices:").postln;
					peaks.postln;
				});
			};
		};
	}

	// the index of a bus given as a Bus or a plain number (nil for anything else)
	busIndexOf { |x|
		if(x.isKindOf(Bus)) { ^x.index };
		if(x.isKindOf(Number)) { ^x.asInteger };
		^nil
	}

	// Find the fx mod's send buses and point every synth at them (see the v0.9 note at the top).
	resolveSends {
		var raw = [
			currentEnvironment.at(\sendA) ? topEnvironment.at(\sendA),
			currentEnvironment.at(\sendB) ? topEnvironment.at(\sendB)
		];
		var used = inIdx ++ [context.out_b.index, context.out_b.index + 1];
		2.do { |k|
			var idx = this.busIndexOf(raw[k]);
			var label = ["A", "B"][k];
			var mono = raw[k].isKindOf(Bus) and: { raw[k].numChannels < 2 };   // we write stereo: a mono bus would spill into the next one
			if(idx.isNil) {
				sendIdx[k] = dummyBus.index;
				("buffrice: fx mod send " ++ label ++ " not found, so sends to " ++ label ++ " go nowhere").postln;
			} {
				if(mono) {
					sendIdx[k] = dummyBus.index;
					("buffrice: fx mod send " ++ label ++ " (bus " ++ idx ++ ") is not a stereo bus; not writing to it").postln;
				} {
				if(used.includes(idx) or: { used.includes(idx + 1) }) {
					sendIdx[k] = dummyBus.index;
					("buffrice: fx mod send " ++ label ++ " (bus " ++ idx ++ ") overlaps the norns input or output; not writing to it").postln;
				} {
					sendIdx[k] = idx;
					("buffrice: fx mod send " ++ label ++ " -> bus " ++ idx).postln;
				};
				};
			};
		};
		synths.do({ |s| if(s.notNil) { s.set(\sendABus, sendIdx[0], \sendBBus, sendIdx[1]) } });
		if(drySynth.notNil) { drySynth.set(\sendABus, sendIdx[0], \sendBBus, sendIdx[1]) };
	}

	// pad / trim a list to numSlots entries
	fitSlots { |arr, fill|
		var out = arr.keep(numSlots);
		while { out.size < numSlots } { out = out.add(fill) };
		^out
	}

	setRatios { |i, arr|
		ratioArr[i] = this.fitSlots(arr, 1.0);
		synths[i].set(\ratios, ratioArr[i]);
		this.pushWeights(i);
	}

	setWeights { |i, arr|
		weightArr[i] = this.fitSlots(arr.collect({ |w| w.clip(0, 1) }), 0.0);
		this.pushWeights(i);
	}

	// all-zero weights would make the choice undefined: fall back to the 1x slot
	pushWeights { |i|
		var w = weightArr[i].copy;
		var u;
		if(w.sum <= 0) {
			u = ratioArr[i].indexOfEqual(1.0) ? 0;
			w = Array.fill(numSlots, 0.0);
			w[u] = 1.0;
		};
		synths[i].set(\weights, w);
	}

	// idx = rice (0-based), which = 0 (curve A) or 1 (curve B), flat = [x1, y1, x2, y2, ...]
	setEnv { |idx, which, flat|
		var pts;
		pts = flat.clump(2).select({ |p| p.size == 2 });
		pts = pts.collect({ |p| [p[0].clip(0, 1), p[1].clip(0, 1)] });
		pts = pts.sort({ |p, q| p[0] <= q[0] });
		if(pts.size < 2) { ^this };
		pts = pts.keep(maxPts);
		envPts[idx][which] = pts;
		envBufs[idx][which].sendCollection(this.pchipTable(pts, envSize));
	}

	// Monotone cubic (PCHIP / Fritsch-Carlson) through the points: smooth, never overshoots 0..1
	pchipTable { |pts, n|
		var xs, ys, k, h, del, d, tbl;

		xs = pts.collect({ |p| p[0] });
		ys = pts.collect({ |p| p[1] });
		(1..(xs.size - 1)).do { |i|
			if(xs[i] <= xs[i - 1]) { xs[i] = xs[i - 1] + 0.0001 };
		};
		k = xs.size;
		h = Array.fill(k - 1, { |i| xs[i + 1] - xs[i] });
		del = Array.fill(k - 1, { |i| (ys[i + 1] - ys[i]) / h[i] });
		d = Array.fill(k, 0.0);

		if(k == 2) {
			d[0] = del[0];
			d[1] = del[0];
		} {
			(1..(k - 2)).do { |i|
				var w1, w2;
				if((del[i - 1] * del[i]) > 0) {
					w1 = (2 * h[i]) + h[i - 1];
					w2 = h[i] + (2 * h[i - 1]);
					d[i] = (w1 + w2) / ((w1 / del[i - 1]) + (w2 / del[i]));
				} {
					d[i] = 0.0;
				};
			};
			d[0]     = this.pchipEnd(h[0], h[1], del[0], del[1]);
			d[k - 1] = this.pchipEnd(h[k - 2], h[k - 3], del[k - 2], del[k - 3]);
		};

		tbl = Array.fill(n, { |m|
			var u, j, t, t2, t3, y;
			u = m / (n - 1);
			if(u <= xs[0]) {
				y = ys[0];
			} {
				if(u >= xs[k - 1]) {
					y = ys[k - 1];
				} {
					j = 0;
					while { (j < (k - 2)) and: { u >= xs[j + 1] } } { j = j + 1 };
					t = (u - xs[j]) / h[j];
					t2 = t * t;
					t3 = t2 * t;
					y = (((2 * t3) - (3 * t2) + 1) * ys[j])
					  + ((t3 - (2 * t2) + t) * h[j] * d[j])
					  + (((3 * t2) - (2 * t3)) * ys[j + 1])
					  + ((t3 - t2) * h[j] * d[j + 1]);
				};
			};
			y.clip(0, 1)
		});
		^tbl
	}

	// shape-preserving three-point end slope
	pchipEnd { |h0, h1, del0, del1|
		var dd;
		dd = ((((2 * h0) + h1) * del0) - (h0 * del1)) / (h0 + h1);
		if(dd.sign != del0.sign) {
			dd = 0.0;
		} {
			if((del0.sign != del1.sign) and: { dd.abs > (3 * del0.abs) }) {
				dd = 3 * del0;
			};
		};
		^dd
	}

	free {
		synths.do({ |s| s.free });
		bufsA.do({ |b| b.free });
		bufsB.do({ |b| b.free });
		envBufs.do({ |pair| pair.do({ |b| b.free }) });
		if(rescanTask.notNil) { rescanTask.stop };
		if(drySynth.notNil) { drySynth.free };
		if(dummyBus.notNil) { dummyBus.free };
	}
}
