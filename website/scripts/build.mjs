import { readFile, writeFile, mkdir, cp, rm } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = fileURLToPath(new URL('../', import.meta.url));
const release = JSON.parse(await readFile(path.join(root, 'release.json'), 'utf8'));
const apkPath = process.argv[2];
if (!apkPath) throw new Error('Usage: npm run build -- /absolute/path/to/KasKita.apk');
const apk = await readFile(apkPath);
if (createHash('sha256').update(apk).digest('hex') !== release.sha256 || apk.length !== release.bytes) {
  throw new Error('APK does not match release.json. Refusing to publish an unverified release.');
}
await rm(path.join(root, 'dist'), { recursive: true, force: true });
await mkdir(path.join(root, 'dist/_release'), { recursive: true });
await cp(path.join(root, 'public'), path.join(root, 'dist'), { recursive: true });
for (let offset = 0, index = 0; offset < apk.length; offset += release.chunkBytes, index++) {
  await writeFile(path.join(root, `dist/_release/${release.version}-${index}.bin`), apk.subarray(offset, offset + release.chunkBytes));
}
await writeFile(path.join(root, 'dist/release.json'), JSON.stringify(release, null, 2));
console.log(`Built website and verified KasKita ${release.version} (${apk.length} bytes).`);
