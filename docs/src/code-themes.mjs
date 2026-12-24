// @ts-check
// Expressive Code's themes, shared with the hero, which highlights the code it types with them.

// Code panels stay dark in both page modes, as on den's site. The light theme
// differs only in its type, so Expressive Code picks it on light palettes and
// the panel colours below still come from custom.css.
export const codeThemes = /** @type {const} */ (['dark', 'light']).map((type) => ({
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
