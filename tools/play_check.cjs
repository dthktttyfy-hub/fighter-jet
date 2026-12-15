#!/usr/bin/env node
// Plays a browser build the way a person does and checks the whole arcade loop:
// the waves, kills, lost lives, game over and restart. It needs no debug build: it
// reads the "RUN ..." lines the game prints (scripts/game.gd) and drives normal
// input only. The boss and the crystal are not reached here (the normal build has
// no shortcut to them, and a bot does not play 35 s of waves reliably); the
// self-test covers them in the engine and the debug browser build.
//
//   node tools/play_check.cjs build/web                       desktop: keyboard
//   node tools/play_check.cjs build/web --browser webkit --iphone   phone: two-thumb touch
//   node tools/play_check.cjs https://example.pages.dev --iphone     a published copy
//
// Options:
//   --browser chromium|webkit   webkit is the engine inside Safari (default chromium)
//   --iphone                    emulated iPhone 13 with a notch and home bar, played by touch
//   --shots DIR                 save pictures of the fight, the game-over panel and the restart
//   --headed                    show the browser window
//
// The plan:
//   1. Fire while sweeping left and right until 3 scouts are shot down (wave 1).
//   2. Stop firing and sweep, so the scouts take all 3 lives: game over.
//   3. Restart the normal way: Space (desktop) or a tap (phone), after the short lockout.
//   4. The new run goes back to "GET READY" and wave 1, and its first kill scores 10.
//   5. Keep fighting until wave 2 starts: waves advance in the real build.
//
// The waves are fixed, but the player and the browser's speed are not, so the
// timings vary from run to run. This is an emulation; it does not prove how the
// game feels on a real phone.
// Needs the playwright package and browsers, as for tools/web_check.cjs.
'use strict';

const http = require('http');
const fs = require('fs');
const path = require('path');
const playwright = require('playwright');

const TYPES = {
	'.html': 'text/html',
	'.js': 'text/javascript',
	'.wasm': 'application/wasm',
	'.gz': 'application/gzip',
	'.pck': 'application/octet-stream',
	'.png': 'image/png',
	'.json': 'application/json',
};
// Touch layout in view units (720 x 1280), from scripts/touch_joystick.gd and fire_button.gd.
const STICK = [136, 1144];
const STICK_REACH = 100;
const FIRE = [584, 1144];
const SWEEP_MS = 700;

function parseArgs(argv) {
	const options = { target: null, browser: 'chromium', iphone: false, shots: null, headed: false };
	for (let i = 0; i < argv.length; i++) {
		const arg = argv[i];
		if (arg === '--iphone') options.iphone = true;
		else if (arg === '--headed') options.headed = true;
		else if (arg === '--browser') options.browser = argv[++i];
		else if (arg === '--shots') options.shots = argv[++i];
		else if (!options.target) options.target = arg;
		else throw new Error(`Unknown option: ${arg}`);
	}
	if (!options.target) throw new Error('Give the build folder or https address, for example build/web');
	return options;
}

function serve(dir) {
	const root = path.resolve(dir);
	const server = http.createServer((request, response) => {
		const name = decodeURIComponent(new URL(request.url, 'http://x').pathname);
		const file = path.join(root, name === '/' ? 'index.html' : name);
		if (!file.startsWith(root) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
			response.writeHead(404);
			response.end('Not found');
			return;
		}
		response.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream' });
		fs.createReadStream(file).pipe(response);
	});
	return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

async function main() {
	const options = parseArgs(process.argv.slice(2));
	const remote = /^https?:\/\//.test(options.target);
	const server = remote ? null : await serve(options.target);
	const base = remote ? options.target.replace(/\/(index\.html)?$/, '') : `http://127.0.0.1:${server.address().port}`;
	const url = `${base}/index.html${options.iphone ? '?safe-area=47,0,34,0' : ''}`;

	const launch = { headless: !options.headed };
	if (options.browser === 'chromium') {
		launch.args = ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'];
	}
	const browser = await playwright[options.browser].launch(launch);
	const context = await browser.newContext(options.iphone
		? { ...playwright.devices['iPhone 13'], defaultBrowserType: undefined }
		: { viewport: { width: 450, height: 800 } });
	const page = await context.newPage();

	const events = [];
	const problems = [];
	const started = Date.now();
	page.on('console', (message) => {
		const text = message.text();
		if (text.startsWith('RUN ')) events.push({ at: (Date.now() - started) / 1000, text });
		if (message.type() === 'error' || /(^|[^A-Z])(ERROR|WARNING|SCRIPT ERROR):/.test(text)) problems.push(text);
	});
	page.on('pageerror', (error) => problems.push(`page error: ${error.message}`));
	page.on('requestfailed', (request) => problems.push(`failed to load ${request.url()}`));

	await page.goto(url);
	await page.waitForFunction(() => !document.getElementById('status'), null, { timeout: 120000 });
	await waitFor(events, 0, /^RUN start$/, 20000);

	const input = options.iphone ? touchInput(page) : keyboardInput(page);
	await input.focus();
	const result = { url, browser: options.browser, emulated_iphone: options.iphone ? 'iPhone 13' : false, input: input.name, steps: {} };
	const shot = async (name) => {
		if (!options.shots) return;
		fs.mkdirSync(options.shots, { recursive: true });
		await page.screenshot({ path: path.join(options.shots, `${options.browser}${options.iphone ? '-iphone' : ''}-${name}.png`) });
	};

	// 1. Shoot down three drones. A run that ends first just restarts and tries again.
	let from = events.length;
	for (let attempt = 0; ; attempt++) {
		const outcome = await fightUntil(page, input, events, from, (list) => count(list, /^RUN kill/) >= 3 || count(list, /^RUN over/) > 0, 60000);
		const kills = count(events.slice(from), /^RUN kill/);
		if (kills >= 3 || attempt >= 2) {
			result.steps.kills = { kills, lives_lost: count(events.slice(from), /^RUN hit/), seconds: outcome.seconds };
			if (kills < 3) problems.push(`only ${kills} kills before the runs ended`);
			break;
		}
		await waitFor(events, from, /^RUN over/, 1000);
		await page.waitForTimeout(1200);
		await restartRun(input, events);
		from = events.length;
	}
	await shot('fight');

	// 2. Fly unarmed from side to side until the scouts end the run.
	from = events.length;
	const flyStart = Date.now();
	for (let side = -1; !count(events.slice(from), /^RUN over/) && Date.now() - flyStart < 180000; side = -side) {
		await input.drift(side);
		await page.waitForTimeout(SWEEP_MS);
	}
	await input.idle();
	const over = await waitFor(events, from, /^RUN over/, 1000).catch(() => null);
	const hits = events.slice(from).filter((event) => /^RUN hit/.test(event.text)).map((event) => event.text);
	result.steps.game_over = { reached: Boolean(over), hits, line: over && over.text };
	if (!over) problems.push('the run did not end within 180 s');
	if (over && !hits.some((text) => /^RUN hit lives=0( |$)/.test(text))) problems.push('the run ended without losing the last life');

	// 3. Restart after the lockout, the way a player would.
	await page.waitForTimeout(1500);
	await shot('game-over');
	const restart = await restartRun(input, events);
	result.steps.restart = { how: input.restartName, restarted: Boolean(restart.started), presses: restart.presses };
	if (!restart.started) problems.push(`${restart.presses} presses of ${input.restartName} did not restart the run`);

	// 4. The new run starts from zero: back to wave 1, and its first kill scores 10.
	from = events.length;
	await fightUntil(page, input, events, from, (list) => count(list, /^RUN kill/) >= 1 || count(list, /^RUN over/) > 0, 60000);
	const firstKill = events.slice(from).find((event) => /^RUN kill/.test(event.text));
	result.steps.after_restart = { first_kill: firstKill ? firstKill.text : null };
	if (!firstKill || !/^RUN kill score=10 points=10 base=10 mult=1 chain=1$/.test(firstKill.text)) problems.push(`the first kill after restart was ${firstKill ? firstKill.text : 'missing'}`);
	const lastOver = events.map((event) => event.text).lastIndexOf(over ? over.text : 'RUN over');
	const stages = events.slice(lastOver + 1).map((event) => event.text).filter((text) => /^RUN stage=/.test(text));
	result.steps.after_restart.stages = stages.slice(0, 3);
	if (stages[0] !== 'RUN stage=GET READY') problems.push(`the restart did not return to GET READY (${stages[0]})`);
	if (!stages.includes('RUN stage=WAVE 1')) problems.push('the new run did not start wave 1');
	await shot('after-restart');

	// 5. Keep fighting: wave 1 ends and wave 2 begins. A lost run just starts over, up to 3 times.
	for (let attempt = 0; attempt < 3; attempt++) {
		from = events.length;
		await fightUntil(page, input, events, from, (list) => count(list, /^RUN stage=WAVE 2$/) > 0 || count(list, /^RUN over/) > 0, 120000);
		if (count(events.slice(from), /^RUN stage=WAVE 2$/) > 0) break;
		await waitFor(events, from, /^RUN over/, 1000).catch(() => null);
		await page.waitForTimeout(1200);
		await restartRun(input, events);
	}
	const stageLines = events.map((event) => event.text).filter((text) => /^RUN stage=/.test(text));
	result.steps.waves = { reached_wave_2: stageLines.includes('RUN stage=WAVE 2'), stage_lines: stageLines.slice(-8) };
	if (!stageLines.includes('RUN stage=WAVE 2')) problems.push('wave 2 never started');
	await shot('wave-2');
	await input.idle();

	result.events = events.length;
	result.scroll = await page.evaluate(() => [window.scrollX, window.scrollY, window.visualViewport ? window.visualViewport.scale : 1]);
	if (result.scroll[0] !== 0 || result.scroll[1] !== 0 || result.scroll[2] !== 1) problems.push('the page scrolled or zoomed');
	result.problems = problems;
	result.pass = problems.length === 0;
	console.log(JSON.stringify(result, null, 2));
	await browser.close();
	if (server) server.close();
	process.exit(problems.length ? 1 : 0);
}

// Restart from the game-over panel the way a player would: press, and press again if the
// run has not started. The 0.7 s lockout counts game time, and a browser without a graphics
// card can run the game at a third of real speed right after game over (all drones on screen),
// so one press at a fixed moment can still come too early there. Four presses cover about 7 s.
async function restartRun(input, events, limit = 4) {
	for (let presses = 1; presses <= limit; presses++) {
		const from = events.length;
		await input.restart();
		const started = await waitFor(events, from, /^RUN start$/, 1500).catch(() => null);
		if (started) return { started, presses };
	}
	return { started: null, presses: limit };
}

// Fire while sweeping from side to side until `done` is true for the events since `from`.
async function fightUntil(page, input, events, from, done, timeout) {
	const start = Date.now();
	let side = -1;
	while (!done(events.slice(from)) && Date.now() - start < timeout) {
		await input.fight(side);
		side = -side;
		await page.waitForTimeout(SWEEP_MS);
	}
	await input.idle();
	return { seconds: (Date.now() - start) / 1000 };
}

function keyboardInput(page) {
	let held = [];
	const hold = async (keys) => {
		for (const key of held) if (!keys.includes(key)) await page.keyboard.up(key);
		for (const key of keys) if (!held.includes(key)) await page.keyboard.down(key);
		held = keys;
	};
	return {
		name: 'keyboard: arrows to steer, Space to fire',
		restartName: 'Space (fire)',
		focus: () => page.locator('#canvas').click({ position: { x: 5, y: 5 } }),
		fight: (side) => hold(['Space', side < 0 ? 'ArrowLeft' : 'ArrowRight']),
		idle: () => hold([]),
		drift: (side) => hold([side < 0 ? 'ArrowLeft' : 'ArrowRight']),
		restart: async () => {
			await hold([]);
			await page.keyboard.down('Space');
			await page.waitForTimeout(150);
			await page.keyboard.up('Space');
		},
	};
}

// Real touch events on the game canvas. This WebKit has no Touch constructor, so the
// page builds plain events that carry the same touch lists a phone sends.
function touchInput(page) {
	const place = async (fingers) => page.evaluate(({ fingers }) => {
		const canvas = document.getElementById('canvas');
		const box = canvas.getBoundingClientRect();
		const held = window.__fingers || {};
		const toTouch = (id, [vx, vy]) => {
			const x = box.left + (vx / 720) * box.width;
			const y = box.top + (vy / 1280) * box.height;
			return { identifier: Number(id), target: canvas, clientX: x, clientY: y, pageX: x, pageY: y, screenX: x, screenY: y };
		};
		const next = {};
		for (const [id, at] of Object.entries(fingers)) next[id] = toTouch(id, at);
		// `current` is what the screen holds after each event, as a phone reports it.
		const current = { ...held };
		const send = (kind, changed) => {
			if (!changed.length) return;
			const touches = Object.values(current);
			const event = new Event(kind, { bubbles: true, cancelable: true });
			const list = (items) => Object.assign(items.slice(), { item: (i) => items[i] });
			Object.defineProperty(event, 'touches', { value: list(touches) });
			Object.defineProperty(event, 'targetTouches', { value: list(touches) });
			Object.defineProperty(event, 'changedTouches', { value: list(changed) });
			canvas.dispatchEvent(event);
		};
		for (const id of Object.keys(held).filter((key) => !next[key])) {
			delete current[id];
			send('touchend', [held[id]]);
		}
		for (const id of Object.keys(next).filter((key) => !held[key])) {
			current[id] = next[id];
			send('touchstart', [next[id]]);
		}
		const moved = Object.keys(next).filter((id) => held[id]
			&& (held[id].clientX !== next[id].clientX || held[id].clientY !== next[id].clientY));
		for (const id of moved) current[id] = next[id];
		send('touchmove', moved.map((id) => next[id]));
		window.__fingers = next;
	}, { fingers });
	let tap = 10;
	return {
		name: 'touch: left thumb on the stick, right thumb on FIRE, at the same time',
		restartName: 'a tap on the screen',
		focus: async () => {},
		fight: (side) => place({ 1: [STICK[0] + side * STICK_REACH, STICK[1]], 2: FIRE }),
		idle: () => place({}),
		drift: (side) => place({ 1: [STICK[0] + side * STICK_REACH, STICK[1]] }),
		restart: async () => {
			await place({});
			tap += 1;
			await place({ [tap]: [360, 640] });
			await page.waitForTimeout(150);
			await place({});
		},
	};
}

function count(list, pattern) {
	return list.filter((event) => pattern.test(event.text)).length;
}

function waitFor(events, from, pattern, timeout) {
	const end = Date.now() + timeout;
	return new Promise((resolve, reject) => {
		(function look() {
			const found = events.slice(from).find((event) => pattern.test(event.text));
			if (found) resolve(found);
			else if (Date.now() > end) reject(new Error(`Timed out waiting for ${pattern}`));
			else setTimeout(look, 100);
		}());
	});
}

// tools/sound_check.cjs reuses the server and the two kinds of input.
module.exports = { serve, keyboardInput, touchInput, STICK, FIRE };

if (require.main === module) {
	main().catch((error) => {
		console.error(error);
		process.exit(1);
	});
}
