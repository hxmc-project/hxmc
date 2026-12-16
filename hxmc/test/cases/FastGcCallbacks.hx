// @:hxmc.fast(gc) (docs/interop.md, "Callbacks"): a C call that stays in
// the running state, as a @:hxmc.fast one, but is a GC point of its caller,
// so callbacks that collect may run during it (their wrappers find the
// thread's mark, Threads.reentryMark). The caller's references, young and
// old, survive minor and major collections in the callbacks (run with the
// corpus' small nursery and RT_VERIFY=1); a callback makes such a call again
// (the mark nests: each level collects), and a @:hxmc.fast call of an
// @:hxmc.unsafe callback inside one (the mark is the callback's caller's, not
// its own C calls'). FastCallbackDies: without (gc), a callback that may
// collect ends the program.
import hxmc.NativeGc;
import hxmc.unsafe.*;

@:hxmc.c @:hxmc.fast(gc) extern class Reentrant {
	@:hxmc.indirect static function call(f:Ptr, n:Int, depth:Int):Int;
}

@:hxmc.c @:hxmc.fast extern class Fast {
	@:hxmc.indirect static function call(f:Ptr, a:Int, b:Int):Int;
}

class Point {
	public var x:Int;
	public var name:String;

	public function new(x:Int, name:String) {
		this.x = x;
		this.name = name;
	}
}

class FastGcCallbacks {
	static var levels:Array<String> = [];

	@:hxmc.callback static function churn(n:Int, depth:Int):Int {
		var made = [for (i in 0...n) new Point(i * i, "p" + i)];
		NativeGc.collect(depth % 2 == 1);
		var s = 0;
		for (k in 0...made.length)
			if (made[k].name == "p" + k) s += made[k].x;
		if (depth > 0) s += Reentrant.call(Callback.addr(churn), n, depth - 1);
		s += Fast.call(Callback.addr(add), 1, 2);
		levels.push("level " + depth + ": " + made.length);
		return s;
	}

	@:hxmc.callback @:hxmc.unsafe static function add(a:Int, b:Int):Int
		return a + b;

	// (read right after the call, before any other GC point: what the
	// caller kept in registers across a call that is no GC point would point
	// to the copies' old places, which hold forwarding addresses)
	static function check(one:Point, held:Array<Point>):Int {
		var r = Reentrant.call(Callback.addr(churn), 500, 3);
		var x = one.x, n = held.length, bad = 0;
		for (i in 0...n)
			if (held[i].x != i) bad++;
		if (x != 7) bad += 1000;
		Sys.println("sum " + r);
		return bad;
	}

	static function main() {
		var held = [for (i in 0...100) new Point(i, "held" + i)];
		var one = new Point(7, "one");
		var bad = check(one, held);
		Sys.println(levels.join(", "));
		for (i in 0...held.length)
			if (held[i].name != "held" + i) bad++;
		Sys.println("held " + (bad == 0 ? "intact" : "damaged " + bad) + ", " + one.name + " " + one.x);
		// twice more: the mark was taken back after each call
		Sys.println("again " + Reentrant.call(Callback.addr(churn), 10, 0) + " " + Reentrant.call(Callback.addr(churn), 10, 1));
	}
}
