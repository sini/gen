// @ts-check
import { fileURLToPath } from 'node:url';
import { defineConfig, fontProviders } from 'astro/config';
import starlight from '@astrojs/starlight';

import mermaid from 'astro-mermaid';
import starlightLinksValidator from 'starlight-links-validator';
import { unified } from '@astrojs/markdown-remark';
import { codeImport } from 'remark-code-import';
import remarkMath from 'remark-math';
import rehypeKatex from 'rehype-katex';
import { wholeTokenTextMarkers } from './src/ec-whole-token-markers.mjs';

// The repository root, one level above docs/. Code fences cite library sources
// relative to it, which live outside the Astro project.
const repoRoot = fileURLToPath(new URL('..', import.meta.url));

// remark-code-import declares its transformer as returning `Promise<void[]>`,
// which unified's `Plugin` return type does not admit. The plugin is a valid
// remark plugin — the assertion is confined to that declaration mismatch rather
// than applied to the plugin list, so a genuinely wrong entry there still fails.
const codeImportPlugin = /** @type {import('@astrojs/markdown-remark').RemarkPlugin} */ (
	/** @type {unknown} */ (codeImport)
);

// Code panels stay dark in both page modes, as on den's site. The light theme
// differs only in its type, so Expressive Code picks it on light palettes and
// the panel colours below still come from custom.css.
const codeThemes = /** @type {const} */ (['dark', 'light']).map((type) => ({
	name: `gen-${type}`,
	type,
	colors: {
		'editor.background': type === 'dark' ? '#080b11' : '#0e1420',
		'editor.foreground': '#d6dce8',
	},
	settings: [
		{ scope: ['keyword', 'storage', 'constant'], settings: { foreground: '#8fb0ff' } },
		{ scope: ['variable', 'entity.name.function'], settings: { foreground: '#7dd3c0' } },
		{ scope: ['string'], settings: { foreground: '#a6d189' } },
		{ scope: ['comment'], settings: { foreground: '#747e92', fontStyle: 'italic' } },
		{ scope: ['punctuation'], settings: { foreground: '#9aa4b6' } },
	],
}));

// https://astro.build/config
export default defineConfig({
	// Served from an apex domain, so no `base` path. This is what canonical URLs,
	// the sitemap and Open Graph tags are built against; leaving it unset makes
	// all three either relative or absent.
	site: 'https://gen.wtf',
	// `markdown.remarkPlugins` / `rehypePlugins` are the deprecated path now that
	// Sätteri is Astro's default processor; the remark pipeline is opted into
	// explicitly through `unified()`.
	markdown: {
		processor: unified({
			remarkPlugins: [
				// Code fences cite real source instead of carrying a copy:
				//   ```nix file=<rootDir>/lib/compose.nix#L10-L24
				// A snippet copied by hand goes stale silently, and a docs site whose
				// examples no longer match the library is worse than one with none.
				// This way a rename or a refactor fails the build.
				[codeImportPlugin, { rootDir: repoRoot, allowImportingFromOutside: true, removeRedundantIndentations: true }],
				// gen's documentation argues from algebra, so the notation has to render.
				remarkMath,
			],
			rehypePlugins: [rehypeKatex],
		}),
	},
	// Weights must cover every weight the stylesheets actually request. Without
	// them only 400 is fetched and the browser synthesises the rest by thickening
	// the 400 glyphs, which reads as blur, most visibly in the sidebar.
	fonts: [
		{
			provider: fontProviders.google(),
			name: "Inter",
			cssVariable: "--font-inter",
			weights: [400, 500, 600, 700, 800],
			styles: ["normal"],
		},
		{
			provider: fontProviders.google(),
			name: "JetBrains Mono",
			cssVariable: "--font-jetbrains-mono",
			weights: [400, 500, 600],
			styles: ["normal", "italic"],
		},
	],
	integrations: [
		// Diagrams read the palette directly instead of carrying their own colour
		// scheme. astro-mermaid's autoTheme only ever picks from {light:'default',
		// dark:'dark'} and falls back to the configured base, so a themed base
		// clashes with whatever palette is active ('forest' rendered green on
		// gruvbox brown). Disabling it and styling the 'base' theme through
		// themeCSS means the SVG resolves --sl-color-* at paint time, so diagrams
		// also recolour on a palette switch with no re-render.
		mermaid({
			theme: 'base',
			autoTheme: false,
			mermaidConfig: {
				themeCSS: [
					'.node rect, .node circle, .node ellipse, .node polygon, .node path {',
					'  fill: color-mix(in srgb, var(--sl-color-accent) 12%, var(--sl-color-bg)) !important;',
					'  stroke: color-mix(in srgb, var(--sl-color-accent) 55%, transparent) !important;',
					'}',
					'.node .label, .nodeLabel, .node text { color: var(--sl-color-white) !important; fill: var(--sl-color-white) !important; }',
					'.edgePath .path, .flowchart-link, .messageLine0, .messageLine1 { stroke: var(--sl-color-gray-3) !important; }',
					'.arrowheadPath, marker path, defs marker path { fill: var(--sl-color-gray-3) !important; stroke: none !important; }',
					'.edgeLabel, .edgeLabel p { background: var(--sl-color-bg) !important; color: var(--sl-color-gray-2) !important; fill: var(--sl-color-bg) !important; }',
					'.edgeLabel .label text, .edgeLabel text { fill: var(--sl-color-gray-2) !important; }',
					'.cluster rect { fill: color-mix(in srgb, var(--sl-color-accent) 5%, var(--sl-color-bg)) !important; stroke: var(--sl-color-hairline-light) !important; }',
					'.cluster text, .cluster .label { fill: var(--sl-color-gray-2) !important; color: var(--sl-color-gray-2) !important; }',
				].join('\n'),
			},
		}),
		starlight({
			title: 'gen',
			expressiveCode: {
				themes: codeThemes,
				plugins: [wholeTokenTextMarkers()],
				styleOverrides: {
					frames: {
						// The light code theme would draw the dots dark on the dark title bar.
						terminalTitlebarDotsForeground: '#d6dce8',
						terminalTitlebarDotsOpacity: '0.4',
					},
				},
			},
			// A broken cross-reference is the failure this site is most exposed to:
			// it renders as ordinary text, so nothing about the page says the link
			// went nowhere. Fail the build on one instead.
			plugins: [
				starlightLinksValidator({
					errorOnRelativeLinks: false,
					errorOnLocalLinks: false,
				}),
			],
			social: [
				{ icon: 'github', label: 'GitHub', href: 'https://github.com/sini/gen' }
			],
			// Starlight's own sidebar: a collapsible tree. A custom tab switcher
			// used to live here, where picking a tab silently replaced the panel
			// below it — clicking navigation should expand it or go somewhere, not
			// reshuffle a region you are not looking at.
			sidebar: [
				{
					label: 'Gen',
					items: [
						{ label: 'Overview', slug: 'overview' },
						{ label: 'Roadmap', slug: 'roadmap' },
						{ label: 'History', slug: 'history' },
					],
				},
				{
					label: 'Understand',
					items: [
						{ label: 'Core Concepts', slug: 'understand/core-concepts' },
						{ label: 'Your Configuration as a Graph', slug: 'understand/graph' },
						{ label: 'Reusable Features', slug: 'understand/features' },
						{ label: 'Stable Identity for Everything', slug: 'understand/identity' },
						{ label: 'An Enhanced Module Type System', slug: 'understand/module-types' },
						{ label: 'Automatic Argument Injection', slug: 'understand/argument-injection' },
						{ label: 'Rules That Add Relationships', slug: 'understand/rules' },
						{ label: 'Values Computed on Demand', slug: 'understand/on-demand' },
						{ label: 'Rebuilding Only What Changed', slug: 'understand/incremental' },
						{ label: 'Which Tool for Which Job', slug: 'understand/choosing' },
					],
				},
				{
					label: 'Features',
					items: [
						{ label: 'Graphs and Queries', slug: 'features/graphs' },
						{ label: 'Typed Configuration', slug: 'features/configuration' },
						{ label: 'Kinds, Registries and Identity', slug: 'features/registries' },
						{ label: 'Aspects', slug: 'features/aspects' },
						{ label: 'Rules', slug: 'features/rules' },
						{ label: 'Evaluation', slug: 'features/evaluation' },
						{ label: 'Incremental Rebuild', slug: 'features/incremental' },
						{ label: 'Delivery', slug: 'features/delivery' },
						{ label: 'Inspection', slug: 'features/inspection' },
					],
				},
				{
					label: 'Building with gen',
					items: [
						{ label: 'Getting Started', slug: 'guides/getting-started' },
						{ label: 'Add gen to a Flake', slug: 'guides/flake' },
						{ label: 'Your First Graph', slug: 'guides/first-graph' },
						{ label: 'From an Aspect to a NixOS System', slug: 'guides/aspects-to-nixos' },
						{ label: 'Coming From the Module System', slug: 'guides/from-module-system' },
						{ label: 'den, a Framework Built on gen', slug: 'guides/den-on-gen' },
					],
				},
				{
					label: 'Examples',
					items: [
						{ label: 'A Small Deployment', slug: 'examples/small-deployment' },
						{ label: 'A Web Platform', slug: 'examples/web-platform' },
					],
				},
				{
					label: 'Reference',
					items: [
						{ label: 'Terminology', slug: 'reference/terminology' },
						{ label: 'Libraries', slug: 'reference/libraries' },
						{ label: 'Tooling', slug: 'reference/tooling' },
						{ label: 'Reading List', slug: 'reference/reading-list' },
						{ label: 'Papers', slug: 'reference/papers' },
						// One page per paper we have written a reading of. Autogenerated
						// because the list grows with the archive, and a hand-kept copy
						// here would be a second place for it to fall out of step.
						{
							label: 'Paper Summaries',
							collapsed: true,
							items: [{ autogenerate: { directory: 'reference/papers' } }],
						},
					],
				},
				{
					label: 'Trust',
					items: [
						{ label: 'Trust', slug: 'trust' },
						{ label: 'Benchmarks', slug: 'benchmarks' },
					],
				},
			],
			components: {
				Head: './src/components/Head.astro',
				Header: './src/components/Header.astro',
				Hero: './src/components/Hero.astro',
				PageFrame: './src/components/PageFrame.astro',
				MobileTableOfContents: './src/components/MobileTableOfContents.astro',
				Footer: './src/components/Footer.astro',
				ThemeProvider: './src/components/ThemeProvider.astro',
				ThemeSelect: './src/components/ThemeSelect.astro',
			},
			editLink: {
				baseUrl: 'https://github.com/sini/gen/edit/main/docs/',
			},
			customCss: [
				// KaTeX ships its own stylesheet; rehype-katex only emits the markup.
				'katex/dist/katex.min.css',
				'./src/styles/layout.css',
				'./src/styles/custom.css'
			],
		}),
	],
});
