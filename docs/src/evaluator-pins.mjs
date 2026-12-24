// @ts-check
// The three evaluator versions the hub's CI runs under, read from ci/flake.lock at build time.
//
// gen-harness pins each evaluator in two places that it holds equal: the env of its evaluators
// workflow, which installs it, and the three engine inputs of its flake (nix-upstream,
// nix-determinate, nix-lix), which its own `ci/tests/engine-pins.nix` reds on when they part. The
// second is what a consumer's lock records, so the versions here are the ones the gen-harness
// revision in ci/flake.lock pins. No YAML is read and no status file is kept.
//
// Anything unexpected throws, so the build fails instead of printing a guess.
import { readFileSync } from 'node:fs';

/**
 * @typedef {{ upstream: string, determinate: string, lix: string }} EvaluatorPins
 */

const VERSION = /^[0-9]+\.[0-9]+\.[0-9]+$/;

/**
 * @param {unknown} lock the parsed ci/flake.lock
 * @returns {EvaluatorPins}
 */
export function evaluatorPinsFromLock(lock) {
	const l = /** @type {any} */ (lock);
	/** @param {string} from @param {string} input */
	const edge = (from, input) => {
		const target = l?.nodes?.[from]?.inputs?.[input];
		if (typeof target !== 'string') {
			throw new Error(`evaluator-pins: ci/flake.lock has no locked \`${input}\` input under \`${from}\``);
		}
		return l.nodes[target];
	};
	if (typeof l?.root !== 'string') {
		throw new Error('evaluator-pins: ci/flake.lock has no root node');
	}
	const harness = l.nodes[l.root]?.inputs?.['gen-harness'];
	if (typeof harness !== 'string') {
		throw new Error('evaluator-pins: ci/flake.lock has no locked `gen-harness` input');
	}
	/** @param {string} name @param {unknown} v */
	const version = (name, v) => {
		if (typeof v !== 'string' || !VERSION.test(v)) {
			throw new Error(`evaluator-pins: ${name} in ci/flake.lock is '${v}', not a release version`);
		}
		return v;
	};
	const upstream = edge(harness, 'nix-upstream')?.original;
	const determinate = edge(harness, 'nix-determinate')?.original;
	const lix = edge(harness, 'nix-lix')?.original;
	return {
		// github:NixOS/nix/<version>
		upstream: version('nix-upstream', upstream?.ref),
		// github:DeterminateSystems/nix-src/v<version>
		determinate: version(
			'nix-determinate',
			typeof determinate?.ref === 'string' ? determinate.ref.replace(/^v/, '') : determinate?.ref,
		),
		// https://git.lix.systems/lix-project/lix/archive/<version>.tar.gz
		lix: version('nix-lix', /\/archive\/([^/]+)\.tar\.gz$/.exec(lix?.url ?? '')?.[1] ?? lix?.url),
	};
}

/**
 * Read relative to the build's working directory, docs/.
 * @returns {EvaluatorPins}
 */
export function evaluatorPins() {
	const lockPath = new URL('../ci/flake.lock', `file://${process.cwd()}/`);
	return evaluatorPinsFromLock(JSON.parse(readFileSync(lockPath, 'utf8')));
}
