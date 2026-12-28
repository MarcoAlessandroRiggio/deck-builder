// Server locale: `/` è il sito vero (senza `/broker`), `/demo` la schermata con mazzi inventati.
// Il service worker c'è solo con `OFFLINE=1`: altrimenti terrebbe la versione vecchia mentre si lavora.
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { csp } from "./csp.mjs";
const root = new URL("../build/", import.meta.url);
const types = { html: "text/html", css: "text/css", js: "text/javascript" };
const port = Number(process.env.PORT ?? 5180);
createServer(async (request, response) => {
  let path = new URL(request.url, "http://localhost").pathname;
  try {
    if (path === "/sw.js" && !process.env.OFFLINE) throw new Error("senza service worker");
    let body;
    if (path === "/" || path === "/demo") {
      body = await readFile(new URL("site/index.html", root), "utf8");
      if (path === "/demo") body = body.replace("/js/main.js", "/demo/dev/demo.js");
      path = "/index.html";
    } else {
      body = await readFile(path.startsWith("/demo/") ? new URL(`js/${path.slice(6)}`, root) : new URL(`site${path}`, root));
    }
    response.writeHead(200, {
      "Content-Type": `${types[path.split(".").at(-1)] ?? "application/octet-stream"}; charset=utf-8`,
      "Content-Security-Policy": csp, "Cache-Control": "no-store",
    }).end(body);
  } catch {
    response.writeHead(404).end();
  }
}).listen(port, "127.0.0.1", () => console.log(`http://localhost:${port}/demo`));
