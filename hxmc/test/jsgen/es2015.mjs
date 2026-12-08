// Prints each piece of syntax newer than ES2015 in the .js files of a directory, and exits with 1 if there is any.
// `import()` and `import.meta` are allowed: they load split files (docs/js.md).
//   node es2015.mjs <acorn's node_modules> <dir>
import fs from "fs";
import path from "path";
import {createRequire} from "module";

const require = createRequire(path.resolve(process.argv[2]) + "/");
const {parse} = require("acorn");
const {full} = require("acorn-walk");

function newer(n) {
	switch (n.type) {
		case "BinaryExpression": return n.operator == "**" ? "**" : null;
		case "AssignmentExpression": return ["**=", "??=", "||=", "&&="].includes(n.operator) ? n.operator : null;
		case "LogicalExpression": return n.operator == "??" ? "??" : null;
		case "ChainExpression": return "?.";
		case "FunctionDeclaration": case "FunctionExpression": case "ArrowFunctionExpression": return n.async ? "async" : null;
		case "AwaitExpression": return "await";
		case "ForOfStatement": return n.await ? "for await" : null;
		case "ObjectExpression": return n.properties.some(p => p.type == "SpreadElement") ? "{...o}" : null;
		case "ObjectPattern": return n.properties.some(p => p.type == "RestElement") ? "{...rest}" : null;
		case "CatchClause": return n.param == null ? "catch without a binding" : null;
		case "ExportAllDeclaration": return n.exported != null ? "export * as" : null;
		case "PropertyDefinition": return "class field";
		case "PrivateIdentifier": return "#private";
		case "StaticBlock": return "static block";
		case "Literal":
			if (n.bigint != null) return "bigint";
			if (typeof n.value == "number" && n.raw.includes("_")) return "numeric separator";
			if (n.regex != null && /[sdv]/.test(n.regex.flags)) return "regex flag " + n.regex.flags;
			if (n.regex != null && /\(\?<[=!]?/.test(n.regex.pattern)) return "regex group (?<";
			return null;
		default: return null;
	}
}

let found = 0;
for (const f of fs.readdirSync(process.argv[3], {recursive: true})) {
	if (!f.endsWith(".js")) continue;
	const file = path.join(process.argv[3], f), src = fs.readFileSync(file, "utf8");
	const ast = parse(src, {ecmaVersion: "latest", sourceType: "module", locations: true});
	full(ast, n => {
		const what = newer(n);
		if (what == null) return;
		if (found++ < 20) console.log(`${file}:${n.loc.start.line}: ${what}: ${src.slice(n.start, Math.min(n.end, n.start + 80))}`);
	});
}
if (found > 0) console.log(`${found} newer than ES2015`);
process.exit(found > 0 ? 1 : 0);
