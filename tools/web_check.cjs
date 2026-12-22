#!/usr/bin/env node
// Loads a browser build in a real browser engine and checks that the game runs.
//
//   node tools/web_check.cjs build/web                     release: loads, draws, no errors
//   node tools/web_check.cjs build/web-debug --selftest    debug: runs scripts/self_test.gd
//
// Options:
//   --browser chromium|webkit   webkit is the engine inside Safari (default chromium)
//   --iphone                    iPhone 13 screen size, touch and pixel ratio (emulated)
//   --landscape                 with --iphone: the phone turned on its side
//   --viewport WxH              window size in CSS pixels (default 450x800)
//   --safe-area T,R,B,L         pretend the screen has a notch and home bar (CSS pixels)
//   --shot FILE                 save a screenshot after the game settles
//   --headed                    show the browser window
//
// Needs the playwright package (npm install --no-save playwright@1.65.1) and its browsers
// (npx playwright install chromium webkit). This is an emulation, not a real phone.
'use strict';

const fs = require('fs');
const path = require('path');
const playwright = require('playwright');
const { serve, launchOptions } = require('./browser_play.cjs');

function parseArgs(argv) {
	const options = { dir: null, browser: 'chromium', selftest: false, iphone: false, landscape: false, viewport: '450x800', safeArea: null, shot: null, headed: false };
	for (let i = 0; i < argv.length; i++) {
		const arg = argv[i];
		if (arg === '--selftest') options.selftest = true;
		else if (arg === '--iphone') options.iphone = true;
		else if (arg === '--headed') options.headed = true;
		else if (arg === '--landscape') options.landscape = true;
		else if (arg === '--viewport') options.viewport = argv[++i];
		else if (arg === '--browser') options.browser = argv[++i];
		else if (arg === '--safe-area') options.safeArea = argv[++i];
		else if (arg === '--shot') options.shot = argv[++i];
		else if (!options.dir) options.dir = arg;
		else throw new Error(`Unknown option: ${arg}`);
	}
	if (!options.dir) throw new Error('Give the build folder, for example build/web');
	return options;
}

// The running game prints BUILD version=.. built_at=.. commit=.. when it starts. It must be
// there, complete, and equal to the same three values in build.json (docs/VERSIONING.md).
function checkBuildInfo(dir, lines, problems) {
	const line = lines.find((text) => text.startsWith('BUILD '));
	if (!line) { problems.push('the game printed no BUILD line (no version)'); return; }
	const shown = Object.fromEntries([...line.matchAll(/(\w+)=(\S+)/g)].map((m) => [m[1], m[2]]));
	let built;
	try { built = JSON.parse(fs.readFileSync(path.join(dir, 'build.json'), 'utf8')); }
	catch (error) { problems.push(`build.json cannot be read: ${error.message}`); return; }
	for (const key of ['version', 'built_at', 'commit']) {
		if (!shown[key]) problems.push(`the game's BUILD line has no ${key}: ${line}`);
		else if (!built[key]) problems.push(`build.json has no ${key}`);
		else if (shown[key] !== built[key]) problems.push(`${key} differs: game ${shown[key]}, build.json ${built[key]}`);
	}
	if (shown.version && !/^\d+\.\d+$/.test(shown.version)) problems.push(`malformed version in the game: ${shown.version}`);
	if (shown.built_at && !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[+-]\d\d:\d\d$/.test(shown.built_at)) problems.push(`built_at has no UTC offset: ${shown.built_at}`);
}

async function main() {
	const options = parseArgs(process.argv.slice(2));
	const server = await serve(options.dir);
	const port = server.address().port;
	const query = [];
	if (options.selftest) query.push('selftest');
	if (options.safeArea) query.push(`safe-area=${options.safeArea}`);
	const url = `http://127.0.0.1:${port}/index.html${query.length ? `?${query.join('&')}` : ''}`;

	const browser = await playwright[options.browser].launch(launchOptions(options));
	const [width, height] = options.viewport.split('x').map(Number);
	const phone = playwright.devices[options.landscape ? 'iPhone 13 landscape' : 'iPhone 13'];
	const context = await browser.newContext(options.iphone
		? { ...phone, defaultBrowserType: undefined }
		: { viewport: { width, height } });
	const page = await context.newPage();

	const lines = [];
	const problems = [];
	page.on('console', (message) => {
		const text = message.text();
		lines.push(text);
		if (message.type() === 'error' || /(^|[^A-Z])(ERROR|WARNING|SCRIPT ERROR):/.test(text)) {
			problems.push(text);
		}
	});
	page.on('pageerror', (error) => problems.push(`page error: ${error.message}`));
	page.on('requestfailed', (request) => problems.push(`failed to load ${request.url()}`));
	page.on('response', (response) => {
		if (response.status() >= 400 && !response.url().endsWith('/favicon.ico')) {
			problems.push(`HTTP ${response.status()} for ${response.url()}`);
		}
	});

	const started = Date.now();
	await page.goto(url);
	// The loading overlay is removed once the engine has started.
	await page.waitForFunction(() => !document.getElementById('status'), null, { timeout: 120000 });
	const loadSeconds = (Date.now() - started) / 1000;
	checkBuildInfo(options.dir, lines, problems);

	const result = { url, browser: options.browser, build: lines.find((text) => text.startsWith('BUILD ')) || null, emulated_iphone: options.iphone ? (options.landscape ? 'iPhone 13 landscape' : 'iPhone 13') : false, load_seconds: loadSeconds };

	if (options.selftest) {
		const line = await waitForLine(lines, /^SELFTEST .* -> (PASS|FAIL)/, 2400000);
		result.selftest = line;
		// The game keeps running after the test; give late errors a moment to show up.
		await page.waitForTimeout(1500);
		lines.filter((text) => text.startsWith('  FAIL')).forEach((text) => problems.push(text));
		if (!/-> PASS/.test(line)) problems.push(line);
	} else {
		await page.waitForTimeout(2500);
		// Godot prints e.g. "OpenGL API OpenGL ES 3.0 (WebGL 2.0 ...) - Compatibility - Using Device: ...".
		result.renderer = lines.find((text) => /^OpenGL API|^Vulkan API|^Metal API/.test(text)) || '(not printed)';
		if (!/Compatibility/.test(result.renderer)) problems.push(`not the Compatibility renderer: ${result.renderer}`);
		result.page = await page.evaluate(() => {
			const canvas = document.getElementById('canvas');
			const box = canvas.getBoundingClientRect();
			return {
				window: [window.innerWidth, window.innerHeight],
				pixel_ratio: window.devicePixelRatio,
				canvas_css: [box.left, box.top, box.width, box.height],
				canvas_pixels: [canvas.width, canvas.height],
				scrolled: [window.scrollX, window.scrollY],
			};
		});
		result.frames_per_second = await page.evaluate(() => new Promise((resolve) => {
			let frames = 0;
			const start = performance.now();
			function tick(now) {
				frames++;
				if (now - start < 3000) requestAnimationFrame(tick);
				else resolve(Math.round((frames * 10000) / (now - start)) / 10);
			}
			requestAnimationFrame(tick);
		}));
		result.picture = await describeCanvas(page);
		if (result.picture.distinct_colours < 20) problems.push('the canvas looks blank');
	}

	if (options.shot) {
		await page.screenshot({ path: options.shot });
		result.screenshot = options.shot;
	}
	result.problems = problems;
	console.log(JSON.stringify(result, null, 2));
	await browser.close();
	server.close();
	process.exit(problems.length ? 1 : 0);
}

function waitForLine(lines, pattern, timeout) {
	const end = Date.now() + timeout;
	return new Promise((resolve, reject) => {
		(function look() {
			const line = lines.find((text) => pattern.test(text));
			if (line) resolve(line);
			else if (Date.now() > end) reject(new Error(`Timed out waiting for ${pattern}`));
			else setTimeout(look, 250);
		}());
	});
}

// Reads the drawn picture through a screenshot (WebGL canvases cannot be read back
// directly), then counts its colours and how much of it is brighter than the sky.
async function describeCanvas(page) {
	const png = await page.locator('#canvas').screenshot();
	return page.evaluate(async (data) => {
		const image = new Image();
		image.src = `data:image/png;base64,${data}`;
		await image.decode();
		const canvas = document.createElement('canvas');
		canvas.width = image.width;
		canvas.height = image.height;
		const context = canvas.getContext('2d');
		context.drawImage(image, 0, 0);
		const pixels = context.getImageData(0, 0, image.width, image.height).data;
		const colours = new Set();
		let bright = 0;
		for (let i = 0; i < pixels.length; i += 4) {
			colours.add((pixels[i] >> 3) << 10 | (pixels[i + 1] >> 3) << 5 | (pixels[i + 2] >> 3));
			if (pixels[i] + pixels[i + 1] + pixels[i + 2] > 300) bright++;
		}
		return { size: [image.width, image.height], distinct_colours: colours.size, bright_share: Math.round((bright / (pixels.length / 4)) * 1000) / 1000 };
	}, png.toString('base64'));
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
