// Inlining after typing (-D hxmc.late-inline, filters.LateInline): the
// typer leaves calls to inline functions as calls and the filters inline
// them, after @:generic functions got their concrete types. The kinds of
// calls the typer treats apart: an abstract's method changing `this` through
// another one (Int64's ++ on a static), a var initializer (inlined while
// typed: an inline var folds to a constant), a local inline function, rest
// arguments, a call-site `inline`, a recursive inline function, an extern
// inline function, an inline function of a structure.
// define: hxmc.late-inline
import haxe.Int64;

interface HasSize {
	function size():Int;
}

class Small implements HasSize {
	public function new() {}

	public inline function size():Int
		return 3;
}

class Big implements HasSize {
	public function new() {}

	public inline function size():Int
		return 1000;
}

abstract Counter(Int) {
	public inline function new(i:Int)
		this = i;

	public inline function inc():Void
		this++;

	public inline function incTwice():Void {
		inc();
		inc();
	}

	public var value(get, never):Int;

	inline function get_value()
		return this;
}

extern class Twice {
	public static inline function of(x:Int):Int
		return x * 2;
}

class LateInline {
	static var big:Int64 = 0;
	static inline var K = add(20, 22);
	static var member = add(1, 1);

	static inline function add(a:Int, b:Int)
		return a + b;

	static inline function sum(...xs:Int) {
		var s = 0;
		for (x in xs)
			s += x;
		return s;
	}

	static inline function first<T>(a:Array<T>):T
		return a[0];

	static inline function fact(n:Int):Int
		return n <= 1 ? 1 : n * fact(n - 1);

	static function plain(x:Int)
		return x + 1;

	@:generic static function total<T:HasSize>(t:T):Int
		return t.size() + t.size();

	static function main() {
		Sys.println(add(1, 2));
		Sys.println(K);
		Sys.println(member);
		Sys.println(sum(1, 2, 3));
		Sys.println(first(["a", "b"]));
		Sys.println(fact(5));
		Sys.println(inline plain(41));
		var c = new Counter(1);
		c.incTwice();
		Sys.println(c.value);
		big++;
		big++;
		Sys.println(Int64.toStr(big));
		Sys.println(Twice.of(21));
		Sys.println(total(new Small()));
		Sys.println(total(new Big()));
		inline function scale(i:Int):Int
			return add(i, i) * 10;
		Sys.println(scale(4));
		var o = {f: add};
		Sys.println(o.f(5, 5));
	}
}
