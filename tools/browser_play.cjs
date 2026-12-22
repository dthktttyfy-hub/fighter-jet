// What the browser checks share: a local web server, one way to open the game, and a
// keyboard and a pair of thumbs that press it the way a player does. Not a check itself:
// web_check, play_check, mission_check, touch_check and sound_check use it.
//
// Needs the playwright package and its browsers, see docs/WEB.md.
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
// Touch layout in view units (720 x 1280), from scripts/touch_joystick.gd, fire_button.gd,
// roll_button.gd and mute_button.gd.
const STICK = [136, 1144];
const STICK_REACH = 100;
// How the stick turns a slide into speed (scripts/touch_joystick.gd): full speed a travel
// from where the thumb landed, nothing inside the deadzone, a gentle curve between.
const STICK_TRAVEL = 64;
const STICK_DEADZONE = 0.12;
const STICK_CURVE = 0.5;
const FIRE = [584, 1144];
const ROLL = [616, 956];
const MUTE = [640, 148];
// The Resume button on the pause screen, in the game's view.
const RESUME = [360, 756];
const MIDDLE = [360, 640];
// The hangar, as scripts/hangar.gd lays it out: the middle of every item it can show. Gear
// (scripts/catalog.gd) and planes (scripts/planes.gd) fill two columns in their order there.
const GEAR = ['engine', 'handling', 'cannon', 'rapid', 'rack', 'homing', 'shield', 'magnet', 'repair'];
const PLANES = ['nighthawk', 'raptor', 'spirit', 'sr71', 'kestrel'];
const HANGAR = {
	tab_gear: [192.5, 582],
	tab_planes: [527.5, 582],
	page_on: [603, 898],
	action: [232, 1172],
	take_off: [567, 1172],
	...Object.fromEntries(GEAR.map((id, i) => [id, [192.5 + (i % 2) * 335, 684 + Math.floor(i / 2) * 96]])),
	...Object.fromEntries(PLANES.map((id, i) => [id, [192.5 + (i % 2) * 335, 690 + Math.floor((i % 4) / 2) * 108]])),
};
// Where the button into the hangar is at the start of a run and on the end panels
// (scripts/hangar_button.gd).
const HANGAR_BUTTON = { start: [360, 608], end: [360, 964] };
// The hangar ignores presses on its two big buttons for a moment after it opens and after
// a purchase (Hangar.OPEN_LOCK and PRESS_LOCK, in game time); these waits are longer.
const OPEN_WAIT_MS = 1500;
const BUY_WAIT_MS = 700;
// Which finger is which: one for the stick, one for FIRE, one for everything else.
const STICK_FINGER = 1;
const FIRE_FINGER = 2;
const SPARE_FINGER = 3;

// Reads a command line: one build folder or https address, then options. An option whose
// default is true or false is a switch; any other takes the next word as its value.
function readOptions(argv, defaults = {}) {
	const options = { target: null, browser: 'chromium', iphone: false, headed: false, ...defaults };
	for (let i = 0; i < argv.length; i++) {
		const name = argv[i].replace(/^--/, '');
		if (name === argv[i] && !options.target) options.target = argv[i];
		else if (name === argv[i] || name === 'target' || !(name in options)) throw new Error(`Unknown option: ${argv[i]}`);
		else options[name] = typeof options[name] === 'boolean' ? true : argv[++i];
	}
	if (!options.target) throw new Error('Give the build folder or https address, for example build/web');
	return options;
}

// A plain static server, like the one a web host provides. It does not compress anything.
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

// Chromium draws with a software renderer, as on GitHub's computers, unless `gpu` asks for
// the real graphics card (needed to play at full speed or to time frames).
function launchOptions({ browser, headed, gpu }) {
	const launch = { headless: !headed };
	if (browser !== 'chromium') return launch;
	launch.args = ['--ignore-gpu-blocklist'];
	if (!gpu) launch.args.push('--use-angle=swiftshader', '--enable-unsafe-swiftshader');
	else launch.args.push('--enable-gpu', ...(process.platform === 'win32' ? ['--use-angle=d3d11'] : []));
	return launch;
}

// Opens the build in `target` (a folder or an https address) and waits until the first run
// has started. `before` is an optional function that runs in the page before the game.
// `query` adds page options, such as 'stick-probe'.
// `events` fills with the "RUN ..." lines the game prints, `problems` with every error.
async function openGame({ target, browser = 'chromium', iphone = false, headed = false, gpu = false, query = [] }, before) {
	const remote = /^https?:\/\//.test(target);
	const server = remote ? null : await serve(target);
	const base = remote ? target.replace(/\/(index\.html)?$/, '') : `http://127.0.0.1:${server.address().port}`;
	const options = [...(iphone ? ['safe-area=47,0,34,0'] : []), ...query];
	const url = `${base}/index.html${options.length ? `?${options.join('&')}` : ''}`;
	const engine = await playwright[browser].launch(launchOptions({ browser, headed, gpu }));
	const context = await engine.newContext(iphone
		? { ...playwright.devices['iPhone 13'], defaultBrowserType: undefined }
		: { viewport: { width: 450, height: 800 } });
	if (before) await context.addInitScript(before);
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
	const input = iphone ? touchInput(page) : keyboardInput(page, () => inHangar({ events }));
	const close = async () => {
		await engine.close();
		if (server) server.close();
	};
	return { page, input, events, problems, url, close };
}

// Both inputs steer with a number from -1 (left) to 1 (right), the share of full speed.
// The keyboard knows only left, straight and right.
function keyboardInput(page, afterLevel) {
	let held = [];
	const hold = async (keys) => {
		for (const key of held) if (!keys.includes(key)) await page.keyboard.up(key);
		for (const key of keys) if (!held.includes(key)) await page.keyboard.down(key);
		held = keys;
	};
	const steering = (direction) => {
		if (Math.abs(direction) < 0.2) return [];
		return [direction < 0 ? 'ArrowLeft' : 'ArrowRight'];
	};
	return {
		name: 'keyboard: arrows to steer, Space to fire, E to roll, M to mute',
		restartName: 'Space (fire)',
		focus: () => page.locator('#canvas').click({ position: { x: 5, y: 5 } }),
		steer: (direction, fire) => hold([...(fire ? ['Space'] : []), ...steering(direction)]),
		release: () => hold([]),
		roll: () => page.keyboard.press('KeyE', { delay: 60 }),
		// The cursor goes up to the tabs, opens the one the item is on, goes down to the
		// item's row and across to it, and chooses it, which moves the cursor to the button.
		choose: async (id) => {
			const list = PLANES.includes(id) ? PLANES : GEAR;
			// Planes past the fourth are on the next page, behind MORE > under the tiles.
			const paged = list === PLANES && list.indexOf(id) >= 4;
			const index = paged ? list.indexOf(id) - 4 : list.indexOf(id);
			// The tab row starts with RECEIPT (#67), then GEAR (after a level only), then PLANES.
			const tab = list === PLANES && afterLevel() ? 2 : 1;
			await keys(page, [
				// After a level the next boss's card is the top row, above the tabs (#61).
				...Array(9).fill('ArrowUp'), ...(afterLevel() ? ['ArrowDown'] : []),
				...Array(3).fill('ArrowLeft'), ...Array(tab).fill('ArrowRight'), 'Space',
				// Down past both rows of tiles to MORE >, press it, and back up to the tabs.
				...(paged ? ['ArrowDown', 'ArrowDown', 'ArrowDown', 'ArrowRight', 'Space', 'ArrowUp', 'ArrowUp'] : []),
				...Array(Math.floor(index / 2) + (paged ? 0 : 1)).fill('ArrowDown'), 'ArrowLeft', ...Array(index % 2).fill('ArrowRight'), 'Space',
			]);
		},
		// The bottom row: the button that buys or equips, or CONTINUE (FLY on a visit).
		press: (id) => keys(page, [...Array(9).fill('ArrowDown'), id === 'action' ? 'ArrowLeft' : 'ArrowRight', 'Space']),
		visit: () => page.keyboard.press('KeyH', { delay: 60 }),
		mute: () => page.keyboard.press('KeyM'),
		resume: () => page.keyboard.press('Enter', { delay: 60 }),
		restart: async () => {
			await hold([]);
			await page.keyboard.down('Space');
			await page.waitForTimeout(150);
			await page.keyboard.up('Space');
		},
	};
}

// How far from where the thumb landed, in parts of the travel, the thumb slides for
// `share` of full speed: the stick's curve backwards.
function stickReach(share) {
	if (share <= 0) return 0;
	const c = STICK_CURVE;
	const past = c === 0 ? share : (-(1 - c) + Math.sqrt((1 - c) ** 2 + 4 * c * share)) / (2 * c);
	return STICK_DEADZONE + Math.min(1, past) * (1 - STICK_DEADZONE);
}

// Real touch events on the game canvas. This WebKit has no Touch constructor, so the
// page builds plain events that carry the same touch lists a phone sends.
// `place` sets which fingers are down, by number, and where.
// `steer` steers like a thumb: it lands on the stick, which takes that spot as its middle,
// slides from there, and lifts to fly straight. It never slides past the travel, so the
// middle stays where it landed.
function touchInput(page) {
	let held = {};
	let landed = null;
	const send = (fingers) => page.evaluate(({ fingers }) => {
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
	const place = (fingers) => {
		if (!fingers[STICK_FINGER]) landed = null;
		held = fingers;
		return send(fingers);
	};
	const steer = async (direction, fire) => {
		const fingers = fire ? { [FIRE_FINGER]: FIRE } : {};
		const share = Math.min(1, Math.abs(direction));
		if (share === 0) return place(fingers);
		if (!landed) {
			landed = held[STICK_FINGER] || STICK;
			await place({ ...fingers, [STICK_FINGER]: landed });
		}
		const x = landed[0] + Math.sign(direction) * stickReach(share) * STICK_TRAVEL;
		const at = landed;
		await place({ ...fingers, [STICK_FINGER]: [x, at[1]] });
		landed = at;
	};
	const tap = async (at, ms = 150) => {
		const resting = held;
		await place({ ...resting, [SPARE_FINGER]: at });
		await page.waitForTimeout(ms);
		await place(resting);
	};
	return {
		name: 'touch: left thumb on the stick, right thumb on FIRE, at the same time',
		restartName: 'a tap on the screen',
		focus: async () => {},
		place,
		steer,
		release: () => place({}),
		roll: () => tap(ROLL, 60),
		choose: async (id) => {
			await tap(HANGAR[PLANES.includes(id) ? 'tab_planes' : 'tab_gear']);
			await page.waitForTimeout(150);
			// Planes past the fourth are on the next page; the equipped one is on the first.
			if (PLANES.indexOf(id) >= 4) {
				await tap(HANGAR.page_on);
				await page.waitForTimeout(450);
			}
			await tap(HANGAR[id]);
		},
		press: (id) => tap(HANGAR[id]),
		visit: (where) => tap(HANGAR_BUTTON[where]),
		mute: () => tap(MUTE),
		resume: () => tap(RESUME),
		restart: async () => {
			await place({});
			await tap(MIDDLE);
		},
	};
}

// Restart from a final panel the way a player would: press, and press again if the run has
// not started. The 0.7 s lockout counts game time, and a browser without a graphics card can
// run the game at a third of real speed right after game over (every ship on screen), so one
// press at a fixed moment can still come too early there. Four presses cover about 7 s.
async function restartRun({ input, events }, limit = 4) {
	for (let presses = 1; presses <= limit; presses++) {
		const from = events.length;
		await input.restart();
		const started = await waitFor(events, from, /^RUN start$/, 1500).catch(() => null);
		if (started) return { started, presses };
	}
	return { started: null, presses: limit };
}

// After an interruption paused the flight since event `from` (#62): press Resume and wait for
// the three beats to end. False when nothing paused, such as when the run had just ended.
async function resumePaused({ input, events }, from) {
	const paused = await waitFor(events, from, /^RUN pause$/, 3000).catch(() => null);
	if (!paused) return false;
	await input.resume();
	await waitFor(events, from, /^RUN resume$/, 15000);
	return true;
}

// Whether a level is won and the next one has not begun.
function inHangar({ events }) {
	const last = (pattern) => events.findLastIndex((event) => pattern.test(event.text));
	return last(/^RUN level=/) < last(/^RUN level_clear/);
}

// Presses keys one by one, the way a person does.
async function keys(page, list) {
	for (const key of list) {
		await page.keyboard.press(key, { delay: 70 });
		await page.waitForTimeout(70);
	}
}

// Goes through the hangar with the normal input: waits until it opens, tries to buy each
// item of `buy` in this order (gear or planes; one it may not buy is passed over), equips
// `plane` when one is given (buying it first if needed) and leaves. Returns the game's lines:
// `hangar` as it opened, each `bought`, the ids `refused`, `plane` and `next`, the first line of
// the next level (null when there was none).
async function leaveHangar({ page, input, events }, { buy = [], plane = null } = {}) {
	await input.release();
	const texts = () => events.map((event) => event.text);
	const from = Math.max(texts().findLastIndex((text) => /^RUN (level_clear|over|victory|start$)/.test(text)), 0);
	const result = { hangar: (await waitFor(events, from, /^RUN hangar/, 20000)).text, bought: [], refused: [], plane: null, next: null };
	await page.waitForTimeout(OPEN_WAIT_MS);
	const act = async (answer) => {
		const before = events.length;
		await input.press('action');
		const line = await waitFor(events, before, answer, 1500).catch(() => null);
		if (line && /^RUN buy/.test(line.text)) await page.waitForTimeout(BUY_WAIT_MS);
		return line && line.text;
	};
	for (const id of buy) {
		await input.choose(id);
		const line = await act(new RegExp(`^RUN buy item=${id} `));
		if (line) result.bought.push(line);
		else result.refused.push(id);
	}
	if (plane) {
		await input.choose(plane);
		let line = await act(new RegExp(`^RUN (plane ${plane}$|buy item=${plane} )`));
		if (line && /^RUN buy/.test(line)) {
			result.bought.push(line);
			line = await act(new RegExp(`^RUN plane ${plane}$`));
		}
		result.plane = line;
	}
	for (let presses = 0; presses < 4 && !result.next; presses++) {
		const before = events.length;
		await input.press('take_off');
		const line = await waitFor(events, before, /^RUN level=/, 2500).catch(() => null);
		result.next = line && line.text;
	}
	return result;
}

// Opens the hangar from the start of a run (`start`) or an end panel (`end`) with the normal
// input and returns its line, or null when it did not open.
async function visitHangar({ input, events }, where) {
	const before = events.length;
	await input.release();
	await input.visit(where);
	const line = await waitFor(events, before, /^RUN hangar .*visit=1$/, 3000).catch(() => null);
	return line && line.text;
}

// Loads the page again in the same browser, so with the same saved data, and waits until
// the first run has started. Returns the index of the first event of the new page.
async function reloadGame({ page, events }) {
	const from = events.length;
	await page.reload();
	await page.waitForFunction(() => !document.getElementById('status'), null, { timeout: 120000 });
	await waitFor(events, from, /^RUN start$/, 20000);
	return from;
}

// Writes a career save where the game keeps it (Godot's user:// lives in IndexedDB on the
// web) and loads the page again, so the game starts from that save.
async function seedSave(game, save) {
	await game.page.evaluate(async (career) => {
		const db = await new Promise((ok, no) => {
			const request = indexedDB.open('/userfs');
			request.onsuccess = () => ok(request.result);
			request.onerror = () => no(request.error);
		});
		const store = db.transaction('FILE_DATA', 'readwrite').objectStore('FILE_DATA');
		const folder = '/userfs/godot/app_userdata/Fighter Jet';
		for (const key of ['/userfs/godot', '/userfs/godot/app_userdata', folder]) store.put({ timestamp: new Date(), mode: 16893 }, key);
		const bytes = new TextEncoder().encode(JSON.stringify(career));
		store.put({ timestamp: new Date(), mode: 33206, contents: new Int8Array(bytes.buffer) }, `${folder}/career.json`);
		await new Promise((ok, no) => { store.transaction.oncomplete = ok; store.transaction.onerror = no; });
		db.close();
	}, save);
	return reloadGame(game);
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

module.exports = {
	readOptions, serve, launchOptions, openGame, restartRun, inHangar, leaveHangar, visitHangar, resumePaused, reloadGame, seedSave, count, waitFor,
	STICK, STICK_REACH, STICK_TRAVEL, stickReach, FIRE, MUTE, STICK_FINGER, FIRE_FINGER, SPARE_FINGER, HANGAR, GEAR, PLANES,
};
