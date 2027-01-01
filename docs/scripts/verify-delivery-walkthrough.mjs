#!/usr/bin/env node
/**
 * Verify the build-time Nix-evaluated declaration-to-delivery walkthrough:
 *   - Real emitted provenance (winners, priority, defs) for default (8080) & override (8443)
 *   - Exact realized output agreement across nixos, terranix, and kubernetes
 *   - Synthetic red controls (missing provenance, mismatched port, host-path leak)
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { deliveryWalkthrough, validateDeliveryWalkthrough } from '../src/delivery-walkthrough.mjs';

const docsRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const data = deliveryWalkthrough(docsRoot);

assert.deepEqual(validateDeliveryWalkthrough(data), []);
assert.equal(data.variants.default.apiPort, 8080);
assert.equal(data.variants.default.provenance.priority, 1000);
assert.deepEqual(
	data.variants.default.provenance.winners.map((w) => w.file),
	['/services/defaults.nix'],
);

assert.equal(data.variants.override.apiPort, 8443);
assert.equal(data.variants.override.provenance.priority, 100);
assert.deepEqual(
	data.variants.override.provenance.winners.map((w) => w.file),
	['/services/tls-override.nix'],
);
assert.equal(data.variants.override.provenance.defs.length, 2);
assert.equal(
	data.variants.override.targets.nixos.output.services.nginx.virtualHosts.api.listen[0].port,
	8443,
);
assert.equal(
	data.variants.override.targets.terranix.output.resource.aws_security_group_rule.api.to_port,
	8443,
);
assert.equal(
	data.variants.override.targets.kubernetes.output.services.api.spec.ports[0].port,
	8443,
);

// Synthetic red controls
const badPort = structuredClone(data);
badPort.variants.override.targets.nixos.boundNode.port = 9999;
assert.ok(validateDeliveryWalkthrough(badPort).some((m) => m.includes('boundNode.port')));

const leak = structuredClone(data);
leak.variants.default.provenance.winners[0].file = '/home/synthetic/defaults.nix';
assert.ok(validateDeliveryWalkthrough(leak).some((m) => m.includes('host home path')));

const noWinners = structuredClone(data);
noWinners.variants.default.provenance.winners = [];
assert.ok(validateDeliveryWalkthrough(noWinners).some((m) => m.includes('provenance winners')));

console.log(
	'PASS: delivery walkthrough verified (real Nix eval, 2 variants x 3 targets, emitted provenance winners/priority/defs, red controls=3/3).',
);
