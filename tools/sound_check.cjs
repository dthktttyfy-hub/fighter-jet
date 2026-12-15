#!/usr/bin/env node
// Measures the real audio signal a browser build sends to the speakers (#39).
//
//   node tools/sound_check.cjs build/web                              desktop: keyboard
//   node tools/sound_check.cjs build/web --browser webkit --iphone    phone: touch
//
// Everything the page sends to the audio output is also sent to a meter, which
// reports the loudest sample seen since the last reset. The checks:
//   1. After the page has loaded and before any key or touch: silent.
//   2. After the first input, with the jet firing: a real signal.
//   3. Muted (button or M key): silent while still firing. Unmuted: a signal again.
//   4. The page hidden: silent while hidden; a signal again when it is back.
//   5. No console errors or warnings.
// Some WebKit builds (the one Playwright ships for Windows) have no Web Audio at all. There
// the signal cannot be measured: the run then checks that the game loads, plays and the
// mute button works without a single error, and says so in "signal".
// The keyboard run presses M; the iPhone run taps the button. Needs the playwright
// package and browsers, as for tools/play_check.cjs.
'use strict';

const playwright = require('playwright');
const { serve, keyboardInput, touchInput } = require('./play_check.cjs');

// The mute button in view units (720 x 1280), from scripts/mute_button.gd.
const MUTE = [640, 148];
const SIGNAL = 0.01;
const SILENT = 0.0005;

// Runs in the page before the game: copies what reaches the speakers to a meter.
function watchSpeakers() {
	window.__audio = { contexts: [], peak: 0, supported: typeof AudioNode !== 'undefined' };
	if (!window.__audio.supported) return;
	const original = AudioNode.prototype.connect;
	const state = window.__audio;
	AudioNode.prototype.connect = function (target, ...rest) {
		if (typeof AudioDestinationNode !== 'undefined' && target instanceof AudioDestinationNode && !this.__tapped) {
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
				original.call(source, meter);
				original.call(meter, target);
			});
		}
		return original.call(this, target, ...rest);
	};
}

async function main() {
	const args = process.argv.slice(2);
	const options = { target: null, browser: 'chromium', iphone: false };
	for (let i = 0; i < args.length; i++) {
		if (args[i] === '--iphone') options.iphone = true;
		else if (args[i] === '--browser') options.browser = args[++i];
		else options.target = args[i];
	}
	if (!options.target) throw new Error('Give the build folder, for example build/web');
	const server = await serve(options.target);
	const launch = { headless: true };
	if (options.browser === 'chromium') launch.args = ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'];
	const browser = await playwright[options.browser].launch(launch);
	const context = await browser.newContext(options.iphone
		? { ...playwright.devices['iPhone 13'], defaultBrowserType: undefined }
		: { viewport: { width: 450, height: 800 } });
	await context.addInitScript(watchSpeakers);
	const page = await context.newPage();
	const problems = [];
	const events = [];
	page.on('console', (message) => {
		const text = message.text();
		if (text.startsWith('RUN ')) events.push(text);
		if (message.type() === 'error' || /(^|[^A-Z])(ERROR|WARNING|SCRIPT ERROR):/.test(text)) problems.push(text);
	});
	page.on('pageerror', (error) => problems.push(`page error: ${error.message}`));

	await page.goto(`http://127.0.0.1:${server.address().port}/index.html${options.iphone ? '?safe-area=47,0,34,0' : ''}`);
	await page.waitForFunction(() => !document.getElementById('status'), null, { timeout: 120000 });
	const input = options.iphone ? touchInput(page) : keyboardInput(page);

	const measure = async (label, ms) => {
		await page.evaluate(() => { window.__audio.peak = 0; });
		await page.waitForTimeout(ms);
		const peak = await page.evaluate(() => window.__audio.peak);
		result.peaks[label] = Number(peak.toFixed(4));
		return peak;
	};
	const result = { browser: options.browser, input: options.iphone ? 'touch (emulated iPhone 13)' : 'keyboard', peaks: {} };
	const pressMute = async () => {
		if (options.iphone) {
			await page.evaluate(() => { window.__fingers = {}; });
			const place = touchInput(page);
			await place.idle();
			await page.evaluate(([x, y]) => {
				const canvas = document.getElementById('canvas');
				const box = canvas.getBoundingClientRect();
				const px = box.left + (x / 720) * box.width;
				const py = box.top + (y / 1280) * box.height;
				const touch = { identifier: 99, target: canvas, clientX: px, clientY: py, pageX: px, pageY: py, screenX: px, screenY: py };
				for (const kind of ['touchstart', 'touchend']) {
					const event = new Event(kind, { bubbles: true, cancelable: true });
					const list = (items) => Object.assign(items.slice(), { item: (i) => items[i] });
					Object.defineProperty(event, 'touches', { value: list(kind === 'touchstart' ? [touch] : []) });
					Object.defineProperty(event, 'targetTouches', { value: list(kind === 'touchstart' ? [touch] : []) });
					Object.defineProperty(event, 'changedTouches', { value: list([touch]) });
					canvas.dispatchEvent(event);
				}
			}, MUTE);
		} else {
			await page.keyboard.press('KeyM');
		}
	};
	const firing = async (ms) => { await input.fight(-1); await page.waitForTimeout(ms); await input.idle(); };

	const supported = await page.evaluate(() => window.__audio.supported);
	result.signal = supported ? 'measured' : 'not measurable: this browser build has no Web Audio';

	// 1. Before any input.
	await page.waitForTimeout(2500);
	const before = await measure('before_first_input', 1500);
	result.context_states = await page.evaluate(() => window.__audio.contexts.map((c) => c.state));
	if (supported && before > SILENT) problems.push(`sound before the first input (peak ${before})`);

	// 2. After the first input, firing.
	await input.focus();
	await page.evaluate(() => { window.__audio.peak = 0; });
	await firing(1500);
	const fired = await page.evaluate(() => window.__audio.peak);
	result.peaks.firing = Number(fired.toFixed(4));
	if (supported && fired < SIGNAL) problems.push(`no signal after firing (peak ${fired})`);

	// 3. Muted, firing; then unmuted, firing.
	await pressMute();
	await page.waitForTimeout(600);
	await page.evaluate(() => { window.__audio.peak = 0; });
	await firing(1500);
	const muted = await page.evaluate(() => window.__audio.peak);
	result.peaks.muted_firing = Number(muted.toFixed(4));
	if (supported && muted > SILENT) problems.push(`sound while muted (peak ${muted})`);
	await pressMute();
	await page.waitForTimeout(300);
	await page.evaluate(() => { window.__audio.peak = 0; });
	await firing(1500);
	const unmuted = await page.evaluate(() => window.__audio.peak);
	result.peaks.unmuted_firing = Number(unmuted.toFixed(4));
	if (supported && unmuted < SIGNAL) problems.push(`no signal after unmuting (peak ${unmuted})`);

	// 4. A hidden page is silent, and sound comes back with it.
	const setHidden = (hidden) => page.evaluate((value) => {
		Object.defineProperty(document, 'hidden', { configurable: true, get: () => value });
		Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => (value ? 'hidden' : 'visible') });
		document.dispatchEvent(new Event('visibilitychange'));
	}, hidden);
	await setHidden(true);
	await page.waitForTimeout(500);
	await page.evaluate(() => { window.__audio.peak = 0; });
	await firing(1500);
	const hidden = await page.evaluate(() => window.__audio.peak);
	result.peaks.hidden_firing = Number(hidden.toFixed(4));
	if (supported && hidden > SILENT) problems.push(`sound while the page was hidden (peak ${hidden})`);
	await setHidden(false);
	await page.waitForTimeout(300);
	await page.evaluate(() => { window.__audio.peak = 0; });
	await firing(1500);
	const back = await page.evaluate(() => window.__audio.peak);
	result.peaks.back_from_hidden = Number(back.toFixed(4));
	if (supported && back < SIGNAL) problems.push(`no signal after the page came back (peak ${back})`);

	result.run_lines = events.length;
	result.problems = problems;
	result.pass = problems.length === 0;
	console.log(JSON.stringify(result, null, 2));
	await browser.close();
	server.close();
	process.exit(problems.length ? 1 : 0);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
