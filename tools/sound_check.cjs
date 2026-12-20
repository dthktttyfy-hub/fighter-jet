#!/usr/bin/env node
// Measures the real audio signal a browser build sends to the speakers (#39).
//
//   node tools/sound_check.cjs build/web                              desktop: keyboard
//   node tools/sound_check.cjs build/web --browser webkit --iphone    phone: touch
//   node tools/sound_check.cjs build/web --minutes 5                  also: sound over time
//
// Everything the page sends to the audio output is also sent to a meter, which
// reports the loudest sample seen since the last reset. The checks:
//   1. After the page has loaded and before any key or touch: silent.
//   2. After the first input, with the jet firing: a real signal.
//   3. Muted (button or M key): silent while still firing. Unmuted: a signal again.
//   4. The page hidden: silent while hidden; a signal again when it is back.
//   5. With --minutes N: N minutes of play over several runs. Firing starts as many sounds
//      at the end as at the beginning, and whenever it goes quiet no sound is left running.
//      The game has a fixed set of voices (scripts/sound_fx.gd), so one that never came
//      free again would show up here.
//   6. No console errors or warnings.
// Some WebKit builds (the one Playwright ships for Windows) have no Web Audio at all. There
// the signal cannot be measured: the run then checks that the game loads, plays and the
// mute button works without a single error, and says so in "signal".
// The keyboard run presses M; the iPhone run taps the button. Needs playwright, see docs/WEB.md.
'use strict';

const { readOptions, openGame, restartRun, inHangar, leaveHangar, resumePaused } = require('./browser_play.cjs');

const SIGNAL = 0.01;
const SILENT = 0.0005;
// --minutes: one stretch of fire, the longest wait for quiet, and how many sounds a later
// stretch must start compared with the first ones.
const STRETCH_MS = 6000;
const QUIET_MS = 10000;
const STILL_STARTING = 0.7;

// Runs in the page before the game: copies what reaches the speakers to a meter and counts
// the sounds that start and end.
function watchSpeakers() {
	window.__audio = { contexts: [], peak: 0, started: 0, ended: 0, supported: typeof AudioNode !== 'undefined' };
	if (!window.__audio.supported) return;
	const state = window.__audio;

	const start = AudioBufferSourceNode.prototype.start;
	AudioBufferSourceNode.prototype.start = function (...args) {
		state.started++;
		this.addEventListener('ended', () => { state.ended++; }, { once: true });
		return start.apply(this, args);
	};

	const connect = AudioNode.prototype.connect;
	AudioNode.prototype.connect = function (target, ...rest) {
		if (target instanceof AudioDestinationNode && !this.__tapped) {
			this.__tapped = true;
			// A worklet runs on the audio thread, so it sees every buffer even when the page
			// is busy drawing; it reports the loudest sample of each stretch to the page.
			const source = this;
			state.contexts.push(target.context);
			const code = 'registerProcessor("peak-meter", class extends AudioWorkletProcessor {'
				+ 'constructor() { super(); this.peak = 0; this.count = 0; }'
				+ 'process(inputs) { const input = inputs[0][0]; if (input) { for (const v of input) this.peak = Math.max(this.peak, Math.abs(v)); }'
				+ 'if (++this.count % 16 === 0) { this.port.postMessage(this.peak); this.peak = 0; } return true; } });';
			const url = URL.createObjectURL(new Blob([code], { type: 'text/javascript' }));
			target.context.audioWorklet.addModule(url).then(() => {
				const meter = new AudioWorkletNode(target.context, 'peak-meter');
				meter.port.onmessage = (event) => { state.peak = Math.max(state.peak, event.data); };
				connect.call(source, meter);
				connect.call(meter, target);
			});
		}
		return connect.call(this, target, ...rest);
	};
}

async function main() {
	const options = readOptions(process.argv.slice(2), { minutes: '0' });
	const game = await openGame(options, watchSpeakers);
	const { page, input, events, problems } = game;
	const result = { browser: options.browser, input: input.name, peaks: {} };
	const supported = await page.evaluate(() => window.__audio.supported);
	result.signal = supported ? 'measured' : 'not measurable: this browser build has no Web Audio';

	// The loudest sample while `act` runs, reported as `name`; it must be a signal or silence.
	const measure = async (name, wanted, act) => {
		await page.evaluate(() => { window.__audio.peak = 0; });
		await act();
		const peak = await page.evaluate(() => window.__audio.peak);
		result.peaks[name] = Number(peak.toFixed(4));
		if (!supported) return;
		if (wanted === 'signal' && peak < SIGNAL) problems.push(`no signal: ${name} (peak ${peak})`);
		if (wanted === 'silence' && peak > SILENT) problems.push(`not silent: ${name} (peak ${peak})`);
	};
	const fire = async (ms) => {
		await input.steer(-1, true);
		await page.waitForTimeout(ms);
		await input.release();
	};
	const setHidden = (hidden) => page.evaluate((value) => {
		Object.defineProperty(document, 'hidden', { configurable: true, get: () => value });
		Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => (value ? 'hidden' : 'visible') });
		document.dispatchEvent(new Event('visibilitychange'));
	}, hidden);

	// 1 and 2. Before and after the first input.
	await page.waitForTimeout(2500);
	await measure('before_first_input', 'silence', () => page.waitForTimeout(1500));
	result.context_states = await page.evaluate(() => window.__audio.contexts.map((context) => context.state));
	await input.focus();
	await measure('firing', 'signal', () => fire(1500));

	// 3. Muted and unmuted.
	await input.mute();
	await page.waitForTimeout(600);
	await measure('muted_firing', 'silence', () => fire(1500));
	await input.mute();
	await page.waitForTimeout(300);
	await measure('unmuted_firing', 'signal', () => fire(1500));

	// 4. Hidden and back.
	const hiddenFrom = events.length;
	await setHidden(true);
	await page.waitForTimeout(500);
	await measure('hidden_firing', 'silence', () => fire(1500));
	await setHidden(false);
	await page.waitForTimeout(300);
	// The flight stays paused, and silent, until the player presses Resume (#62).
	await measure('back_but_paused', 'silence', () => page.waitForTimeout(1000));
	if (!await resumePaused(game, hiddenFrom)) problems.push('hiding the page did not pause the flight');
	await measure('back_from_hidden', 'signal', () => fire(1500));

	// 5. Over time.
	if (Number(options.minutes) > 0) result.over_time = await playOn(game, Number(options.minutes), supported);

	result.run_lines = events.length;
	result.problems = problems;
	result.pass = problems.length === 0;
	console.log(JSON.stringify(result, null, 2));
	await game.close();
	process.exit(problems.length ? 1 : 0);
}

// Plays for `minutes`: a stretch of fire, then quiet, again and again, over as many runs as
// it takes. Returns the sounds started in each stretch and what was left running after it.
async function playOn(game, minutes, supported) {
	const { page, input, events, problems } = game;
	const counts = () => page.evaluate(() => ({ started: window.__audio.started, running: window.__audio.started - window.__audio.ended }));
	const texts = () => events.map((event) => event.text);
	const over = () => texts().lastIndexOf('RUN start') < texts().findLastIndex((text) => /^RUN (over|victory)/.test(text));
	const end = Date.now() + minutes * 60000;
	const started = [];
	const leftRunning = [];
	let runs = 1;
	while (Date.now() < end) {
		if (over()) {
			await page.waitForTimeout(1500);
			await restartRun(game);
			runs++;
		} else if (inHangar(game)) {
			await leaveHangar(game);
		}
		const before = await counts();
		const stretchEnd = Date.now() + STRETCH_MS;
		for (let side = -1; Date.now() < stretchEnd && !over() && !inHangar(game); side = -side) {
			await input.steer(side, true);
			await page.waitForTimeout(500);
		}
		await input.release();
		const after = await counts();
		if (!over() && !inHangar(game)) started.push(after.started - before.started);
		const quietBy = Date.now() + QUIET_MS;
		let running = after.running;
		while (running > 0 && Date.now() < quietBy) {
			await page.waitForTimeout(50);
			running = (await counts()).running;
		}
		leftRunning.push(running);
	}
	const mean = (list) => Math.round(list.reduce((sum, value) => sum + value, 0) / Math.max(1, list.length));
	const third = Math.ceil(started.length / 3);
	const first = mean(started.slice(0, third));
	const last = mean(started.slice(-third));
	if (supported) {
		if (first === 0 || last < first * STILL_STARTING) problems.push(`sounds ran dry: ${first} a stretch at first, ${last} at the end`);
		if (Math.max(...leftRunning) > 0) problems.push(`sounds still running after ${QUIET_MS / 1000} s of quiet: ${leftRunning}`);
	}
	return { minutes, runs, stretches: started.length, sounds_per_stretch_first: first, sounds_per_stretch_last: last, most_left_running: Math.max(...leftRunning), started };
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
