// @ts-check
// The benchmarks page is generated from the live regression report in the hub's BENCHMARKS.md
// (the block `nix run ./ci#perf-bench -- --update BENCHMARKS.md` writes). The page carries no figure
// of its own, so it cannot drift from the report. Anything this module cannot read fails the build:
// a page that silently printed nothing would look like a page with nothing to report.
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';

const REPORT = 'BENCHMARKS.md';
const BEGIN = '<!-- BEGIN PERF-BENCH -->';
const END = '<!-- END PERF-BENCH -->';

// The six isolated shapes BENCHMARKS.md's "live reading" bounds its module-system claim to.
export const SUMMARY_SHAPES = ['deepSubmodule', 'registry', 'lazyRegistry', 'scalar', 'schemaHosts', 'wideFreeform'];

/** @param {string} msg @returns {never} */
const fail = (msg) => {
	throw new Error(`benchmarks page: ${msg} (${REPORT}, live regression report)`);
};

/** The text between the generator's markers; exactly one block. @param {string} md */
export function liveBlock(md) {
	const parts = md.split(BEGIN);
	if (parts.length !== 2 || parts[1].split(END).length !== 2) fail(`expected exactly one ${BEGIN} … ${END} block`);
	return parts[1].split(END)[0];
}

/**
 * Every pipe table in `text` whose header has all of `cols`, as rows of { column: cell }.
 * @param {string} text @param {string[]} cols
 */
export function tablesWith(text, cols) {
	/** @type {Record<string, string>[][]} */
	const found = [];
	const lines = text.split('\n');
	for (let i = 0; i + 1 < lines.length; i++) {
		if (!lines[i].startsWith('|') || !/^\|[\s:|-]+\|$/.test(lines[i + 1].trim())) continue;
		const cells = (/** @type {string} */ l) => l.trim().slice(1, -1).split('|').map((c) => c.trim());
		const head = cells(lines[i]);
		if (!cols.every((c) => head.includes(c))) continue;
		/** @type {Record<string, string>[]} */
		const rows = [];
		for (let j = i + 2; j < lines.length && lines[j].startsWith('|'); j++) {
			const r = cells(lines[j]);
			rows.push(Object.fromEntries(head.map((h, k) => [h, r[k]])));
		}
		found.push(rows);
	}
	return found;
}

/** The one table with `cols`; zero rows or a second match fails. @param {string} text @param {string[]} cols */
function table(text, cols) {
	const t = tablesWith(text, cols);
	if (t.length !== 1 || t[0].length === 0) fail(`expected one non-empty table with columns ${cols.join(', ')}, found ${t.length}`);
	return t[0];
}

/** A three-place ratio cell, kept as printed. @param {string | undefined} s @param {string} where */
function ratio(s, where) {
	if (s === undefined || !/^\d+\.\d{3}$/.test(s)) fail(`unreadable ratio '${s}' at ${where}`);
	return { text: s, value: Number(s) };
}

/** The row with the largest n. @param {Record<string, string>[]} rows */
function biggest(rows) {
	const bad = rows.find((r) => !/^\d+$/.test(r.n ?? ''));
	if (bad) fail(`unreadable n '${bad.n}'`);
	return rows.reduce((a, b) => (Number(b.n) > Number(a.n) ? b : a));
}

/** Each workload's largest-n row, in report order. @param {Record<string, string>[]} rows */
function largest(rows) {
	const names = [...new Set(rows.map((r) => r.workload))];
	return names.map((w) => biggest(rows.filter((r) => r.workload === w)));
}

/** @param {{ text: string, value: number }[]} xs */
const span = (xs) => {
	const s = [...xs].sort((a, b) => a.value - b.value);
	return `${s[0].text}–${s[s.length - 1].text}`;
};

/** Everything the page prints, derived from the report text. @param {string} md */
export function derive(md) {
	const block = liveBlock(md);
	const rows = largest(table(block, ['workload', 'n', 'thunks p/r', 'alloc p/r', 'parity'])).map((r) => ({
		workload: r.workload,
		n: r.n,
		thunks: ratio(r['thunks p/r'], `${r.workload} n=${r.n}`),
		alloc: ratio(r['alloc p/r'], `${r.workload} n=${r.n}`),
		parity: r.parity,
	}));
	const badParity = rows.filter((r) => r.parity !== 'ok');
	if (badParity.length) fail(`parity is not ok on ${badParity.map((r) => r.workload).join(', ')}`);
	const six = SUMMARY_SHAPES.map((w) => rows.find((r) => r.workload === w) ?? fail(`summary shape ${w} is missing`));
	const exceptions = rows.filter((r) => r.thunks.value > 1 || r.alloc.value > 1);

	const lin = table(block, ['workload', 'sizes', 'thunk growth', 'alloc growth']);
	const growth = lin.flatMap((r) => [ratio(r['thunk growth'], r.workload), ratio(r['alloc growth'], r.workload)]);
	const gate = /### linearity \(.*gate ≤ ([\d.]+)\)/.exec(block)?.[1] ?? fail('linearity gate not found');

	/** @param {string[]} cols @param {string} t @param {string} a */
	const reuseOf = (cols, t, a) => {
		const big = biggest(table(block, cols));
		if (big['byte gate'] !== 'ok') fail(`reuse table ${cols.join(', ')} is not byte-identical at n=${big.n}`);
		return { n: big.n, thunks: ratio(big[t], t), alloc: ratio(big[a], a) };
	};
	const overrideWarm = reuseOf(['n', 'cold thunks', 'warm thunks', 'thunks w/c', 'alloc w/c', 'byte gate'], 'thunks w/c', 'alloc w/c');
	const classShare = reuseOf(['n', 'full thunks', 'fixed thunks', 'thunks f/f', 'alloc f/f', 'byte gate'], 'thunks f/f', 'alloc f/f');

	const evaluator = /identity: evaluator "([^"]+)"/.exec(block)?.[1] ?? fail('evaluator identity not found');
	const members = table(block, ['key', 'axis', 'source', 'rev / path']).filter((r) => r.axis === 'member');
	if (!/ALL GATES PASSED/.test(block)) fail('the report does not record ALL GATES PASSED');

	return {
		rows,
		summary: { shapes: SUMMARY_SHAPES, thunks: span(six.map((r) => r.thunks)), alloc: span(six.map((r) => r.alloc)) },
		exceptions,
		linearity: { lo: Math.min(...growth.map((g) => g.value)).toFixed(3), hi: Math.max(...growth.map((g) => g.value)).toFixed(3), gate },
		overrideWarm,
		classShare,
		evaluator,
		members: members.map((r) => ({ key: r.key, rev: r['rev / path'] })),
	};
}

/** @param {string[]} args */
const git = (args) => execFileSync('git', args, { encoding: 'utf8' }).trim();
// The build runs inside the repository (docs/); git names its root, so no path is assumed.
const repoRoot = git(['rev-parse', '--show-toplevel']);

/**
 * When the block was last regenerated, and how many of its member pins the repository's lock has since moved.
 * A shallow clone cannot answer the first, so it fails rather than naming its own boundary commit.
 */
function provenance(/** @type {{ key: string, rev: string }[]} */ members) {
	if (git(['-C', repoRoot, 'rev-parse', '--is-shallow-repository']) !== 'false') fail('a shallow clone cannot date the report; fetch full history');
	const line = git(['-C', repoRoot, 'log', '-1', '-s', '--format=%h %cs', '-L', `/${BEGIN}/,/${END}/:${REPORT}`]).split('\n')[0];
	const [commit, date] = line.split(' ');
	if (!commit || !/^\d{4}-\d{2}-\d{2}$/.test(date ?? '')) fail(`cannot read the report's last commit from '${line}'`);
	const lock = JSON.parse(readFileSync(`${repoRoot}/flake.lock`, 'utf8'));
	const moved = members.filter((m) => {
		const node = lock.nodes[lock.nodes[lock.root].inputs[m.key]];
		const rev = node?.locked?.rev ?? fail(`flake.lock has no locked rev for ${m.key}`);
		return !rev.startsWith(m.rev);
	});
	return { commit, date, moved: moved.map((m) => m.key) };
}

// Arming: the parser must read a known table and refuse a broken one, on every build.
{
	const sample = `${BEGIN}\n| workload | n | thunks p/r | alloc p/r | parity |\n| - | -: | -: | -: | - |\n| a | 1 | 0.500 | 0.600 | ok |\n| a | 4 | 0.400 | 1.100 | ok |\n${END}`;
	const t = largest(table(liveBlock(sample), ['workload', 'n', 'thunks p/r', 'alloc p/r', 'parity']));
	if (t.length !== 1 || t[0].n !== '4' || t[0]['alloc p/r'] !== '1.100') throw new Error('benchmarks page: parser arming misread the sample');
	let refused = false;
	try {
		liveBlock(sample.replace(END, ''));
	} catch {
		refused = true;
	}
	if (!refused) throw new Error('benchmarks page: parser arming accepted a block with no end marker');
}

export function report() {
	const d = derive(readFileSync(`${repoRoot}/${REPORT}`, 'utf8'));
	return { ...d, ...provenance(d.members) };
}
