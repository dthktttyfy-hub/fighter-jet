#!/usr/bin/env node
// Flies a browser build the way a person does: all of level 1 with its boss, the hangar,
// level 2 in a better jet, game over and restart. Normal key or touch events only; it
// reads the drawn picture to see the jet and the "RUN ..." lines the game prints.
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
//   --log FILE                  save the RUN lines with the game clock;
//                               "python tools/run_total.py --any FILE" replays them
//   --headed                    show the browser window
//
// The plan:
//   0. Write a save with SAVED credits into the empty browser storage and load the page.
//   1. Fly level 1 along ROUTES below, up to ATTEMPTS times, until its boss is down. The
//      run that counts must collect both crystals and fly wave 2 unarmed without a hit.
//   2. In the hangar the balance must be the save plus what the runs so far paid in. Try HOMING (refused
//      without the rack), the Raptor, ENGINE and REPAIR in this order with the normal input:
//      each is sold only when the balance covers it, for its price. Equip the Raptor; take
//      off. Level 2 must start with that jet, that engine and those lives.
//   3. In level 2, wave 2, roll through a ship of the first row without a hit, and wait
//      for the same ship of the second row without a roll: that one must hit.
//   4. Fly on unarmed until the last life is lost: the run is paid in. Start again from the
//      game-over panel: level 1, the Raptor without the gear, and a first kill that pays 10.
//   5. Load the page again: the same plane and balance (the run that was cut off is not
//      paid). In the hangar visit change to the Nighthawk, load again, and change back to
//      the Raptor without paying for it again.
//   6. Through all of it: no ship and no Diver ring drawn against a side of the picture.
// Each browser starts with empty storage, so other saves never leak in.
// The levels after that and the victory panel are flown by the self-test (check_levels.gd).
//
// It needs a computer that draws the game at 12 pictures a second or more, so it is not
// one of GitHub's checks: run it before merging a change to the mission, the enemies, the
// jet or the boss. When a wave changes, its route below must change with it.
// Needs playwright, see docs/WEB.md.
'use strict';

const fs = require('fs');
const path = require('path');
const { readOptions, openGame, restartRun, leaveHangar, visitHangar, reloadGame, seedSave, count, waitFor } = require('./browser_play.cjs');

const ATTEMPTS = 3;
// Credits saved from earlier runs: this pilot flies wave 2 unarmed for the roll check and
// earns about 1000 CR in level 1, less than a Raptor; the save makes up the difference.
const SAVED = 1000;
// The documented prices (docs/LEVELS.md), written out on purpose, and plane speeds.
const PRICES = { homing: 650, raptor: 1200, engine: 400, repair: 600 };
const SPEED = { nighthawk: 9.0, raptor: 10.35 };
const ENGINE = 1.1;
const LEVEL_SECONDS = 150;
const DEFEAT_SECONDS = 120;
// The view is 11.25 world units wide (scripts/playfield.gd); ships keep 0.1 clear of a side.
const HALF_VIEW = 5.625;
const FURTHEST_ALLOWED = HALF_VIEW - 0.1 + 0.04; // half a pixel of the picture that is read

// ---- Where to fly ------------------------------------------------------------------
// For each level one function per stage (the text the game reports): from `t`, the game
// seconds since the stage began, and the run so far, to where the jet should be (`x`, world
// units from the middle), whether to hold fire and whether to roll now. The formations and
// their times are Levels.LEVELS in scripts/levels.gd.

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

const LEVEL_1 = {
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

// Level 2 up to its second wave. There the jet sits right under slot 2 of the first two
// rows, 1.5 left of the middle. A ship falls 7.56 units a second (Scout.SPEED x the pace) from
// 11 to the jet at -6, so it arrives 2.25 s after its row appears; a roll lasts 0.5 s.
const SHIP_X = -1.5;
const SHIP_ARRIVES = 2.25;
const ROLL_AT = SHIP_ARRIVES - 0.25;
const SECOND_ROW = 2.8;
const LEVEL_2 = {
	'GET READY': () => ({ x: 2.25, fire: true }),
	'WAVE 1': (t) => ({ x: t < 1.8 ? 2.25 : t < 3.3 ? -2.25 : 0, fire: true }),
	'WAVE 1 CLEAR': () => ({ x: SHIP_X, fire: false }),
	'WAVE 2': (t) => ({
		x: SHIP_X + (t < SECOND_ROW ? -sway(t) : sway(t - SECOND_ROW)),
		fire: false,
		roll: t >= ROLL_AT && t < SHIP_ARRIVES,
	}),
};
const ROUTES = { 1: LEVEL_1, 2: LEVEL_2 };

// ---- Seeing ------------------------------------------------------------------------
// Runs in the page before the game. After every drawn picture it copies the canvas to a
// small one and reads it:
//   jet       the middle of the jet-wide strip with the most grey, in the band where the
//             jet flies; ships that pass through the band have some grey parts too
//   furthest  the outermost dark purple (scout, boss) and red (Diver, its ring, also the
//             glow of the jet's engines) pixel so far, in each stage; every third picture
// It also keeps the game's own clock (the engine never advances more than 8 ticks for one
// picture) and stamps each RUN line with it, so a slow computer flies the same route.
function watchGame() {
	const WIDTH = 360;
	const HEIGHT = 640;
	const JET_TOP = 472;
	const JET_BOTTOM = 560;
	const JET_WIDTH = 52; // 1.6 world units
	const BOSS_BOTTOM = 230;
	const VIEW = 11.25;
	const LONGEST_STEP = 8 / 60;
	const FURTHEST_EVERY = 3;
	const watch = { clock: 0, step: 0, jet: null, lines: [], level: '1', stage: '', quietUntil: 0, furthest: {} };
	window.__watch = watch;

	const log = console.log.bind(console);
	console.log = (...args) => {
		const text = String(args[0]);
		if (text.startsWith('RUN ')) {
			watch.lines.push({ clock: watch.clock, text });
			if (text.startsWith('RUN level=')) watch.level = text.slice(10).split(' ')[0];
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
		const grey = new Array(WIDTH).fill(0);
		for (let i = 0; i < pixels.length; i += 4) {
			const brightest = Math.max(pixels[i], pixels[i + 1], pixels[i + 2]);
			const darkest = Math.min(pixels[i], pixels[i + 1], pixels[i + 2]);
			if (brightest < 130 && brightest - darkest < 22) grey[(i / 4) % WIDTH]++;
		}
		let start = 0;
		let found = grey.slice(0, JET_WIDTH).reduce((sum, each) => sum + each, 0);
		for (let x = 1, here = found; x + JET_WIDTH <= WIDTH; x++) {
			here += grey[x + JET_WIDTH - 1] - grey[x - 1];
			if (here > found) [start, found] = [x, here];
		}
		let sum = 0;
		for (let x = start; x < start + JET_WIDTH; x++) sum += x * grey[x];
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
			const key = `level ${watch.level} ${watch.stage || 'GET READY'} ${what}`;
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
// Thumbs steer by degrees, as a share of full speed: full over `fullAt` units, never less
// than `least`. When few pictures are drawn the jet goes far between two looks, so full
// steering starts further out (`ahead` times the distance flown in one step). Keys are all
// or nothing, so they let go earlier.
const THUMB = { closeEnough: 0.08, fullAt: 0.39, ahead: 0.86, least: 0.1 };
const KEYS_CLOSE_ENOUGH = 0.28;

function steering(distance, iphone, step, speed) {
	const side = Math.sign(distance);
	if (!iphone) return Math.abs(distance) < KEYS_CLOSE_ENOUGH ? 0 : side;
	if (Math.abs(distance) < THUMB.closeEnough) return 0;
	return Math.max(-1, Math.min(1, distance / Math.max(THUMB.fullAt, THUMB.ahead * step * speed) + side * THUMB.least));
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
		const level = latest(/^RUN level=/);
		const stage = latest(/^RUN stage=/);
		const phase = latest(/^RUN boss /);
		const end = latest(/^RUN (level_clear|victory|over)/);
		return {
			level: level ? Number(/level=(\d+)/.exec(level.text)[1]) : 1,
			speed: level ? Number(/speed=([\d.]+)/.exec(level.text)[1]) : 9,
			stage: stage ? stage.text.slice(10) : 'GET READY',
			stageSeconds: since(stage),
			crystals: count(run, /^RUN crystal collected/),
			guards: count(run, /^RUN boss guard/),
			phase: phase ? phase.text.slice(9) : 'enter',
			sinceFan: since(latest(/^RUN boss fan/)),
			// How the fighting ended, unless the next level has begun since.
			end: end && run.indexOf(end) > run.indexOf(level) ? end.text : null,
		};
	};
	const flyTo = (x, fire) => game.input.steer(jet === null ? 0 : steering(x - jet, iphone, step, summary().speed), fire);
	return { lines, see, thisRun, summary, flyTo };
}

// Flies the level along its routes until it is cleared, the run is over or `done(run)`.
async function flyLevel(pilot, input, shot, done = () => false) {
	const end = Date.now() + LEVEL_SECONDS * 1000;
	let pictured = '';
	let rolled = false;
	// A picture takes half a second. The thumb lets the stick go first: a tilted stick would
	// carry the jet up to 3.5 units in that time, into the next ship.
	const takePicture = async (name, fire) => {
		await input.steer(0, fire);
		await shot(name);
	};
	while (Date.now() < end) {
		await pilot.see();
		const run = pilot.summary();
		if (run.end) return run.end;
		if (done(run)) return 'done';
		const route = ROUTES[run.level][run.stage];
		if (!route) throw new Error(`no route for level ${run.level}, stage "${run.stage}": add one to ROUTES`);
		const { x, fire, roll = false } = route(run.stageSeconds, run);
		await pilot.flyTo(x, fire);
		if (roll && !rolled) {
			await input.roll();
			await takePicture('roll', fire);
		}
		rolled = roll;
		const stage = run.stage === 'BOSS' ? `boss-${run.phase}` : run.stage.toLowerCase().replace(/ /g, '-');
		const scene = run.level === 1 ? stage : `level-${run.level}-${stage}`;
		if (scene !== pictured && run.stageSeconds > (run.level === 1 ? 1.9 : 1.0)) {
			pictured = scene;
			await takePicture(scene, fire);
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
	await seedSave(game, { version: 1, cr: SAVED, owned: ['nighthawk'], selected: 'nighthawk', best_level: 0 });
	await input.focus();

	// Flies unarmed from side to side until the last life is lost.
	const lose = async () => {
		const by = Date.now() + DEFEAT_SECONDS * 1000;
		let side = -1;
		for (let turn = 0; Date.now() < by; turn++) {
			await pilot.see();
			const { end } = pilot.summary();
			if (/^RUN level_clear/.test(end || '')) await leaveHangar(game);
			else if (end) break;
			await input.steer(side, false);
			if (turn % 30 === 0) side = -side;
			await page.waitForTimeout(20);
		}
		await input.release();
		return pilot.summary().end;
	};

	// 1. Level 1 and its boss.
	result.missions = [];
	let clean = false;
	while (!clean && result.missions.length < ATTEMPTS) {
		if (result.missions.length > 0) {
			await lose();
			await restart('a mission');
		}
		const end = await flyLevel(pilot, input, shot);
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
		clean = /^RUN level_clear/.test(end) && mission.crystals === 2 && mission.wave_2.kills + mission.wave_2.hits === 0;
	}
	need(clean, `level 1 not cleared with both crystals and wave 2 unarmed and unhurt in ${ATTEMPTS} missions`);

	// 2. The hangar, and level 2 in the jet that left it.
	let balance = null;
	let plane = 'nighthawk';
	if (clean) {
		await waitFor(game.events, 0, /^RUN hangar/, 20000);
		await page.waitForTimeout(500);
		await shot('hangar');
		const texts = game.events.map((event) => event.text);
		const number = (pattern, text) => Number(pattern.exec(text || '')[1]);
		const lost = texts.filter((text) => /^RUN over/.test(text)).reduce((sum, text) => sum + number(/score=(\d+)/, text), 0);
		const paid = number(/score=(\d+)/, texts.findLast((text) => /^RUN level_clear/.test(text)));
		let lives = 3 - count(pilot.thisRun(), /^RUN hit/);
		const shop = await leaveHangar(game, { buy: ['homing', 'raptor', 'engine', 'repair'], plane: 'raptor' });
		await pilot.see();
		result.hangar = shop;
		balance = number(/cr=(\d+)/, shop.hangar);
		need(balance === SAVED + lost + paid, `the hangar opened with ${balance} CR, not the ${SAVED} saved + ${lost} + ${paid} paid in`);
		const sold = (id) => shop.bought.find((line) => line.startsWith(`RUN buy item=${id} `));
		need(!sold('homing') && shop.refused.includes('homing'), 'HOMING was sold without the rack');
		for (const id of ['raptor', 'engine', 'repair']) {
			const line = sold(id);
			const affordable = balance >= PRICES[id] && (id !== 'repair' || lives < 5);
			need(Boolean(line) === affordable, `${id} ${line ? 'sold' : 'refused'} with ${balance} CR`);
			if (!line) continue;
			balance -= PRICES[id];
			if (id === 'repair') lives++;
			need(line === `RUN buy item=${id} cost=${PRICES[id]} cr=${balance} lives=${lives}`, `the sale was: ${line}`);
		}
		need(sold('raptor'), `level 1 paid too little for the Raptor (${balance} CR left)`);
		if (sold('raptor')) {
			plane = 'raptor';
			need(shop.plane === 'RUN plane raptor', `equipping the Raptor said: ${shop.plane}`);
		}
		const speed = SPEED[plane] * (sold('engine') ? ENGINE : 1);
		result.level_2 = shop.next;
		need(new RegExp(`^RUN level=2 plane=${plane} speed=[\\d.]+ .* guns=2 `).test(shop.next || '')
			&& Math.abs(number(/speed=([\d.]+)/, shop.next) - speed) < 0.006, `level 2 began with: ${shop.next}`);

		// 3. The same ship twice: rolled through, then not.
		const end = await flyLevel(pilot, input, shot, (run) => run.stage === 'WAVE 2' && run.stageSeconds > SECOND_ROW + SHIP_ARRIVES + 0.4);
		const wave = pilot.thisRun();
		const start = wave.findLast((line) => line.text === 'RUN stage=WAVE 2');
		const at = (pattern) => wave.filter((line) => start && line.clock > start.clock && pattern.test(line.text)).map((line) => Number((line.clock - start.clock).toFixed(2)));
		result.roll = { end, rolls_at: at(/^RUN roll/), hits_at: at(/^RUN hit/) };
		need(result.roll.rolls_at.length === 1, `rolls in wave 2: ${result.roll.rolls_at}`);
		need(result.roll.hits_at.length === 1 && result.roll.hits_at[0] > SECOND_ROW, `hit at ${result.roll.hits_at}, not only by the ship without a roll`);
	}

	// 4. To the game over, and the first kill of the new run.
	result.defeat = await lose();
	need(/^RUN over/.test(result.defeat || ''), 'the unarmed run did not end');
	if (balance !== null) {
		const earned = Number((/score=(\d+)/.exec(result.defeat || '') || [0, 0])[1]);
		const paid = Number(/score=(\d+)/.exec(game.events.map((event) => event.text).findLast((text) => /^RUN level_clear/.test(text)))[1]);
		balance += earned - paid;
	}
	await page.waitForTimeout(900);
	await shot('defeat');
	await restart('the game over');
	const again = pilot.thisRun().find((line) => /^RUN level=/.test(line.text));
	need(new RegExp(`^RUN level=1 plane=${plane} speed=${SPEED[plane].toFixed(2)} .* guns=2 `).test(again ? again.text : ''),
		`the new run began with: ${again && again.text}`);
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

	// 5. The save, after loading the page again.
	if (balance !== null) {
		result.reload = [];
		for (const next of plane === 'raptor' ? ['nighthawk', 'raptor'] : ['nighthawk']) {
			const at = await reloadGame(game);
			const began = (await waitFor(game.events, at, /^RUN level=/, 5000).catch(() => null));
			need(new RegExp(`^RUN level=1 plane=${plane} `).test(began ? began.text : ''), `after loading again the run began with: ${began && began.text}`);
			await input.focus();
			const open = await visitHangar(game, 'start');
			need(open === `RUN hangar level=1 cr=${balance} visit=1`, `after loading again the hangar said: ${open} (expected ${balance} CR)`);
			if (!open) break;
			await shot(`visit-${next}`);
			const shop = await leaveHangar(game, { plane: next });
			result.reload.push({ began: began && began.text, hangar: open, ...shop });
			need(shop.bought.length === 0 && (next === plane ? !shop.plane : shop.plane === `RUN plane ${next}`),
				`changing to the ${next}: ${JSON.stringify(shop)}`);
			need(new RegExp(`^RUN level=1 plane=${next} `).test(shop.next || ''), `flying from the visit began: ${shop.next}`);
			plane = next;
		}
	}

	// 6. The sides.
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
