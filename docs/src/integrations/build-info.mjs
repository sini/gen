// @ts-check
// Writes /build.json into the built site: the source commit, whether the tree
// carried uncommitted changes, and the build time. A deploy or a manual sync is
// then checked by reading the live site's own record of what it serves
// (`docs/scripts/verify-live-build.sh <url> <sha>`), not by trusting that the
// last upload was the intended one.
//
// Nothing else in the output reads these values, so two builds of one commit
// produce byte-identical pages and differ only in build.json's `builtAt`.
import { execFileSync } from 'node:child_process';
import { writeFile } from 'node:fs/promises';

// Run from the build's working directory (docs/); git resolves the repository
// from there, and `status --porcelain` reports the whole tree, library sources
// included, since the pages import code from them.
/** @param {string[]} args */
function git(args) {
	return execFileSync('git', args, {
		encoding: 'utf8',
		stdio: ['ignore', 'pipe', 'pipe'],
	});
}

/** @returns {import('astro').AstroIntegration} */
export default function buildInfo() {
	/** @type {{ commit: string, dirty: boolean } | undefined} */
	let source;
	return {
		name: 'gen-build-info',
		hooks: {
			// Read before the build writes anything, so the build's own output
			// cannot mark the tree dirty. A build that cannot name its commit fails
			// here rather than publishing a build.json that claims nothing.
			'astro:build:start': () => {
				let commit;
				let status;
				try {
					commit = git(['rev-parse', 'HEAD']).trim();
					status = git(['status', '--porcelain']);
				} catch (e) {
					throw new Error(`build-info: cannot read the source commit with git: ${e instanceof Error ? e.message : e}`);
				}
				if (!/^[0-9a-f]{40}$/.test(commit)) {
					throw new Error(`build-info: git rev-parse HEAD returned '${commit}', not a 40-hex commit`);
				}
				source = { commit, dirty: status.length > 0 };
			},
			'astro:build:done': async ({ dir, logger }) => {
				if (!source) {
					throw new Error('build-info: astro:build:done ran without astro:build:start');
				}
				const info = { ...source, builtAt: new Date().toISOString() };
				await writeFile(new URL('build.json', dir), `${JSON.stringify(info, null, 2)}\n`);
				logger.info(`build.json: ${info.commit}${info.dirty ? ' (dirty)' : ''} at ${info.builtAt}`);
			},
		},
	};
}
