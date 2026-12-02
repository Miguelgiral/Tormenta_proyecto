const http = require("node:http");
const fs = require("node:fs");
const path = require("node:path");

const apiPort = Number(process.env.HALLEY_API_PORT || 8080);
const webPort = Number(process.env.HALLEY_WEB_PORT || 3000);
const publicDirectory = path.join(__dirname, "public");

const server = http.createServer((request, response) => {
  const pathname = new URL(
    request.url,
    `http://127.0.0.1:${webPort}`
  ).pathname;

  if (pathname.startsWith("/api/")) {
    const proxy = http.request(
      {
        hostname: "127.0.0.1",
        port: apiPort,
        path: request.url,
        method: request.method,
        headers: {
          ...request.headers,
          host: `127.0.0.1:${apiPort}`
        }
      },
      (upstream) => {
        response.writeHead(upstream.statusCode, upstream.headers);
        upstream.pipe(response);
        upstream.on("error", () => response.destroy());
      }
    );

    proxy.setTimeout(15000, () => proxy.destroy());

    proxy.on("error", () => {
      if (!response.headersSent) {
        response.writeHead(502, {
          "Content-Type": "application/json; charset=utf-8"
        });
        response.end(JSON.stringify({
          status: "error",
          message: "La API Java no está disponible."
        }));
      } else {
        response.destroy();
      }
    });

    request.on("aborted", () => proxy.destroy());
    request.pipe(proxy);
    return;
  }

  const files = {
    "/": ["index.html", "text/html; charset=utf-8"],
    "/index.html": ["index.html", "text/html; charset=utf-8"],
    "/elm.js": ["elm.js", "application/javascript; charset=utf-8"],
    "/report.html": ["report.html", "text/html; charset=utf-8"],
    "/report.js": ["report.js", "application/javascript; charset=utf-8"],
    "/investigation.html": ["investigation.html", "text/html; charset=utf-8"],
    "/investigation.js": ["investigation.js", "application/javascript; charset=utf-8"],
    "/corrections.html": ["corrections.html", "text/html; charset=utf-8"],
    "/corrections.js": ["corrections.js", "application/javascript; charset=utf-8"]
  };

  const file = Object.hasOwn(files, pathname) ? files[pathname] : null;

  if (!file) {
    response.writeHead(404);
    response.end("Recurso inexistente");
    return;
  }

  if (request.method !== "GET" && request.method !== "HEAD") {
    response.writeHead(405, { Allow: "GET, HEAD" });
    response.end();
    return;
  }

  fs.readFile(path.join(publicDirectory, file[0]), (error, content) => {
    if (error) {
      response.writeHead(500, {
        "Content-Type": "text/plain; charset=utf-8"
      });
      response.end(
        "No se encontró la interfaz. Ejecuta npm.cmd run build."
      );
      return;
    }

    response.writeHead(200, {
      "Content-Type": file[1],
      "Cache-Control": "no-store"
    });

    response.end(request.method === "HEAD" ? undefined : content);
  });
});

server.on("error", (error) => {
  console.error("No se pudo iniciar la interfaz:", error.message);
  process.exitCode = 1;
});

server.listen(webPort, "127.0.0.1", () => {
  console.log(`Interfaz: http://127.0.0.1:${webPort}`);
});