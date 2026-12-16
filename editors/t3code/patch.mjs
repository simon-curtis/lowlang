import { closeSync, copyFileSync, createReadStream, createWriteStream, openSync, readFileSync, readSync, renameSync, rmSync, statSync } from "node:fs";
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { once } from "node:events";

const blockSize = 4 * 1024 * 1024;
const assetsPath = ["apps", "server", "dist", "client", "assets"];
const extensionAnchor = "rel:`rel`,rs:`rust`";
const registryAnchor = "{id:`rust`,name:`Rust`,";
const pickerAnchor = "{id:`rust`,label:`Rust`}";

const options = parseArgs(process.argv.slice(2));
const archive = join(options.resources, "server.asar");

if (options.output === archive && t3CodeIsRunning()) {
  console.error("Quit T3 Code first: it serves its client from server.asar.");
  process.exit(1);
}

const asar = readArchive(archive);
const assets = folder(asar.header, assetsPath);
const grammar = grammarModule();
const changes = patchAssets(asar, assets, grammar.name);

if (changes === null) {
  console.log("server.asar already highlights Low.");
  process.exit(0);
}

if (![...changes.values()].some((bytes) => bytes.includes(grammar.name))) {
  console.error("No Shiki language registry found: this T3 Code release needs a new anchor in patch.mjs.");
  process.exit(1);
}

changes.set(grammar.name, grammar.bytes);
await writeArchive(asar, assets, changes, options.output);
if (options.output === archive) {
  rmSync(options.cache, { recursive: true, force: true });
}
console.log(`Patched ${[...changes.keys()].join(", ")} into ${options.output}.`);

function parseArgs(args) {
  const named = Object.fromEntries(args.map((arg) => arg.split("=")).map(([key, value]) => [key.replace(/^--/, ""), value]));
  const resources = named.resources ?? join(process.env.LOCALAPPDATA, "Programs", "t3code", "resources");
  return {
    resources,
    output: named.output ?? join(resources, "server.asar"),
    cache: named.cache ?? join(process.env.APPDATA, "t3code-v2", "Cache"),
  };
}

function t3CodeIsRunning() {
  const tasks = execFileSync("tasklist", ["/fo", "csv", "/nh"], { encoding: "utf8" });
  return tasks.includes('"T3 Code');
}

function readArchive(path) {
  const fd = openSync(path, "r");
  const prefix = Buffer.alloc(16);
  readSync(fd, prefix, 0, 16, 0);
  const headerLength = prefix.readUInt32LE(12);
  const json = Buffer.alloc(headerLength);
  readSync(fd, json, 0, headerLength, 16);
  return { path, fd, header: JSON.parse(json.toString("utf8")), dataStart: 8 + prefix.readUInt32LE(4), size: statSync(path).size };
}

function folder(header, path) {
  return path.reduce((node, name) => node.files[name], header).files;
}

function grammarModule() {
  const source = join(dirname(fileURLToPath(import.meta.url)), "..", "vscode", "syntaxes", "low.tmLanguage.json");
  const { $schema, ...grammar } = JSON.parse(readFileSync(source, "utf8"));
  const text = `export default [Object.freeze(${JSON.stringify({ ...grammar, name: "low", displayName: "Low" })})];\n`;
  const bytes = Buffer.from(text, "utf8");
  return { name: `low-${sha256(bytes).slice(0, 8)}.js`, bytes };
}

function patchAssets(asar, assets, grammarName) {
  const changes = new Map();
  for (const [name, entry] of Object.entries(assets)) {
    if (!name.endsWith(".js") || entry.files || entry.unpacked) continue;
    const text = readEntry(asar, entry).toString("utf8");
    if (text.includes("{id:`low`,name:`Low`,import:")) return null;
    const patched = text
      .replace(registryAnchor, `{id:\`low\`,name:\`Low\`,import:(()=>import(\`./${grammarName}\`))},${registryAnchor}`)
      .replace(pickerAnchor, `{id:\`low\`,label:\`Low\`},${pickerAnchor}`)
      .replace(extensionAnchor, "rel:`rel`,low:`low`,rs:`rust`");
    if (patched !== text) changes.set(name, Buffer.from(patched, "utf8"));
  }
  return changes;
}

function readEntry(asar, entry) {
  const bytes = Buffer.alloc(entry.size);
  readSync(asar.fd, bytes, 0, entry.size, asar.dataStart + Number(entry.offset));
  return bytes;
}

async function writeArchive(asar, assets, changes, output) {
  let offset = asar.size - asar.dataStart;
  for (const [name, bytes] of changes) {
    assets[name] = { size: bytes.length, offset: String(offset), integrity: integrity(bytes) };
    offset += bytes.length;
  }
  const temporary = `${output}.tmp`;
  const out = createWriteStream(temporary);
  out.write(headerPickle(asar.header));
  const body = createReadStream(null, { fd: asar.fd, start: asar.dataStart, autoClose: false });
  for await (const chunk of body) {
    if (!out.write(chunk)) await once(out, "drain");
  }
  for (const bytes of changes.values()) out.write(bytes);
  out.end();
  await once(out, "finish");
  closeSync(asar.fd);
  if (output === asar.path) copyFileSync(asar.path, `${asar.path}.bak`);
  renameSync(temporary, output);
}

function headerPickle(header) {
  const json = Buffer.from(JSON.stringify(header), "utf8");
  const padded = Math.ceil(json.length / 4) * 4;
  const pickle = Buffer.alloc(16 + padded);
  pickle.writeUInt32LE(4, 0);
  pickle.writeUInt32LE(8 + padded, 4);
  pickle.writeUInt32LE(4 + padded, 8);
  pickle.writeUInt32LE(json.length, 12);
  json.copy(pickle, 16);
  return pickle;
}

function integrity(bytes) {
  const blocks = [];
  for (let start = 0; start < bytes.length; start += blockSize) blocks.push(sha256(bytes.subarray(start, start + blockSize)));
  return { algorithm: "SHA256", hash: sha256(bytes), blockSize, blocks };
}

function sha256(bytes) {
  return createHash("sha256").update(bytes).digest("hex");
}
