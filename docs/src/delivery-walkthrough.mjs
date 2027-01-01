// @ts-check
// Build-time loader for the real Nix-evaluated declaration-to-delivery walkthrough.
// Evaluates `docs/scripts/eval-delivery-walkthrough.nix` directly against the
// current checkout's Hub (no unvalidated env override or checked-in stale JSON).

import { execFileSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import path from 'node:path';

/**
 * @typedef {{ file: string, priority?: number }} ProvEntry
 * @typedef {{
 *   moduleCount: number,
 *   boundNode: { name: string, port: number, aspects: string[] },
 *   output: Record<string, unknown>,
 * }} TargetResult
 * @typedef {{
 *   apiPort: number,
 *   provenance: { winners: ProvEntry[], priority: number, defs: ProvEntry[] },
 *   targets: Record<'nixos' | 'terranix' | 'kubernetes', TargetResult>,
 * }} WalkthroughVariant
 * @typedef {{
 *   schema: string,
 *   variants: Record<'default' | 'override', WalkthroughVariant>,
 * }} DeliveryWalkthroughData
 */

/** @param {string} [docsDir] */
function resolveDocsDir(docsDir) {
	if (docsDir) return docsDir;
	const cwd = process.cwd();
	if (existsSync(path.join(cwd, 'scripts/eval-delivery-walkthrough.nix'))) return cwd;
	const nested = path.join(cwd, 'docs');
	if (existsSync(path.join(nested, 'scripts/eval-delivery-walkthrough.nix'))) return nested;
	throw new Error(`delivery-walkthrough: cannot locate scripts/eval-delivery-walkthrough.nix from "${cwd}"`);
}

/** @param {DeliveryWalkthroughData} data */
export function validateDeliveryWalkthrough(data) {
	/** @type {string[]} */
	const errors = [];
	if (data.schema !== 'gen-delivery-walkthrough-v1') errors.push(`unexpected schema: ${data.schema}`);
	const s = JSON.stringify(data);
	if (/\/home\/[a-z0-9_-]+\//i.test(s)) errors.push('host home path leaked');
	if (/\bden-hoag-[a-z0-9]+\b/i.test(s)) errors.push('tracker id leaked');

	for (const [id, v] of Object.entries(data.variants ?? {})) {
		if (typeof v.apiPort !== 'number') errors.push(`variant ${id}: apiPort is not a number`);
		if (!Array.isArray(v.provenance?.winners) || v.provenance.winners.length === 0) {
			errors.push(`variant ${id}: missing emitted provenance winners`);
		}
		if (!Array.isArray(v.provenance?.defs) || v.provenance.defs.length === 0) {
			errors.push(`variant ${id}: missing emitted provenance defs`);
		}
		for (const cls of /** @type {const} */ (['nixos', 'terranix', 'kubernetes'])) {
			const t = v.targets?.[cls];
			if (!t) errors.push(`variant ${id}: missing target ${cls}`);
			else if (t.boundNode?.port !== v.apiPort) {
				errors.push(`variant ${id}/${cls}: boundNode.port (${t.boundNode?.port}) != apiPort (${v.apiPort})`);
			}
		}
	}
	return errors;
}

/** @type {DeliveryWalkthroughData | undefined} */
let cached;

/**
 * @param {string} [docsDir]
 * @returns {DeliveryWalkthroughData}
 */
export function deliveryWalkthrough(docsDir) {
	if (cached && !docsDir) return cached;
	const resolvedDocs = resolveDocsDir(docsDir);
	const raw = execFileSync(
		'nix',
		['eval', '--json', '--impure', '--file', path.join(resolvedDocs, 'scripts/eval-delivery-walkthrough.nix')],
		{ encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] },
	);
	const data = /** @type {DeliveryWalkthroughData} */ (JSON.parse(raw));
	const errors = validateDeliveryWalkthrough(data);
	if (errors.length > 0) {
		throw new Error(`delivery-walkthrough: validation failed:\n - ${errors.join('\n - ')}`);
	}
	if (!docsDir) cached = data;
	return data;
}
