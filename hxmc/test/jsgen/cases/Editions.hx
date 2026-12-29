// What -D js-es=6 lowers (docs/js.md): static fields and `__init__` after their class, a subclass's static defined over
// its parent's static property (not assigned through its setter), statics named like a function's own properties,
// #private storage as a symbol of each class, `??=` and numeric separators.
class EditionsParent {
	public static var x(get, set):Int;
	@:isVar static var store(get, set):Int = 1;
	public static var name = "parent name";

	static function get_store() return store;

	static function set_store(v) return store = v;

	static function get_x() return 10;

	static function set_x(v) {
		trace("parent setter");
		return v;
	}

	public static function parentStore() return store;

	@:isVar public var q(get, set):Int;

	function get_q() return q;

	function set_q(v) return q = v;

	public function new() q = 5;
}

class EditionsChild extends EditionsParent {
	public static var x = 3;
	public static var length = 7;
	@:isVar static var store(get, set):Int = 2;
	static var late:Int;

	static function get_store() return store;

	static function set_store(v) return store = v;

	static function __init__() late = 42;

	public static function show() return [store, EditionsParent.parentStore(), late];

	@:isVar public var r(get, set):Int;

	function get_r() return r;

	function set_r(v) return r = v;

	public function new() {
		super();
		r = 9;
	}
}

class Editions {
	static function fallback(?a:Int = 4) return a;

	static function main() {
		trace(EditionsChild.x, EditionsParent.x, EditionsParent.name, EditionsChild.length);
		trace(EditionsChild.show());
		var c = new EditionsChild();
		trace(c.q, c.r);
		trace(1_000, fallback(), fallback(2));
	}
}
