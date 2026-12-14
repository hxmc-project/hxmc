// One value thrown again from elsewhere has its own stack, not the last
// one's going on (hxmc.rt.Stacks.caughtLive): a constant string is the same
// object at every throw, and a later try's handler may be anywhere in a
// frame (several tries in one function, in functions whose frames are in the
// same place). Only a throw from the catch itself goes on from its stack.
// Each line prints the frames as method:line.
class ThrowStacksAgain {
	static var sink = 0;

	static function work(n:Int) {
		for (i in 0...n)
			sink += i * 3 + (i % 5 == 0 ? 7 : i % 3 == 0 ? 11 : 13) + (sink > 1000 ? -sink : sink >> 1);
	}

	static function fail(n:Int) {
		work(n);
		if (n > 0) {
			fail(n - 1);
			return;
		}
		throw "boom";
	}

	static function show(e:haxe.Exception)
		Sys.println([for (i in e.stack) switch i {
			case FilePos(Method(_, m), _, l, _): m + ":" + l;
			case _: "?";
		}].join(" < "));

	static function two() {
		try fail(1) catch (e:haxe.Exception) show(e);
		try fail(2) catch (e:haxe.Exception) show(e);
	}

	static function nested() {
		try {
			try fail(1) catch (e:Int) work(e);
			work(2);
		} catch (e:haxe.Exception) show(e);
	}

	static function one() {
		work(3);
		try fail(3) catch (e:haxe.Exception) show(e);
	}

	static function deeper() {
		try {
			try {
				try fail(2) catch (e:Int) work(e);
			} catch (e:Float) work(1);
		} catch (e:haxe.Exception) show(e);
	}

	static function loop(n:Int) {
		for (k in 0...3)
			try fail(n) catch (e:haxe.Exception) show(e);
	}

	static function main() {
		two();
		nested();
		one();
		deeper();
		one();
		two();
		for (n in [0, 2, 1]) loop(n);
	}
}
