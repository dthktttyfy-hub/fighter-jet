#!/usr/bin/env node
// Puts three fingers on a browser build at once: the stick, FIRE and the mute button (#39).
//
//   node tools/touch_check.cjs build/web                       Chromium, emulated iPhone 13
//   node tools/touch_check.cjs build/web --browser webkit      Safari's engine
//
// Options: --gpu (Chromium with the real graphics card), --headed.
//
// The checks, all on the normal build and read from the drawn picture:
//   1. Mute as the very first touch: the button changes, nothing is fired, nothing moves.
//   2. Every order of putting the three fingers down with every order of lifting them (36):
//      the jet goes to the side the stick points at and fires, the button changes once,
//      each finger still works while another one is lifted, and at the end nothing is stuck.
//   3. The page loses focus with both thumbs down: the jet stops and holds its fire.
//   4. Mute on the game-over panel does not start a new run; a tap elsewhere does.
// Needs playwright, see docs/WEB.md.
'use strict';

const {
	readOptions, openGame, restartRun, inHangar, leaveHangar, count, waitFor,
	STICK, STICK_REACH, FIRE, MUTE, STICK_FINGER, FIRE_FINGER, SPARE_FINGER,
} = require('./browser_play.cjs');

const ORDERS = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]];
const NAMES = ['stick', 'fire', 'mute'];
const FINGERS = [STICK_FINGER, FIRE_FINGER, SPARE_FINGER];
// World units from the middle that count as "at the side" (Playfield.PLAYER_BOUNDS is 4.6).
const AT_SIDE = 4.2;
// How long the game may take to show a change; a computer without a graphics card is slow.
const PATIENCE_MS = 6000;
// A broken build would go on for ever: stop after this many problems, or tries of an order.
const MAX_PROBLEMS = 3;
const MAX_TRIES = 100;
// The same for the one step with the lost focus.
const MAX_FOCUS_TRIES = 5;

// Reads one screenshot: where the jet is (null while it blinks after a hit), whether its
// shots are in the air in front of it, and whether the mute button shows "muted".
// `reader` is an empty page of its own, so hundreds of pictures do not fill the game's memory.
async function lookWith(reader, page) {
	const png = await page.locator('#canvas').screenshot();
	return reader.evaluate(async ({ data, button }) => {
		const image = new Image();
		image.src = `data:image/png;base64,${data}`;
		await image.decode();
		const canvas = document.createElement('canvas');
		canvas.width = 720;
		canvas.height = 1280;
		const context = canvas.getContext('2d', { willReadFrequently: true });
		context.drawImage(image, 0, 0, 720, 1280);
		const each = (left, top, width, height, visit) => {
			const pixels = context.getImageData(left, top, width, height).data;
			for (let i = 0; i < pixels.length; i += 4) visit((i / 4) % width, pixels[i], pixels[i + 1], pixels[i + 2]);
		};
		let sum = 0;
		let dark = 0;
		each(0, 940, 720, 180, (x, r, g, b) => {
			if (Math.max(r, g, b) < 85 && Math.max(r, g, b) - Math.min(r, g, b) < 22) { sum += x; dark++; }
		});
		const jet = dark > 400 ? (sum / dark / 720) * 11.25 - 5.625 : null;
		let shot = 0;
		if (jet !== null) {
			const left = Math.max(0, Math.round(sum / dark) - 60);
			each(left, 500, Math.min(120, 720 - left), 420, (x, r, g, b) => {
				const yellow = r > 225 && g > 170 && g < 235 && b < 110;
				const cyan = r > 70 && r < 140 && g > 225 && b > 235;
				if (yellow || cyan) shot++;
			});
		}
		let pink = 0;
		each(button[0] - 36, button[1] - 36, 72, 72, (x, r, g, b) => { if (r > 200 && g < 175 && b < 160) pink++; });
		return { jet, firing: shot > 25, muted: pink > 60 };
	}, { data: png.toString('base64'), button: MUTE });
}

async function main() {
	const options = readOptions(process.argv.slice(2), { gpu: false, iphone: true });
	const game = await openGame(options);
	const { page, input, events, problems } = game;
	const reader = await (await page.context().browser().newContext()).newPage();
	const look = () => lookWith(reader, page);
	const result = { url: game.url, browser: options.browser, input: 'three fingers (emulated iPhone 13)' };

	// Waits until a look at the game passes, and reports `what` when none does in time.
	const expect = async (what, passes) => {
		const end = Date.now() + PATIENCE_MS;
		let seen;
		do {
			seen = await look();
			if (passes(seen)) return true;
		} while (Date.now() < end);
		problems.push(`${what}: ${JSON.stringify(seen)}`);
		return false;
	};
	const expectStill = async (what) => {
		const end = Date.now() + PATIENCE_MS;
		let before = null;
		while (Date.now() < end) {
			const seen = await look();
			if (before !== null && seen.jet !== null && Math.abs(seen.jet - before) < 0.05) return;
			before = seen.jet;
			await page.waitForTimeout(100);
		}
		problems.push(`${what}: the jet kept moving`);
	};
	const over = () => {
		const texts = events.map((event) => event.text);
		return texts.lastIndexOf('RUN start') < texts.findLastIndex((text) => /^RUN (over|victory)/.test(text));
	};

	// Whether the run ended, or the jet landed in the hangar, since the event number `from`.
	const interrupted = (from) => count(events.slice(from), /^RUN (over|victory|level_clear)/) > 0;

	// The jet can win the boss fight on the way: the hangar is then open until it takes off.
	const backToFlying = async () => {
		if (inHangar(game)) await leaveHangar(game);
		if (!over()) return;
		await page.waitForTimeout(800);
		await restartRun(game);
	};

	// 1. The very first touch of the page.
	const atStart = events.length;
	const start = await look();
	await input.mute();
	await expect('mute as the first touch', (seen) => seen.muted && !seen.firing && Math.abs(seen.jet - start.jet) < 0.05);
	await input.mute();
	await expect('mute again', (seen) => !seen.muted);
	if (count(events.slice(atStart), /^RUN start/)) problems.push('the first touches started a new run');
	result.first_touch = problems.length === 0;

	// 2. Every order. The enemies play on: an order the run ended in is tried again.
	let muted = false;
	let passed = 0;
	const tryOrder = async (down, up) => {
		const from = events.length;
		if (over() || inHangar(game)) return false;
		const name = `down ${down.map((i) => NAMES[i]).join(', ')}; up ${up.map((i) => NAMES[i]).join(', ')}`;
		const before = await look();
		const side = (before.jet || 0) > 0 ? -1 : 1;
		const places = [[STICK[0] + side * STICK_REACH, STICK[1]], FIRE, MUTE];
		const fingers = {};
		const problemsBefore = problems.length;
		for (const i of down) {
			fingers[FINGERS[i]] = places[i];
			await input.place({ ...fingers });
			await page.waitForTimeout(60);
		}
		await expect(`${name}: all down`, (seen) => seen.jet * side > AT_SIDE && seen.firing && seen.muted !== muted);
		for (const i of up) {
			delete fingers[FINGERS[i]];
			await input.place({ ...fingers });
			await page.waitForTimeout(60);
			if (fingers[FIRE_FINGER]) await expect(`${name}: ${NAMES[i]} lifted`, (seen) => seen.firing);
			if (fingers[STICK_FINGER]) await expect(`${name}: ${NAMES[i]} lifted`, (seen) => seen.jet * side > AT_SIDE);
		}
		await expectStill(`${name}: all lifted`);
		await expect(`${name}: all lifted`, (seen) => !seen.firing && seen.jet !== null && seen.muted !== muted);
		// After a game over the same fingers start the next run, as they should, and after a won
		// boss fight the jet is in the hangar: try again.
		if (interrupted(from)) {
			problems.length = problemsBefore;
			return false;
		}
		if (count(events.slice(from), /^RUN start/)) problems.push(`${name}: a new run started: ${events.slice(from).map((event) => event.text).join(' | ')}`);
		passed += problems.length === problemsBefore ? 1 : 0;
		return true;
	};
	let tries = 0;
	for (const down of ORDERS) {
		for (const up of ORDERS) {
			for (let finished = false; !finished && tries < MAX_TRIES && problems.length < MAX_PROBLEMS;) {
				tries++;
				await backToFlying();
				muted = (await look()).muted;
				finished = await tryOrder(down, up);
			}
		}
	}
	result.orders = `${passed} of ${ORDERS.length * ORDERS.length}`;
	if (passed < ORDERS.length ** 2) problems.push(`only ${result.orders} orders passed, after ${tries} tries`);

	// 3. Focus lost with both thumbs down. Tried again when the run ended meanwhile, as above.
	const tryFocusLost = async () => {
		const from = events.length;
		const problemsBefore = problems.length;
		await input.steer(1, true);
		await page.waitForTimeout(150);
		await page.evaluate(() => {
			document.getElementById('canvas').blur();
			window.dispatchEvent(new Event('blur'));
		});
		await expectStill('focus lost');
		await expect('focus lost', (seen) => !seen.firing && seen.jet !== null);
		await input.release();
		if (!interrupted(from)) return true;
		problems.length = problemsBefore;
		return false;
	};
	let focusTries = 0;
	let focusTested = false;
	while (!focusTested && focusTries < MAX_FOCUS_TRIES) {
		focusTries++;
		await backToFlying();
		focusTested = await tryFocusLost();
	}
	if (!focusTested) problems.push(`focus lost: the run ended in each of ${focusTries} tries`);

	// 4. The mute button on the game-over panel.
	while (!over()) {
		await input.steer(-1, false);
		await page.waitForTimeout(700);
		await input.steer(1, false);
		await page.waitForTimeout(700);
	}
	await input.release();
	await page.waitForTimeout(1500);
	const ended = events.length;
	const panel = await look();
	await input.mute();
	await expect('mute on the panel', (seen) => seen.muted !== panel.muted);
	const started = await waitFor(events, ended, /^RUN start/, 1500).catch(() => null);
	if (started) problems.push('mute on the game-over panel started a new run');
	const restart = await restartRun(game);
	if (!restart.started) problems.push('a tap on the panel did not start a new run');
	result.panel = { mute_started_a_run: Boolean(started), tap_started_a_run: Boolean(restart.started) };

	result.problems = problems;
	result.pass = problems.length === 0;
	console.log(JSON.stringify(result, null, 2));
	await game.close();
	process.exit(problems.length ? 1 : 0);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
