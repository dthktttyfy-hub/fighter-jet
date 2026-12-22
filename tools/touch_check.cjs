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
//   5. Fine steering (#57), read from the game's own STICK lines (?stick-probe): a thumb
//      landing off the middle, slow slides, diagonals, sliding back after a push past the
//      edge, full speed and the stop on release, all measured in CSS points.
//      --steering runs only this step and prints the measurements; it passes the build of
//      #57 and later, and reports what an older build does.
// Needs playwright, see docs/WEB.md.
'use strict';

const {
	readOptions, openGame, restartRun, inHangar, leaveHangar, count, waitFor,
	STICK, STICK_REACH, FIRE, MUTE, STICK_FINGER, FIRE_FINGER, SPARE_FINGER,
	resumePaused,
} = require('./browser_play.cjs');

const ORDERS = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]];
const NAMES = ['stick', 'fire', 'mute'];
const FINGERS = [STICK_FINGER, FIRE_FINGER, SPARE_FINGER];
// World units from the middle that count as "at the side" (Playfield.PLAYER_BOUNDS is 4.6).
const AT_SIDE = 4.2;
// How long the game may take to show a change; a computer without a graphics card is slow.
const PATIENCE_MS = 6000;
// The steering measurement waits longer for a tick: see measureSteering.
const PROBE_PATIENCE_MS = 30000;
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
		// The jet is where the middle dark pixel is, not the average one: enemies that fly past
		// have a few dark pixels too, and those moved the average while the jet stood still.
		const columns = new Array(720).fill(0);
		let dark = 0;
		each(0, 940, 720, 180, (x, r, g, b) => {
			if (Math.max(r, g, b) < 85 && Math.max(r, g, b) - Math.min(r, g, b) < 22) { columns[x]++; dark++; }
		});
		let middle = 0;
		for (let seen = columns[0]; seen < dark / 2; seen += columns[middle]) middle++;
		const jet = dark > 400 ? (middle / 720) * 11.25 - 5.625 : null;
		let shot = 0;
		if (jet !== null) {
			const left = Math.max(0, middle - 60);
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

// ---- 5. Fine steering (#57) --------------------------------------------------------
// With ?stick-probe the game prints one "STICK ..." line a tick: the stick's movement
// vector, the jet's speed and place. A thumb is measured in CSS points, the unit of an
// iPhone screen (iPhone 13: 390 wide, so 1 pt is 720 / 390 = 1.85 view units).
function stickProbe(page, events = []) {
	const probe = { latest: null, lines: [] };
	page.on('console', (message) => {
		const match = /^STICK f=(\d+) held=(\d) mv=(\S+),(\S+) v=(\S+),(\S+) p=(\S+),(\S+) top=(\S+)/.exec(message.text());
		if (!match) return;
		const [f, held, mx, my, vx, vy, px, py, top] = match.slice(1).map(Number);
		probe.latest = { f, held, mv: [mx, my], v: [vx, vy], p: [px, py], top };
		probe.lines.push(probe.latest);
		if (probe.lines.length > 2000) probe.lines.splice(0, 1000);
	});
	// Waits for `ticks` physics ticks after now and at least `ms`, so an event sent just now
	// has been read by the game and the jet's speed has followed it.
	probe.after = async (ticks = 8, ms = 120) => {
		const from = probe.latest ? probe.latest.f : 0;
		const start = Date.now();
		const seen = events.length;
		while (!probe.latest || probe.latest.f < from + ticks || Date.now() - start < ms) {
			if (events.slice(seen).some((event) => /^RUN over/.test(event.text))) throw new Error('the run ended');
			if (Date.now() - start > PROBE_PATIENCE_MS) {
				const recent = events.slice(-3).map((event) => event.text).join(' | ');
				throw new Error(probe.latest
					? `the game stopped printing STICK lines after tick ${probe.latest.f} (last: ${recent})`
					: 'the game printed no STICK lines; is ?stick-probe in this build?');
			}
			await new Promise((resolve) => setTimeout(resolve, 15));
		}
		return probe.latest;
	};
	return probe;
}

const round = (value, places = 2) => Number(value.toFixed(places));
const strength = (seen) => round(Math.hypot(...seen.mv), 3);

async function measureSteering(game) {
	const { page, input, events } = game;
	const probe = stickProbe(page, events);
	const width = await page.evaluate(() => document.getElementById('canvas').getBoundingClientRect().width);
	const unitsPerPt = 720 / width;
	const at = (dx, dy = 0) => [STICK[0] + dx * unitsPerPt, STICK[1] - dy * unitsPerPt];
	const finger = async (dx, dy) => {
		await input.place({ [STICK_FINGER]: at(dx, dy) });
		return probe.after();
	};
	const lift = async () => {
		await input.place({});
		await probe.after(4);
	};
	// Enemies keep flying while the thumb is measured, and a crash ends the run. A part that
	// a crash cut short is measured again in a new run (at most three times).
	const over = (event) => /^RUN over/.test(event.text);
	const part = async (measure) => {
		for (let tries = 1; ; tries++) {
			if (events.length && over(events[events.length - 1])) {
				await input.place({});
				const { started } = await restartRun(game);
				if (!started) throw new Error('a new run did not start after a crash');
				await probe.after(30, 500);
			}
			const from = events.length;
			try {
				const out = await measure();
				if (!events.slice(from).some(over)) return out;
			} catch (error) {
				if (!events.slice(from).some(over) || tries >= 3) throw error;
			}
			if (tries >= 3) throw new Error('the jet crashed in three runs in a row');
		}
	};
	// The first enemies make WebKit without a graphics card stop for several seconds while it
	// prepares their drawing: start once they are on screen.
	await waitFor(events, 0, /^RUN stage=WAVE 1/, PROBE_PATIENCE_MS);
	await probe.after(60, 1000);
	const result = { pt_per_view_unit: round(1 / unitsPerPt, 4) };

	// a. The thumb lands off the middle and stays still.
	result.landing = await part(async () => {
		const landing = [];
		for (const pt of [0, 3, 6, 10, 15, 20, 30]) {
			landing.push([pt, strength(await finger(pt, 0))]);
			await lift();
		}
		return landing;
	});

	// b. The thumb lands in the middle and slides slowly right.
	result.slide = await part(async () => {
		const slide = [];
		await finger(0, 0);
		for (const pt of [1, 2, 3, 4, 5, 6, 7, 8, 10, 12, 15, 20, 25, 30, 35, 40, 45]) {
			slide.push([pt, strength(await finger(pt, 0))]);
		}
		await lift();
		return slide;
	});
	const moving = result.slide.find(([, share]) => share > 0);
	const full = result.slide.find(([, share]) => share >= 0.99);
	result.slide_starts_pt = moving ? moving[0] : null;
	result.slide_full_pt = full ? full[0] : null;

	// c. A sloppy landing 8 pt right and 6 pt down, then small slides right from there.
	result.sloppy = await part(async () => {
		const sloppy = [[0, strength(await finger(8, -6))]];
		for (const pt of [2, 4, 6]) sloppy.push([pt, strength(await finger(8 + pt, -6))]);
		await lift();
		return sloppy;
	});

	// d. Diagonals: the angle the jet goes at against the angle the thumb points at.
	result.diagonal = await part(async () => {
		const diagonal = [];
		for (const [pt, degrees] of [[12, 30], [12, 45], [12, 60], [30, 30], [30, 45], [30, 60]]) {
			await finger(0, 0);
			const rad = (degrees * Math.PI) / 180;
			const seen = await finger(pt * Math.cos(rad), pt * Math.sin(rad));
			const went = (Math.atan2(seen.mv[1], seen.mv[0]) * 180) / Math.PI;
			diagonal.push({ pt, degrees, went: round(went, 1), share: strength(seen) });
			await lift();
		}
		return diagonal;
	});

	// e. Full right, then back left 2 pt at a time: how far the thumb goes back before the jet
	// slows, stops and turns round.
	result.reversal_pt = await part(async () => {
		await finger(0, 0);
		await finger(45, 0);
		const back = { slows: null, stops: null, turns: null, full_left: null };
		for (let pt = 2; pt <= 120 && back.full_left === null; pt += 2) {
			const x = (await finger(45 - pt, 0)).mv[0];
			if (back.slows === null && x < 0.99) back.slows = pt;
			if (back.stops === null && x <= 0) back.stops = pt;
			if (back.turns === null && x < 0) back.turns = pt;
			if (back.full_left === null && x <= -0.99) back.full_left = pt;
		}
		await lift();
		return back;
	});

	// f. Full speed away from the nearer side, then the thumb lifts: ticks until it stops.
	Object.assign(result, await part(async () => {
		const side = (probe.latest.p[0] > 0) ? -1 : 1;
		await finger(0, 0);
		const flying = await finger(side * 45, 0);
		const liftedAt = probe.latest.f;
		await input.place({});
		await probe.after(12);
		const after = probe.lines.filter((line) => line.f > liftedAt);
		const firstFree = after.find((line) => !line.held);
		const still = after.find((line) => line.f >= (firstFree ? firstFree.f : Infinity) && line.v[0] === 0 && line.v[1] === 0);
		return {
			full_speed: { share: strength(flying), speed: round(Math.abs(flying.v[0]), 3), top: flying.top },
			release: firstFree && still
				? { ticks_to_stop: still.f - firstFree.f, glide_units: round(Math.abs(still.p[0] - firstFree.p[0]), 3) }
				: { ticks_to_stop: null },
		};
	}));
	result.runs_crashed = events.filter(over).length;
	return result;
}

// What #57 asks of fine steering, in the units measureSteering reports.
function steeringProblems(m) {
	const found = [];
	const moved = m.landing.filter(([, share]) => share > 0);
	if (moved.length) found.push(`a thumb landing ${moved[0][0]} pt off the middle moves the jet (${moved[0][1]} of full speed)`);
	if (m.slide_starts_pt === null || m.slide_starts_pt > 5) found.push(`a slide moves the jet only after ${m.slide_starts_pt} pt`);
	if (m.slide_full_pt === null || m.slide_full_pt - m.slide_starts_pt < 20) found.push(`the slow-to-full range is only ${m.slide_full_pt - m.slide_starts_pt} pt`);
	if (m.sloppy[0][1] > 0) found.push(`a sloppy landing already moves the jet (${m.sloppy[0][1]})`);
	for (const d of m.diagonal) if (Math.abs(d.went - d.degrees) > 1) found.push(`a thumb at ${d.degrees} degrees flies the jet at ${d.went}`);
	if (m.reversal_pt.slows === null || m.reversal_pt.slows > 4) found.push(`after a push past the edge the thumb comes back ${m.reversal_pt.slows} pt before the jet slows`);
	if (m.full_speed.share < 0.99 || m.full_speed.speed < m.full_speed.top - 0.01) found.push(`full deflection gives ${m.full_speed.speed} of ${m.full_speed.top}`);
	if (m.release.ticks_to_stop === null || m.release.ticks_to_stop > 3) found.push(`the jet takes ${m.release.ticks_to_stop} ticks to stop after the thumb lifts`);
	return found;
}

async function main() {
	const options = readOptions(process.argv.slice(2), { gpu: false, iphone: true, steering: false });
	const game = await openGame({ ...options, query: options.steering ? ['stick-probe'] : [] });
	// Progress goes to stderr, so a long run shows where it is; the result stays on stdout.
	const note = (text) => process.stderr.write(`${new Date().toISOString().slice(11, 19)} ${text}\n`);
	const { page, input, events, problems } = game;
	if (options.steering) {
		const steering = await measureSteering(game);
		problems.push(...steeringProblems(steering));
		console.log(JSON.stringify({ url: game.url, browser: options.browser, steering, problems }, null, 1));
		await game.close();
		process.exit(problems.length ? 1 : 0);
	}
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
		// The stick thumb lands on the stick and, once all three are down, slides to the side.
		const places = [STICK, FIRE, MUTE];
		const fingers = {};
		const problemsBefore = problems.length;
		for (const i of down) {
			fingers[FINGERS[i]] = places[i];
			await input.place({ ...fingers });
			await page.waitForTimeout(60);
		}
		fingers[STICK_FINGER] = [STICK[0] + side * STICK_REACH, STICK[1]];
		await input.place({ ...fingers });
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
				note(`order ${down.join('')}/${up.join('')} try ${tries}: ${finished ? 'done' : 'run ended, again'}; problems ${problems.length}`);
			}
		}
	}
	result.orders = `${passed} of ${ORDERS.length * ORDERS.length}`;
	if (passed < ORDERS.length ** 2) problems.push(`only ${result.orders} orders passed, after ${tries} tries`);

	note('focus lost');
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
		// The blur pauses the flight (#62). Both thumbs stay down through Resume: neither may
		// steer or fire until it presses again.
		if (!await resumePaused(game, from) && !interrupted(from)) problems.push('focus lost: the flight did not pause');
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
	note('waiting for a game over');
	// Weaving without firing ends the run within a minute or two; a won level would wait in the hangar.
	const giveUp = Date.now() + 240000;
	while (!over()) {
		if (inHangar(game)) await leaveHangar(game);
		if (Date.now() > giveUp) {
			problems.push('no game over within 4 minutes of weaving without firing');
			break;
		}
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
