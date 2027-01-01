// @ts-check
// Build-time assembly of Gen's public architecture graph for docs.
//
// Strictly Gen-only: zero framework-specific (Den) presets, concepts, or roles.
// Canonical dependency edges, transitive closures, coneRank depths, and role
// strata come directly from Nix (`docs/scripts/export-architecture-facts.nix`,
// which calls `ci/lock-facts.nix` and `gen.lib.roster` through the hub's own
// resolver). Editorial layers and descriptions come from `stackmap-layers.json`.

import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';

/**
 * @typedef {{
 *   key: string, name: string, what: string,
 *   layerId: string, layerLabel: string, layerIndex: number,
 *   stratum: string, hubPath: string, depth: number,
 *   dependsOn: string[], transitiveDeps: string[],
 *   directDependents: string[], dependents: string[],
 *   featureHref: string, featureLabel: string, repoUrl: string,
 * }} LibraryNode
 * @typedef {{ id: string, label: string, gloss: string, href: string, members: string[] }} DependencyLayer
 * @typedef {{ id: string, label: string, hubPath: string, gloss: string, members: string[] }} RoleStratum
 * @typedef {{ id: string, label: string, summary: string, seeds: string[], guideHref: string, guideLabel: string }} TaskStarter
 * @typedef {{
 *   schema: string, pureNoNixpkgsLib: boolean, memberCount: number, edgeCount: number,
 *   dependencyLayers: DependencyLayer[], roleStrata: RoleStratum[],
 *   starters: TaskStarter[],
 *   libraries: Record<string, LibraryNode>,
 * }} ArchitectureGraph
 */

const FORBIDDEN_REPOS = [
	'gen-vars',
	'gen-harness',
	'gen-demo',
	'gen-edge',
	'gen-pipe',
	'gen-demand',
	'gen-flake',
	'gen-resolve',
	'den-ag-design',
];

const FORBIDDEN_PATTERNS = [
	{ name: 'tracker-id', re: /\bden-hoag-[a-z0-9]+\b/i },
	{ name: 'private-open-beads', re: /open_beads/i },
	{ name: 'agents-md', re: /AGENTS\.md/ },
	{ name: 'status-telemetry', re: /status\.gen\.wtf/i },
	{ name: 'host-home-path', re: /\/home\/[a-z0-9_-]+\//i },
	{ name: 'lock-narhash', re: /"narHash"/ },
	{ name: 'lock-rev', re: /"rev"\s*:/ },
];

const ROLE_STRATA_META = [
	{
		id: 'framework',
		label: 'Framework',
		hubPath: 'inputs.gen.lib.framework',
		gloss: 'Toolkits plugged into an assembled graph: delivery, inspection, rules, programs, assembly and settings.',
	},
	{
		id: 'aspects',
		label: 'Aspects',
		hubPath: 'inputs.gen.lib.aspects',
		gloss: 'Reusable feature bundles, cross-flake aspect federation and shared-core grouping.',
	},
	{
		id: 'modules',
		label: 'Modules',
		hubPath: 'inputs.gen.lib.modules',
		gloss: 'Composable type checkers and pure-Nix option merging with priorities and provenance.',
	},
	{
		id: 'substrate',
		label: 'Substrate',
		hubPath: 'inputs.gen.lib.substrate',
		gloss: 'Base primitives with no module-system or framework vocabulary: utilities, identity, graphs, scopes and views.',
	},
];

// Primary public docs guide per library (aligned with StackMap.astro; verified by starlight-links-validator).
/** @type {Record<string, [string, string]>} */
const FEATURE_LINKS = {
	prelude: ['/reference/libraries/#library-catalogue', 'Library Catalogue'],
	identity: ['/features/registries/', 'Kinds, Registries and Identity'],
	algebra: ['/features/configuration/', 'Typed Configuration'],
	types: ['/features/configuration/#types', 'Typed Configuration'],
	merge: ['/features/configuration/', 'Typed Configuration'],
	scope: ['/features/evaluation/', 'Evaluation'],
	memo: ['/features/incremental/', 'Incremental Re-composition'],
	graph: ['/features/graphs/', 'Graphs and Queries'],
	bind: ['/features/configuration/#argument-injection', 'Argument Injection'],
	schema: ['/features/registries/', 'Kinds, Registries and Identity'],
	aspects: ['/features/aspects/', 'Aspects'],
	select: ['/features/graphs/#selectors', 'Selectors'],
	dispatch: ['/features/rules/', 'Rules'],
	product: ['/features/graphs/', 'Graphs and Queries'],
	settings: ['/features/configuration/#layered-settings', 'Layered Settings'],
	link: ['/features/aspects/', 'Aspects'],
	view: ['/features/delivery/#movement-views', 'Movement Views'],
	program: ['/features/rules/', 'Rules'],
	delivery: ['/features/delivery/', 'Delivery'],
	class: ['/features/incremental/#shared-cores', 'Shared Cores'],
	assemble: ['/features/evaluation/', 'Evaluation'],
	inspect: ['/features/inspection/', 'Inspection'],
	rules: ['/features/aspects/#guards', 'Guards'],
};

/** @type {TaskStarter[]} */
const STARTERS = [
	{
		id: 'entities-graphs',
		label: 'Entities & graphs',
		summary: 'Define typed entity shapes with stable identities, and query reachability, ordering, and matching subsets.',
		seeds: ['schema', 'identity', 'graph', 'select'],
		guideHref: '/features/registries/',
		guideLabel: 'Kinds, Registries and Identity',
	},
	{
		id: 'behaviors',
		label: 'Reusable behaviors',
		summary: 'Bundle features once as aspects, compose shared capabilities across flakes, and inject entity context into modules.',
		seeds: ['aspects', 'bind', 'link'],
		guideHref: '/features/aspects/',
		guideLabel: 'Aspects',
	},
	{
		id: 'configuration',
		label: 'Typed configuration',
		summary: 'Check values with readable errors and combine defaults and overrides with priorities and provenance.',
		seeds: ['merge', 'types', 'settings'],
		guideHref: '/features/configuration/',
		guideLabel: 'Typed Configuration',
	},
	{
		id: 'delivery',
		label: 'Deliver to targets',
		summary: 'Collect each entity’s modules per destination target and carry settings along graph edges by scope precedence.',
		seeds: ['delivery', 'view', 'bind'],
		guideHref: '/features/delivery/',
		guideLabel: 'Delivery',
	},
	{
		id: 'rules-inspect',
		label: 'Rules & inspection',
		summary: 'Derive new relationships with logic rules, query facts with SQL, and explain why a result holds.',
		seeds: ['program', 'rules', 'inspect'],
		guideHref: '/features/inspection/',
		guideLabel: 'Inspection',
	},
];

/** @param {string} label */
const slugify = (label) =>
	label
		.toLowerCase()
		.replace(/[^a-z0-9]+/g, '-')
		.replace(/^-|-$/g, '');

/**
 * Validate public-safety, membership, and no-upward-edge invariants.
 * @param {ArchitectureGraph} graph
 * @returns {string[]}
 */
export function validateArchitectureGraph(graph) {
	/** @type {string[]} */
	const errors = [];
	const serialized = JSON.stringify(graph);

	if (graph.schema !== 'gen-architecture-graph-v2') errors.push(`unexpected schema: ${graph.schema}`);
	if (graph.pureNoNixpkgsLib !== true) errors.push('pureNoNixpkgsLib must be true');
	for (const repo of FORBIDDEN_REPOS) {
		if (serialized.includes(repo)) errors.push(`forbidden non-roster/retired repo present: ${repo}`);
	}
	for (const { name, re } of FORBIDDEN_PATTERNS) {
		if (re.test(serialized)) errors.push(`forbidden private/telemetry pattern matched: ${name}`);
	}

	const keys = Object.keys(graph.libraries ?? {}).sort();
	if (keys.length !== graph.memberCount) {
		errors.push(`memberCount (${graph.memberCount}) != libraries count (${keys.length})`);
	}

	/** @type {Map<string, number>} */
	const seenLayer = new Map();
	for (const [idx, layer] of (graph.dependencyLayers ?? []).entries()) {
		for (const m of layer.members) {
			seenLayer.set(m, (seenLayer.get(m) ?? 0) + 1);
			const lib = graph.libraries[m];
			if (!lib) errors.push(`dependency layer "${layer.label}" references unknown library "${m}"`);
			else if (lib.layerIndex !== idx) errors.push(`library "${m}" layerIndex mismatch`);
		}
	}
	for (const k of keys) {
		if (seenLayer.get(k) !== 1) errors.push(`library "${k}" appears ${seenLayer.get(k) ?? 0} times in dependencyLayers`);
	}

	/** @type {Map<string, number>} */
	const seenStratum = new Map();
	for (const s of graph.roleStrata ?? []) {
		for (const m of s.members) seenStratum.set(m, (seenStratum.get(m) ?? 0) + 1);
	}
	for (const k of keys) {
		if (seenStratum.get(k) !== 1) errors.push(`library "${k}" appears ${seenStratum.get(k) ?? 0} times in roleStrata`);
	}

	for (const k of keys) {
		const lib = graph.libraries[k];
		for (const dep of lib.dependsOn) {
			const target = graph.libraries[dep];
			if (!target) errors.push(`unknown dependency "${dep}" of "${k}"`);
			else if (target.layerIndex < lib.layerIndex) {
				errors.push(`upward edge: gen-${k} (${lib.layerLabel}) depends on gen-${dep} (${target.layerLabel})`);
			}
		}
	}

	for (const s of graph.starters ?? []) {
		for (const seed of s.seeds) {
			if (!(seed in graph.libraries)) errors.push(`starter "${s.id}" references unknown library "${seed}"`);
		}
	}

	return errors;
}

/**
 * Join canonical Nix-evaluated lock facts with stackmap-layers.json.
 * @param {{ nixFacts: any, stackmap: any }} inputs
 * @returns {ArchitectureGraph}
 */
export function assembleArchitectureGraph({ nixFacts, stackmap }) {
	const rosterKeys = /** @type {string[]} */ (nixFacts.keys);
	const rosterSet = new Set(rosterKeys);

	/** @type {Map<string, { layerId: string, layerLabel: string, layerIndex: number, what: string }>} */
	const layerByKey = new Map();
	/** @type {DependencyLayer[]} */
	const dependencyLayers = stackmap.layers.map(
		/** @param {any} layer @param {number} layerIndex */
		(layer, layerIndex) => {
			const id = slugify(layer.label);
			/** @type {string[]} */
			const members = [];
			for (const m of layer.members) {
				if (layerByKey.has(m.name)) throw new Error(`architecture-graph: duplicate member "${m.name}"`);
				if (!rosterSet.has(m.name)) throw new Error(`architecture-graph: off-roster member "${m.name}"`);
				layerByKey.set(m.name, { layerId: id, layerLabel: layer.label, layerIndex, what: m.what });
				members.push(m.name);
			}
			return { id, label: layer.label, gloss: layer.gloss, href: layer.href, members };
		},
	);
	for (const key of rosterKeys) {
		if (!layerByKey.has(key)) throw new Error(`architecture-graph: stackmap missing roster member "${key}"`);
	}

	/** @type {RoleStratum[]} */
	const roleStrata = ROLE_STRATA_META.map((meta) => ({
		...meta,
		members: rosterKeys
			.filter((k) => nixFacts.strata[k] === meta.id)
			.sort((a, b) => nixFacts.libraries[b].depth - nixFacts.libraries[a].depth || a.localeCompare(b)),
	}));

	/** @type {Record<string, LibraryNode>} */
	const libraries = {};
	let edgeCount = 0;
	for (const key of rosterKeys) {
		const f = nixFacts.libraries[key];
		const layer = /** @type {{ layerId: string, layerLabel: string, layerIndex: number, what: string }} */ (
			layerByKey.get(key)
		);
		const [featureHref, featureLabel] = FEATURE_LINKS[key] ?? ['/reference/libraries/', 'Libraries'];
		edgeCount += f.dependsOn.length;
		libraries[key] = {
			key,
			name: `gen-${key}`,
			what: layer.what,
			layerId: layer.layerId,
			layerLabel: layer.layerLabel,
			layerIndex: layer.layerIndex,
			stratum: f.stratum,
			hubPath: `inputs.gen.lib.${f.stratum}.${key}`,
			depth: f.depth,
			dependsOn: f.dependsOn,
			transitiveDeps: f.transitiveDeps,
			directDependents: f.directDependents,
			dependents: f.dependents,
			featureHref,
			featureLabel,
			repoUrl: `https://github.com/sini/gen-${key}`,
		};
	}

	/** @type {ArchitectureGraph} */
	const graph = {
		schema: 'gen-architecture-graph-v2',
		pureNoNixpkgsLib: true,
		memberCount: rosterKeys.length,
		edgeCount,
		dependencyLayers,
		roleStrata,
		starters: STARTERS,
		libraries,
	};

	const errors = validateArchitectureGraph(graph);
	if (errors.length > 0) {
		throw new Error(`architecture-graph: validation failed:\n - ${errors.join('\n - ')}`);
	}
	return graph;
}

/** @param {string} [docsDir] */
function resolveDocsDir(docsDir) {
	if (docsDir) return docsDir;
	const cwd = process.cwd();
	if (existsSync(path.join(cwd, 'src/data/stackmap-layers.json'))) return cwd;
	const nested = path.join(cwd, 'docs');
	if (existsSync(path.join(nested, 'src/data/stackmap-layers.json'))) return nested;
	throw new Error(`architecture-graph: cannot locate src/data/stackmap-layers.json from cwd "${cwd}"`);
}

/**
 * Evaluate `docs/scripts/export-architecture-facts.nix` directly against the
 * current checkout with Nix (no unvalidated env override or checked-in JSON).
 * @param {string} resolvedDocs
 */
export function loadCanonicalNixFacts(resolvedDocs) {
	const nixFile = path.join(resolvedDocs, 'scripts/export-architecture-facts.nix');
	const raw = execFileSync('nix', ['eval', '--json', '--impure', '--file', nixFile], {
		encoding: 'utf8',
		stdio: ['ignore', 'pipe', 'pipe'],
	});
	return JSON.parse(raw);
}

/** @type {ArchitectureGraph | undefined} */
let cachedGraph;

/**
 * Derive the architecture graph at build time from Nix (`ci/lock-facts.nix` +
 * `gen.lib.roster`) and `stackmap-layers.json`.
 * @param {string} [docsDir]
 * @returns {ArchitectureGraph}
 */
export function architectureGraph(docsDir) {
	if (cachedGraph && !docsDir) return cachedGraph;
	const resolvedDocs = resolveDocsDir(docsDir);
	const stackmap = JSON.parse(
		readFileSync(path.join(resolvedDocs, 'src/data/stackmap-layers.json'), 'utf8'),
	);
	const nixFacts = loadCanonicalNixFacts(resolvedDocs);
	const built = assembleArchitectureGraph({ nixFacts, stackmap });
	if (!docsDir) cachedGraph = built;
	return built;
}
