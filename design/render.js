// Renders design/poster.html without a web server: requests to http://poster.local are
// answered from the design folder, so the canvas can read the image.
const { chromium } = require("playwright-core");
const fs = require("fs"), path = require("path");
const dir = process.argv[2], out = process.argv[3];
(async () => {
  const b = await chromium.launch({ channel: "chrome" });
  const p = await b.newPage({ viewport: { width: 1280, height: 640 }, deviceScaleFactor: 2 });
  await p.route("http://poster.local/**", (r) => {
    const f = path.join(dir, new URL(r.request().url()).pathname);
    const type = f.endsWith(".html") ? "text/html" : f.endsWith(".png") ? "image/png" : "application/octet-stream";
    r.fulfill({ status: 200, contentType: type, body: fs.readFileSync(f) });
  });
  await p.goto("http://poster.local/poster.html");
  await p.waitForFunction(() => document.body.dataset.ready === "1", null, { timeout: 15000 });
  await p.locator("#poster").screenshot({ path: out });
  await b.close();
})();
