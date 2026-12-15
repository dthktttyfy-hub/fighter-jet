#!/usr/bin/env node
// Flies the whole mission in a browser build the way a person does: start to victory and
// replay, then start to game over and restart. Normal key or touch events only; it reads
// the drawn picture to see the jet and the "RUN ..." lines the game prints.
//
//   node tools/mission_check.cjs build/web --gpu                        keyboard
//   node tools/mission_check.cjs build/web --gpu --iphone               two thumbs
//   node tools/mission_check.cjs build/web --browser webkit --iphone    Safari's engine
//   node tools/mission_check.cjs https://example.pages.dev --gpu        a published copy
//
// Options:
//   --browser chromium|webkit   default chromium
//   --iphone                    emulated iPhone 13, played by touch
//   --gpu                       Chromium draws with the real graphics card
//   --shots DIR                 save pictures of every stage
//   --log FILE                  save the RUN lines with the game clock; tools/run_total.py replays them
//   --headed                    show the browser window
//
// The plan:
//   1. Fly the mission along ROUTES below, up to ATTEMPTS times, until the victory. The
//      winning run must collect both crystals and fly wave 2 unarmed without a hit.
//   2. Start again from the victory panel.
//   3. Shoot down three ships, then fly unarmed until the last life is lost, so the log
//      also holds a run with a lost chain.
//   4. Start again from the game-over panel; the first kill scores 10.
//   5. Through all of it: no ship and no Diver ring drawn against a side of the picture.
//
// It needs a computer that draws the game at 12 pictures a second or more, so it is not
// one of GitHub's checks: run it before merging a change to the mission, the enemies, the
// jet or the boss. When a wave changes, its route below must change with it.
// Needs playwright, see docs/WEB.md.
'use strict';

const fs = require('fs');
const path = require('path');
const { readOptions, openGame, restartRun, count, waitFor } = require('./browser_play.cjs');

const ATTEMPTS = 3;
const MISSION_SECONDS = 150;
const DEFEAT_SECONDS = 120;
// The view is 11.25 world units wide (scripts/playfield.gd); ships keep 0.1 clear of a side.
const HALF_VIEW = 5.625;
const FURTHEST_ALLOWED = HALF_VIEW - 0.1 + 0.04; // half a pixel of the picture that is read

// ---- Where to fly ------------------------------------------------------------------
// One function per stage (the text the game reports): from `t`, the game seconds since the
// stage began, and the run so far, to where the jet should be (`x`, world units from the
// middle) and whether to hold fire. The formations and their times are Mission.WAVES.

// A row swings from side to side; the jet swings with the gap it sits under (Scout.SWAY_PERIOD).
const SWAY = 0.4;
const SWAY_PERIOD = 2.4;
const sway = (seconds) => SWAY * Math.sin((2 * Math.PI * seconds) / SWAY_PERIOD);

// The boss visits three places in turn; its lane is drawn from there to the gap in the fan.
const BOSS_PLACES = [
	{ boss: -2, gap: -3.87 },
	{ boss: 2, gap: 3.87 },
	{ boss: 0, gap: 0 },
];

const ROUTES = {
	'GET READY': () => ({ x: 0, fire: true }),
	// Under the first V, then under the second one, whose carrier drops the twin-shot crystal.
	'WAVE 1': (t) => ({ x: t < 1.6 ? -2.5 : 2.5, fire: true }),
	'WAVE 1 CLEAR': (t, run) => ({ x: run.crystals < 1 ? 2.5 : -2, fire: t < 1.5 }),
	// Unarmed: through the gap of the first row (slot 1, left), then of the second (slot 5,
	// right), then away from each Diver's line after it has locked on.
	'WAVE 2': (t) => {
		if (t < 3.0) return { x: -3 + sway(t), fire: false };
		if (t < 6.5) return { x: 3 - sway(t - 3.5), fire: false };
		if (t < 7.7) return { x: 2.8, fire: false };
		if (t < 8.55) return { x: -2.8, fire: false };
		return { x: 0, fire: false };
	},
	'WAVE 2 CLEAR': () => ({ x: 0, fire: false }),
	// Shoot the first V; unarmed through the middle gap (slot 3); sidestep the Divers;
	// unarmed through the second row; then wait under the last V for its crystal.
	'WAVE 3': (t) => {
		const fire = !(t > 2.8 && t < 5.2) && !(t > 8 && t < 10.5);
		if (t < 4.3) return { x: 0, fire };
		if (t < 6.4) return { x: sway(t - 2.6), fire };
		if (t < 9.4) return { x: 2, fire };
		if (t < 10.75) return { x: -1.5 - sway(t - 7.8), fire };
		return { x: 2.5, fire };
	},
	'WAVE 3 CLEAR': (t, run) => ({ x: run.crystals < 2 ? 2.5 : 0, fire: true }),
	// Wait in the gap until the fan has passed, then sit under the open eye.
	BOSS: (t, run) => {
		if (run.guards === 0) return { x: -2, fire: true };
		const place = BOSS_PLACES[(run.guards - 1) % BOSS_PLACES.length];
		const eyeOpen = run.phase === 'exposed' && run.sinceFan >= 2.5;
		return { x: eyeOpen ? place.boss : place.gap, fire: true };
	},
};

// ---- Seeing ------------------------------------------------------------------------
// Runs in the page before the game. After every drawn picture it copies the canvas to a
// small one and reads it:
//   jet       the middle of the dark grey pixels in the band where the jet flies
//   furthest  the outermost dark purple (scout, boss) and red (Diver, its ring, also the
//             glow of the jet's engines) pixel so far, in each stage; every third picture
// It also keeps the game's own clock (the engine never advances more than 8 ticks for one
// picture) and stamps each RUN line with it, so a slow computer flies the same route.
function watchGame() {
	const WIDTH = 360;
	const HEIGHT = 640;
	const JET_TOP = 472;
	const JET_BOTTOM = 560;
	const BOSS_BOTTOM = 230;
	const VIEW = 11.25;
	const LONGEST_STEP = 8 / 60;
	const FURTHEST_EVERY = 3;
	const watch = { clock: 0, step: 0, jet: null, lines: [], stage: '', quietUntil: 0, furthest: {} };
	window.__watch = watch;

	const log = console.log.bind(console);
	console.log = (...args) => {
		const text = String(args[0]);
		if (text.startsWith('RUN ')) {
			watch.lines.push({ clock: watch.clock, text });
			if (text.startsWith('RUN stage=')) watch.stage = text.slice(10);
			// A lost life tints the whole picture red for a moment.
			if (text.startsWith('RUN hit')) watch.quietUntil = watch.clock + 1.5;
		}
		log(...args);
	};

	const small = document.createElement('canvas');
	small.width = WIDTH;
	small.height = HEIGHT;
	const picture = small.getContext('2d', { willReadFrequently: true });

	const findJet = () => {
		const pixels = picture.getImageData(0, JET_TOP, WIDTH, JET_BOTTOM - JET_TOP).data;
		let sum = 0;
		let found = 0;
		for (let i = 0; i < pixels.length; i += 4) {
			const brightest = Math.max(pixels[i], pixels[i + 1], pixels[i + 2]);
			const darkest = Math.min(pixels[i], pixels[i + 1], pixels[i + 2]);
			if (brightest < 85 && brightest - darkest < 22) {
				sum += (i / 4) % WIDTH;
				found++;
			}
		}
		watch.jet = found > 100 ? ((sum / found + 0.5) / WIDTH) * VIEW - VIEW / 2 : null;
	};

	// The boss throws red fire past the sides on purpose, so in its stage only the purple
	// of the boss itself is read, in the part of the picture where it hangs.
	const findFurthest = () => {
		const boss = watch.stage === 'BOSS';
		const pixels = picture.getImageData(0, 0, WIDTH, boss ? BOSS_BOTTOM : HEIGHT).data;
		for (let i = 0; i < pixels.length; i += 4) {
			const red = pixels[i];
			const green = pixels[i + 1];
			const blue = pixels[i + 2];
			let what = null;
			if (red > green + 25 && blue > red + 10 && blue < 170) what = 'purple';
			else if (!boss && red > 150 && green < 95 && blue < 95) what = 'red';
			if (!what) continue;
			const x = (i / 4) % WIDTH;
			const reach = Math.max(VIEW / 2 - (x / WIDTH) * VIEW, ((x + 1) / WIDTH) * VIEW - VIEW / 2);
			const key = `${watch.stage || 'GET READY'} ${what}`;
			if (reach > (watch.furthest[key] || 0)) watch.furthest[key] = reach;
		}
	};

	const nextFrame = window.requestAnimationFrame.bind(window);
	let last = 0;
	let pictures = 0;
	window.requestAnimationFrame = (draw) => nextFrame((time) => {
		const now = performance.now();
		if (last) {
			const step = Math.min((now - last) / 1000, LONGEST_STEP);
			watch.clock += step;
			watch.step += (step - watch.step) / 10;
		}
		last = now;
		draw(time);
		const canvas = document.getElementById('canvas');
		if (!canvas || !canvas.width) return;
		picture.drawImage(canvas, 0, 0, WIDTH, HEIGHT);
		findJet();
		if (++pictures % FURTHEST_EVERY === 0 && watch.clock > watch.quietUntil) findFurthest();
	});
}

// ---- Flying ------------------------------------------------------------------------
// Thumbs steer by degrees: full over `fullAt` units, never less than `least`, because the
// stick has a dead middle. When few pictures are drawn the jet goes far between two looks,
// so full steering starts further out. Keys are all or nothing, so they let go earlier.
const JET_SPEED = 9; // Player.SPEED
const THUMB = { closeEnough: 0.08, fullAt: 0.9, least: 0.15 };
const KEYS_CLOSE_ENOUGH = 0.28;

function steering(distance, iphone, step) {
	const side = Math.sign(distance);
	if (!iphone) return Math.abs(distance) < KEYS_CLOSE_ENOUGH ? 0 : side;
	if (Math.abs(distance) < THUMB.closeEnough) return 0;
	return Math.max(-1, Math.min(1, distance / Math.max(THUMB.fullAt, 2 * step * JET_SPEED) + side * THUMB.least));
}

// Reads the clock, the jet and the new RUN lines from the page, and sums up the current run.
function makePilot(game, iphone) {
	const lines = [];
	let clock = 0;
	let jet = null;
	let step = 0;
	const see = async () => {
		const seen = await game.page.evaluate(() => {
			const { clock: now, step: each, jet: at, lines: fresh } = window.__watch;
			window.__watch.lines = [];
			return { now, each, at, fresh };
		});
		clock = seen.now;
		jet = seen.at;
		step = seen.each;
		lines.push(...seen.fresh);
	};
	const thisRun = () => lines.slice(lines.map((line) => line.text).lastIndexOf('RUN start'));
	const since = (line) => (line ? clock - line.clock : 0);
	const summary = () => {
		const run = thisRun();
		const latest = (pattern) => run.filter((line) => pattern.test(line.text)).pop();
		const stage = latest(/^RUN stage=/);
		const phase = latest(/^RUN boss /);
		const end = latest(/^RUN (victory|over)/);
		return {
			stage: stage ? stage.text.slice(10) : 'GET READY',
			stageSeconds: since(stage),
			crystals: count(run, /^RUN crystal collected/),
			guards: count(run, /^RUN boss guard/),
			phase: phase ? phase.text.slice(9) : 'enter',
			sinceFan: since(latest(/^RUN boss fan/)),
			end: end ? end.text : null,
		};
	};
	const flyTo = (x, fire) => game.input.steer(jet === null ? 0 : steering(x - jet, iphone, step), fire);
	return { lines, see, thisRun, summary, flyTo };
}

async function flyMission(pilot, shot) {
	const end = Date.now() + MISSION_SECONDS * 1000;
	let pictured = '';
	while (Date.now() < end) {
		await pilot.see();
		const run = pilot.summary();
		if (run.end) return run.end;
		const route = ROUTES[run.stage];
		if (!route) throw new Error(`no route for the stage "${run.stage}": add one to ROUTES`);
		const { x, fire } = route(run.stageSeconds, run);
		await pilot.flyTo(x, fire);
		const scene = run.stage === 'BOSS' ? `boss-${run.phase}` : run.stage.toLowerCase().replace(/ /g, '-');
		if (scene !== pictured && run.stageSeconds > 1.9) {
			pictured = scene;
			await shot(scene);
		}
	}
	return 'no end';
}

function linesBetween(run, first, last) {
	const texts = run.map((line) => line.text);
	return run.slice(texts.indexOf(first), texts.indexOf(last));
}

async function main() {
	const options = readOptions(process.argv.slice(2), { gpu: false, shots: null, log: null });
	const game = await openGame(options, watchGame);
	const { page, input, problems } = game;
	const pilot = makePilot(game, options.iphone);
	const need = (ok, what) => { if (!ok) problems.push(what); };
	const shot = async (name) => {
		if (!options.shots) return;
		fs.mkdirSync(options.shots, { recursive: true });
		await page.screenshot({ path: path.join(options.shots, `${options.browser}${options.iphone ? '-iphone' : ''}-${name}.png`) });
	};
	const restart = async (from) => {
		await page.waitForTimeout(1000);
		const { started } = await restartRun(game);
		need(started, `no new run after ${from}`);
		await pilot.see();
	};
	const result = { url: game.url, browser: options.browser, input: input.name };
	await input.focus();

	// 1. To the victory.
	result.missions = [];
	let clean = false;
	while (!clean && result.missions.length < ATTEMPTS) {
		if (result.missions.length > 0) await restart('a mission');
		const end = await flyMission(pilot, shot);
		await input.release();
		const run = pilot.thisRun();
		const wave2 = linesBetween(run, 'RUN stage=WAVE 2', 'RUN stage=WAVE 2 CLEAR');
		const mission = {
			end,
			crystals: count(run, /^RUN crystal collected/),
			hits: count(run, /^RUN hit/),
			wave_2: { kills: count(wave2, /^RUN kill/), hits: count(wave2, /^RUN hit/) },
		};
		result.missions.push(mission);
		clean = /^RUN victory/.test(end) && mission.crystals === 2 && mission.wave_2.kills + mission.wave_2.hits === 0;
	}
	need(clean, `no victory with both crystals and wave 2 unarmed and unhurt in ${ATTEMPTS} missions`);
	await page.waitForTimeout(900);
	await shot('victory');

	// 2 and 3. Again from the panel: three kills, then unarmed to the end.
	await restart('the victory');
	const defeatBy = Date.now() + DEFEAT_SECONDS * 1000;
	let side = -1;
	for (let turn = 0; Date.now() < defeatBy && !pilot.summary().end; turn++) {
		const armed = count(pilot.thisRun(), /^RUN kill/) < 3;
		if (armed) await pilot.flyTo(pilot.summary().stageSeconds < 1.6 ? -2.5 : 2.5, true);
		else await input.steer(side, false);
		if (turn % 30 === 0) side = -side;
		await page.waitForTimeout(20);
		await pilot.see();
	}
	await input.release();
	result.defeat = pilot.summary().end;
	need(/^RUN over/.test(result.defeat || ''), 'the unarmed run did not end');
	await page.waitForTimeout(900);
	await shot('defeat');

	// 4. And again: the first kill of the new run.
	await restart('the game over');
	const from = game.events.length;
	const killed = waitFor(game.events, from, /^RUN kill/, 30000).catch(() => null);
	let first;
	killed.then((event) => { first = event ? event.text : 'none'; });
	while (first === undefined) {
		await pilot.see();
		await pilot.flyTo(-2.5, true);
	}
	await input.release();
	result.first_kill_after_restart = first;
	need(/^RUN kill score=10 /.test(first), `the first kill of a new run was: ${first}`);

	// 5. The sides.
	const furthest = await page.evaluate(() => window.__watch.furthest);
	result.furthest_drawn = Object.fromEntries(Object.entries(furthest).sort().map(([what, x]) => [what, Number(x.toFixed(2))]));
	for (const [what, x] of Object.entries(furthest)) {
		need(x <= FURTHEST_ALLOWED, `${what} drawn at ${x.toFixed(2)} of ${HALF_VIEW}, past the clear edge`);
	}

	if (options.log) fs.writeFileSync(options.log, `${pilot.lines.map((line) => `${line.clock.toFixed(2)} ${line.text}`).join('\n')}\n`);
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
