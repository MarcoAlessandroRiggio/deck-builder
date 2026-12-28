// Mette in build/site solo ciò che va pubblicato.
import { cp, mkdir, rm } from "node:fs/promises";
const root = new URL("..", import.meta.url);
const site = new URL("build/site/", root);
await rm(site, { recursive: true, force: true });
await mkdir(site, { recursive: true });
for (const file of ["index.html", "style.css"]) await cp(new URL(file, root), new URL(file, site));
await cp(new URL("build/js/src", root), new URL("js", site), { recursive: true });
