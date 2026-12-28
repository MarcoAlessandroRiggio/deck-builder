// Mette in build/site solo ciò che va pubblicato.
import { createHash } from "node:crypto";
import { cp, mkdir, readdir, readFile, rm, writeFile } from "node:fs/promises";
import { csp } from "./csp.mjs";
const root = new URL("..", import.meta.url);
const site = new URL("build/site/", root);
await rm(site, { recursive: true, force: true });
await mkdir(site, { recursive: true });
for (const file of ["index.html", "style.css"]) await cp(new URL(file, root), new URL(file, site));
await cp(new URL("build/js/src", root), new URL("js", site), { recursive: true });

// Il service worker conosce ogni file con la sua impronta; se cambia qualcosa cambia anche lui, e il browser se ne accorge.
const hash = (data, encoding) => createHash("sha256").update(data).digest(encoding);
const names = (await readdir(site, { recursive: true, withFileTypes: true })).filter((entry) => entry.isFile())
  .map((entry) => `${entry.parentPath}/${entry.name}`.slice(site.pathname.length - 1).replace(/^\/*/, "/")).sort();
const files = {};
for (const name of names) files[name] = `sha256-${hash(await readFile(new URL(`.${name}`, site)), "base64")}`;
const worker = await readFile(new URL("sw.js", root), "utf8");
const list = JSON.stringify(files, null, 2);
await writeFile(new URL("sw.js", site),
  worker.replace("__VERSION__", hash(worker + list + csp, "hex").slice(0, 16)).replace("__FILES__", () => list));
