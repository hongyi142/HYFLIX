// Flutter 3.41.7 can't redraw after a browser takes its graphics memory back, as iPads do: it reads a value only its
// own tests set, stops there, and the whole app stays blank. This takes that one line out of the built app.
// shortcut: made for this Flutter version. It stops the build when the line isn't found, so check it with every upgrade.
import fs from "node:fs";
const at = process.argv[2] ?? "build/web/main.dart.js", all = fs.readFileSync(at, "utf8");
const line = /s\.\w+\(\)\.\w+\(\)\n(s\.\w+\(s\.a\.(\w+)\(s\.b,s\.\w+\(\)\)\))\}/g, hits = [...all.matchAll(line)];
if (hits.length !== 1 || !new RegExp(`\\n${hits[0][2]}\\(a,b\\)\\{[^}]*webglcontextlost`).test(all)) throw new Error(`Found the line ${hits.length} times. Did Flutter change?`);
// Nothing may be moving at that moment, so ask for a new picture too.
fs.writeFileSync(at, all.replace(line, (_, rest) => `${rest}\nsetTimeout(function(){dispatchEvent(new Event("hyflix-redraw"))},50)}`));
console.log("Healed", at);
