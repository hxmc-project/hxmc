// hxmc.arch names the build's processor (x86_64, arm64, wasm32), as hxmc.os
// names its system: hxmc.TargetFlags.defineOs, from hxmc.Abi. Code written
// for one processor tests it, as a program's own code generator does. A
// build that names no target defines neither (the corpus's native builds:
// one archive), so `#if (hxmc.arch != "arm64")` and
// `#if (hxmc.arch != "x86_64")` both hold there; one naming its target (the
// wasm32-wasi lane) leaves the other processors' branches out. The output is
// the same either way. The macro context's defines leave it out, as they
// leave out hxmc.target and hxmc.os. (warn/TargetArchWarn: a named arm64.)
class TargetArch {
	static function main() {
		trace(Probe.agrees());
		trace(Probe.macroSees());
		var n = 0;
		#if (hxmc.arch != "arm64") n++; #end
		#if (hxmc.arch != "x86_64") n++; #end
		#if (hxmc.arch != "wasm32") n++; #end
		trace(n == (Probe.named() ? 2 : 3) ? "the branches of the processors not named are typed" : "?" + n);
	}
}

class Probe {
	// the program's hxmc.arch against the target it names (none: no arch)
	public static macro function agrees() {
		var t = haxe.macro.Context.definedValue("hxmc.target");
		var a = haxe.macro.Context.definedValue("hxmc.arch");
		var none = t == null || t == "";
		var r = if (none) (a == null || a == "" ? "hxmc.arch agrees with hxmc.target" : "an arch without a target: " + a);
			else if (a == null || a == "") "a target without an arch: " + t;
			else if (StringTools.endsWith(t, "-" + a) || StringTools.startsWith(t, a + "-")) "hxmc.arch agrees with hxmc.target";
			else "the arch " + a + " does not match the target " + t;
		return macro $v{r};
	}

	public static macro function named() {
		var a = haxe.macro.Context.definedValue("hxmc.arch");
		return macro $v{a != null && a != ""};
	}

	public static macro function macroSees() {
		#if hxmc.arch
		return macro "the macro context names an arch";
		#else
		return macro "the macro context names no arch";
		#end
	}
}
