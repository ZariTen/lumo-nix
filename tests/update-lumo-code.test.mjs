import assert from 'node:assert/strict';
import { createHash, generateKeyPairSync, sign } from 'node:crypto';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { updateLumoCode } from '../scripts/update-lumo-code.mjs';

const { privateKey, publicKey } = generateKeyPairSync('ed25519');
const source = await readFile(new URL('../code.nix', import.meta.url), 'utf8');
const current = source.match(/^  version = "([^"]+)";$/m)[1];
const next = current.replace(/\d+$/, patch => String(BigInt(patch) + 1n));
const assets = ['lumo-x86_64-unknown-linux-musl.tar.gz', 'lumo-aarch64-unknown-linux-musl.tar.gz'];
const pinned = Array.from(source.matchAll(/target = "([^"]+)";\s+hash = "sha256-([^"]+)";/g),
  ([, target, hash]) => `${Buffer.from(hash, 'base64').toString('hex')}  lumo-${target}.tar.gz`);
const digests = assets.map(asset => createHash('sha256').update(asset).digest());
const entries = assets.map((asset, i) => `${digests[i].toString('hex')}  ${asset}`);
const sri = digests.map(digest => `sha256-${digest.toString('base64')}`);

function signed(version = next, records = entries) {
  const manifest = Buffer.from(['lumo-code release v1', `version ${version}`, ...records, ''].join('\n'));
  return { manifest, signature: sign(null, manifest, privateKey) };
}

async function fixture(t, release = signed()) {
  const directory = await mkdtemp(join(tmpdir(), 'lumo-code-update-test-'));
  t.after(() => rm(directory, { recursive: true, force: true }));
  const packagePath = join(directory, 'code.nix');
  const outputPath = join(directory, 'github-output');
  await writeFile(packagePath, source);
  return {
    packagePath, outputPath, publicKey, log() {},
    fetchRelease: async () => release,
    prefetch: async () => assert.fail('Unexpected archive download'),
  };
}

async function assertUnchanged(options, expected = source) {
  assert.equal(await readFile(options.packagePath, 'utf8'), expected);
  await assert.rejects(readFile(options.outputPath), { code: 'ENOENT' });
}

test('writes only the version and both verified hashes, fetched from versioned Proton URLs', async t => {
  const options = await fixture(t);
  const downloads = [];
  const result = await updateLumoCode({
    ...options,
    prefetch: async (url, hash) => downloads.push([url, hash]),
  });
  assert.deepEqual(downloads.sort(), assets.map((asset, i) => [
    `https://lumo.protondownload.com/code/${next}/${asset}`, sri[i],
  ]).sort());
  assert.deepEqual(result, { changed: true, version: next });
  let i = 0;
  assert.equal(await readFile(options.packagePath, 'utf8'), source
    .replace(`version = "${current}"`, `version = "${next}"`)
    .replaceAll(/(?<=hash = ")sha256-[^"]+/g, () => sri[i++]));
  assert.equal(await readFile(options.outputPath, 'utf8'), `changed=true\nversion=${next}\n`);
});

test('rejects a changed checksum for a previously pinned release', async t => {
  const options = await fixture(t, signed(current));
  await assert.rejects(updateLumoCode(options), /checksum mismatch/);
  await assertUnchanged(options);
});

for (const version of [current, '0.0.0']) {
  test(`skips archive downloads for current or older version ${version}`, async t => {
    const options = await fixture(t, signed(version, version === current ? pinned : entries));
    assert.deepEqual(await updateLumoCode(options), { changed: false, version: current });
    assert.equal(await readFile(options.packagePath, 'utf8'), source);
    assert.equal(await readFile(options.outputPath, 'utf8'), `changed=false\nversion=${current}\n`);
  });
}

test('rejects a tampered manifest before parsing or writing', async t => {
  const release = signed();
  release.manifest[0] ^= 1;
  const options = await fixture(t, release);
  await assert.rejects(updateLumoCode(options), /signature/i);
  await assertUnchanged(options);
});

for (const [description, release] of [
  ['pre-release', signed(`${next}-beta.1`)],
  ['malformed version', signed(`0${next}`)],
  ['missing ARM archive', signed(next, entries.slice(0, 1))],
  ['duplicate checksum', signed(next, [...entries, entries[0]])],
  ['invalid checksum', signed(next, [entries[0], `invalid  ${assets[1]}`])],
]) {
  test(`rejects a signed manifest with ${description}`, async t => {
    const options = await fixture(t, release);
    await assert.rejects(updateLumoCode(options), /manifest/i);
    await assertUnchanged(options);
  });
}

test('leaves both pins untouched if one archive cannot be verified', async t => {
  const options = await fixture(t);
  await assert.rejects(updateLumoCode({
    ...options,
    prefetch: async url => {
      if (url.endsWith(assets[1])) throw new Error('archive hash mismatch');
    },
  }), /archive hash mismatch/);
  await assertUnchanged(options);
});

test('fails closed if the pin layout stops matching the expected platform', async t => {
  const options = await fixture(t);
  const modified = source.replace('aarch64-unknown-linux-musl', 'unexpected-target');
  await writeFile(options.packagePath, modified);
  await assert.rejects(updateLumoCode(options), /code\.nix layout/);
  await assertUnchanged(options, modified);
});
