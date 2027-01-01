#!/usr/bin/env node
/**
 * Verify the canonical Nix-backed Gen architecture graph (`docs/src/architecture-graph.mjs`):
 *   1. Evaluates directly via `docs/scripts/export-architecture-facts.nix` (ci/lock-facts.nix + gen.lib.roster)
 *   2. Verifies 23/23 1:1 parity against live canonical Nix facts (zero hardcoded member edge lists)
 *   3. Verifies zero upward edges, strict public-safety denylist, internal docs route existence,
 *      and zero framework-specific (Den) coupling inside the generic Gen graph payload
 *   4. Verifies dynamic edge propagation on a synthetic fixture + 6 synthetic red controls
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
	architectureGraph,
	assembleArchitectureGraph,
	loadCanonicalNixFacts,
	validateArchitectureGraph,
} from '../src/architecture-graph.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const docsRoot = path.resolve(__dirname, '..');
const CONTENT_ROOT = path.join(docsRoot, 'src/content/docs');

function checkRoute(href) {
	if (!href.startsWith('/')) return `non-internal href: ${href}`;
	const routePath = href.split('#')[0].replace(/^\/|\/$/g, '');
	const mdx = path.join(CONTENT_ROOT, `${routePath}.mdx`);
	const md = path.join(CONTENT_ROOT, `${routePath}.md`);
	const idx = path.join(CONTENT_ROOT, routePath, 'index.mdx');
	return fs.existsSync(mdx) || fs.existsSync(md) || fs.existsSync(idx)
		? null
		: `broken internal docs route: ${href}`;
}

function checkInternalRoutes(graph) {
	const hrefs = new Set([
		...(graph.dependencyLayers ?? []).map((l) => l.href),
		...(graph.starters ?? []).map((s) => s.guideHref),
		...Object.values(graph.libraries ?? {}).map((l) => l.featureHref),
	]);
	return [...hrefs].map(checkRoute).filter(Boolean);
}

function runSyntheticFreshnessPropagationTest(liveNixFacts, stackmap) {
	const mutated = structuredClone(liveNixFacts);
	mutated.libraries.assemble.dependsOn = ['prelude'];
	mutated.libraries.assemble.transitiveDeps = ['prelude'];
	const rebuilt = assembleArchitectureGraph({ nixFacts: mutated, stackmap });
	assert.deepEqual(rebuilt.libraries.assemble.dependsOn, ['prelude']);
	assert.deepEqual(rebuilt.libraries.assemble.transitiveDeps, ['prelude']);
}

function runSyntheticRedControls(cleanGraph) {
	const fired = [];

	const upward = structuredClone(cleanGraph);
	upward.libraries.prelude.dependsOn.push('delivery');
	assert.ok(validateArchitectureGraph(upward).some((m) => m.includes('upward edge: gen-prelude')));
	fired.push('upward-edge');

	const retired = structuredClone(cleanGraph);
	retired.libraries.prelude.what += ' replaces gen-vars';
	assert.ok(validateArchitectureGraph(retired).some((m) => m.includes('gen-vars')));
	fired.push('retired-repo');

	const tracker = structuredClone(cleanGraph);
	tracker.libraries.merge.what += ' (den-hoag-00000)';
	assert.ok(validateArchitectureGraph(tracker).some((m) => m.includes('tracker-id')));
	fired.push('synthetic-tracker-id');

	const telemetry = structuredClone(cleanGraph);
	telemetry.libraries.inspect.repoUrl = 'https://status.gen.wtf/data/synthetic.json';
	assert.ok(validateArchitectureGraph(telemetry).some((m) => m.includes('status-telemetry')));
	fired.push('status-telemetry');

	const brokenRoute = structuredClone(cleanGraph);
	brokenRoute.libraries.merge.featureHref = '/features/synthetic-missing/';
	assert.ok(checkInternalRoutes(brokenRoute).some((m) => m.includes('broken internal docs route')));
	fired.push('broken-route');

	const dup = structuredClone(cleanGraph);
	dup.dependencyLayers[0].members.push('prelude');
	assert.ok(validateArchitectureGraph(dup).some((m) => m.includes('appears 2 times in dependencyLayers')));
	fired.push('duplicate-member');

	return fired;
}

if (import.meta.url === `file://${process.argv[1]}`) {
	const graph = architectureGraph(docsRoot);
	const liveNixFacts = loadCanonicalNixFacts(docsRoot);
	const stackmap = JSON.parse(fs.readFileSync(path.join(docsRoot, 'src/data/stackmap-layers.json'), 'utf8'));

	const errors = [...validateArchitectureGraph(graph), ...checkInternalRoutes(graph)];
	if (errors.length > 0) {
		console.error('FAILED verify-architecture-graph:\n - ' + errors.join('\n - '));
		process.exit(1);
	}

	// Verify core Gen architecture payload has zero Den coupling.
	const coreJson = JSON.stringify(graph);
	assert.ok(!/\bden\b/i.test(coreJson), 'Core Gen architecture graph must not carry Den-specific content');

	// Verify 23/23 1:1 parity against current canonical Nix lock-facts.
	assert.deepEqual(Object.keys(graph.libraries).sort(), liveNixFacts.keys);
	for (const k of liveNixFacts.keys) {
		const g = graph.libraries[k];
		const f = liveNixFacts.libraries[k];
		assert.equal(g.stratum, f.stratum, `stratum drift on ${k}`);
		assert.equal(g.depth, f.depth, `depth drift on ${k}`);
		assert.deepEqual(g.dependsOn, f.dependsOn, `dependsOn drift on ${k}`);
		assert.deepEqual(g.transitiveDeps, f.transitiveDeps, `transitiveDeps drift on ${k}`);
		assert.deepEqual(g.directDependents, f.directDependents, `directDependents drift on ${k}`);
		assert.deepEqual(g.dependents, f.dependents, `dependents drift on ${k}`);
	}

	runSyntheticFreshnessPropagationTest(liveNixFacts, stackmap);
	const fired = runSyntheticRedControls(graph);
	console.log(
		`PASS: canonical Gen-only architecture graph verified (${graph.memberCount} libraries, ${graph.edgeCount} edges, live-facts-parity=${liveNixFacts.keys.length}/${liveNixFacts.keys.length}, den-decoupled=true, synthetic-propagation=ok, red controls=${fired.length}/6: ${fired.join(', ')}).`,
	);
}
