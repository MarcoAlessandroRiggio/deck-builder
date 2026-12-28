// Server locale: `/` è il sito vero (senza `/broker`), `/demo` la schermata con mazzi inventati.
// La Content-Security-Policy è quella di `deck-builder-infra`, così gli errori si vedono subito.
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
const root = new URL("../build/", import.meta.url);
const types = { html: "text/html", css: "text/css", js: "text/javascript" };
const csp = "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' https://raw.githubusercontent.com; "
  + "connect-src 'self' https://discord.com https://api.sorcerytcg.com https://dynamodb.eu-central-1.amazonaws.com; "
  + "manifest-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";
const port = Number(process.env.PORT ?? 5180);
createServer(async (request, response) => {
  let path = new URL(request.url, "http://localhost").pathname;
  try {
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
