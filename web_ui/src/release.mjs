// `pnpm run build` writes the sum of this version's ui.css into released.json.
// repo_contract/component_styles.py compares a copy with that list, so an
// edited or an old copy is found without a look at the tags.
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url));
const { version } = JSON.parse(read("../package.json").toString());
const released = JSON.parse(read("../released.json").toString());
released[version] = createHash("sha256").update(read("../dist/ui.css")).digest("hex");
writeFileSync(new URL("../released.json", import.meta.url), `${JSON.stringify(released, null, 2)}\n`);
