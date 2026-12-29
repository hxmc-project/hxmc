// hxmc.arch with a named target (the corpus's own cases are typed without
// one, TargetArch): the build's processor, here arm64, which leaves another
// processor's `#if` branches untyped. The macro reports what it sees.
// target: linux-arm64
// warns: the program's hxmc.arch: arm64, hxmc.os: linux
// warns: typed: arm64's branch
// warns: typed: the branch of a processor other than x86_64
class TargetArchWarn {
	static function main() {
		Seen.arch();
		#if (hxmc.arch == "arm64") Seen.say("arm64's branch"); #end
		#if (hxmc.arch == "x86_64") Seen.say("x86_64's branch"); #end
		#if (hxmc.arch != "x86_64") Seen.say("the branch of a processor other than x86_64"); #end
	}
}

class Seen {
	public static macro function arch() {
		var c = haxe.macro.Context;
		c.warning("the program's hxmc.arch: " + c.definedValue("hxmc.arch") + ", hxmc.os: " + c.definedValue("hxmc.os"), c.currentPos());
		return macro null;
	}

	public static macro function say(what:String) {
		haxe.macro.Context.warning("typed: " + what, haxe.macro.Context.currentPos());
		return macro null;
	}
}
