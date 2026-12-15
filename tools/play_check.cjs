#!/usr/bin/env node
// Plays a browser build the way a person does and checks the whole arcade loop:
// the waves, kills, lost lives, game over and restart. It needs no debug build: it
// reads the "RUN ..." lines the game prints (scripts/game.gd) and drives normal
// input only. It works at any drawing speed, so it does not go further than wave 2;
// tools/mission_check.cjs flies on to the boss.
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
// tools/mission_check.cjs flies the whole mission. Needs playwright, see docs/WEB.md.
'use strict';

const fs = require('fs');
const path = require('path');
const { readOptions, openGame, restartRun, count, waitFor } = require('./browser_play.cjs');

const SWEEP_MS = 700;

async function main() {
	const options = readOptions(process.argv.slice(2), { shots: null });
	const game = await openGame(options);
	const { page, input, events, problems, url } = game;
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
		await restartRun(game);
		from = events.length;
	}
	await shot('fight');

	// 2. Fly unarmed from side to side until the scouts end the run.
	from = events.length;
	const flyStart = Date.now();
	for (let side = -1; !count(events.slice(from), /^RUN over/) && Date.now() - flyStart < 180000; side = -side) {
		await input.steer(side, false);
		await page.waitForTimeout(SWEEP_MS);
	}
	await input.release();
	const over = await waitFor(events, from, /^RUN over/, 1000).catch(() => null);
	const hits = events.slice(from).filter((event) => /^RUN hit/.test(event.text)).map((event) => event.text);
	result.steps.game_over = { reached: Boolean(over), hits, line: over && over.text };
	if (!over) problems.push('the run did not end within 180 s');
	if (over && !hits.some((text) => /^RUN hit lives=0( |$)/.test(text))) problems.push('the run ended without losing the last life');

	// 3. Restart after the lockout, the way a player would.
	await page.waitForTimeout(1500);
	await shot('game-over');
	const restart = await restartRun(game);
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
		await restartRun(game);
	}
	const stageLines = events.map((event) => event.text).filter((text) => /^RUN stage=/.test(text));
	result.steps.waves = { reached_wave_2: stageLines.includes('RUN stage=WAVE 2'), stage_lines: stageLines.slice(-8) };
	if (!stageLines.includes('RUN stage=WAVE 2')) problems.push('wave 2 never started');
	await shot('wave-2');
	await input.release();

	result.events = events.length;
	result.scroll = await page.evaluate(() => [window.scrollX, window.scrollY, window.visualViewport ? window.visualViewport.scale : 1]);
	if (result.scroll[0] !== 0 || result.scroll[1] !== 0 || result.scroll[2] !== 1) problems.push('the page scrolled or zoomed');
	result.problems = problems;
	result.pass = problems.length === 0;
	console.log(JSON.stringify(result, null, 2));
	await game.close();
	process.exit(problems.length ? 1 : 0);
}

// Fire while sweeping from side to side until `done` is true for the events since `from`.
async function fightUntil(page, input, events, from, done, timeout) {
	const start = Date.now();
	let side = -1;
	while (!done(events.slice(from)) && Date.now() - start < timeout) {
		await input.steer(side, true);
		side = -side;
		await page.waitForTimeout(SWEEP_MS);
	}
	await input.release();
	return { seconds: (Date.now() - start) / 1000 };
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
