import { execFile } from 'node:child_process';
import { createPublicKey, verify } from 'node:crypto';
import { appendFile, readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

const exec = promisify(execFile);
const releases = 'https://lumo.protondownload.com/code';
// Proton's Ed25519 release key, pinned from ProtonLumo/lumo-code's install.sh.
const releaseKey = createPublicKey(`-----BEGIN PUBLIC KEY-----
MCowBQYDK2VwAyEAMNuQBt3lplOuLjQdGUxvpaNRtXuUTF6HNeZA8OYJp90=
-----END PUBLIC KEY-----`);
const targets = {
  'x86_64-linux': 'x86_64-unknown-linux-musl',
  'aarch64-linux': 'aarch64-unknown-linux-musl',
};
const stableVersion = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/;
const versionPin = /^  version = "([^"]+)";$/gm;
const assetName = target => `lumo-${target}.tar.gz`;

async function fetchLatestRelease() {
  async function fetchFile(name) {
    const response = await fetch(`${releases}/latest/${name}`, { signal: AbortSignal.timeout(30_000) });
    if (!response.ok) throw new Error(`${name}: Proton release feed returned HTTP ${response.status}`);
    return Buffer.from(await response.arrayBuffer());
  }
  const [manifest, signature] = await Promise.all([fetchFile('release.txt'), fetchFile('release.txt.sig')]);
  return { manifest, signature };
}

async function prefetchArchive(url, hash) {
  await exec('nix', ['store', 'prefetch-file', '--expected-hash', hash, url], { timeout: 180_000 });
}

function readSignedRelease({ manifest, signature }, publicKey) {
  if (!verify(null, manifest, publicKey, signature)) {
    throw new Error('Invalid Lumo Code release signature');
  }
  const [header, versionLine, ...records] = manifest.toString('utf8').trimEnd().split(/\r?\n/);
  const version = versionLine?.match(/^version (\S+)$/)?.[1];
  if (header !== 'lumo-code release v1' || !version || !stableVersion.test(version)) {
    throw new Error('Invalid Lumo Code release manifest: expected a stable major.minor.patch version');
  }
  const hashes = new Map();
  for (const record of records) {
    const entry = record.match(/^([a-f0-9]{64})  ([\w.-]+)$/);
    if (!entry || hashes.has(entry[2])) {
      throw new Error('Invalid Lumo Code release manifest: malformed or duplicate archive checksum');
    }
    const [, hex, asset] = entry;
    hashes.set(asset, `sha256-${Buffer.from(hex, 'hex').toString('base64')}`);
  }
  for (const target of Object.values(targets)) {
    if (!hashes.has(assetName(target))) {
      throw new Error(`Invalid Lumo Code release manifest: missing ${assetName(target)}`);
    }
  }
  return { version, hashes };
}

export async function updateLumoCode({
  packagePath = fileURLToPath(new URL('../code.nix', import.meta.url)),
  outputPath = process.env.GITHUB_OUTPUT,
  fetchRelease = fetchLatestRelease,
  prefetch = prefetchArchive,
  publicKey = releaseKey,
  log = console.log,
} = {}) {
  const source = await readFile(packagePath, 'utf8');
  const versions = [...source.matchAll(versionPin)];
  const current = versions[0]?.[1];
  const pins = Object.entries(targets).map(([system, target]) => {
    const pin = new RegExp(`^(    ${system} = \\{\n      target = "${target}";\n      hash = ")[^"]+(";\n    \\};)$`, 'gm');
    return { pin, asset: assetName(target) };
  });
  if (versions.length !== 1 || !stableVersion.test(current) ||
      pins.some(({ pin }) => [...source.matchAll(pin)].length !== 1)) {
    throw new Error('Unexpected code.nix layout: require one version and one hash per Linux target');
  }

  const { version, hashes } = readSignedRelease(await fetchRelease(), publicKey);
  let updated = source.replace(versionPin, `  version = "${version}";`);
  for (const { pin, asset } of pins) {
    updated = updated.replace(pin, (_, prefix, suffix) => `${prefix}${hashes.get(asset)}${suffix}`);
  }
  if (version === current && updated !== source) {
    throw new Error(`Lumo Code ${version} checksum mismatch: review the signed release before changing pinned hashes`);
  }
  const currentParts = current.split('.').map(BigInt);
  const firstDifference = version.split('.').map((part, i) => BigInt(part) - currentParts[i])
    .find(difference => difference !== 0n);
  if (firstDifference === undefined || firstDifference < 0n) {
    if (outputPath) await appendFile(outputPath, `changed=false\nversion=${current}\n`);
    log(`Lumo Code ${current} is already current; feed reports ${version}`);
    return { changed: false, version: current };
  }

  await Promise.all(pins.map(({ asset }) => prefetch(`${releases}/${version}/${asset}`, hashes.get(asset))));
  await writeFile(packagePath, updated);
  if (outputPath) await appendFile(outputPath, `changed=true\nversion=${version}\n`);
  log(`Updated Lumo Code to ${version}`);
  return { changed: true, version };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  updateLumoCode().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
